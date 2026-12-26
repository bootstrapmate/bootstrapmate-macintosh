//
//  IAOrchestrator.swift
//  BootstrapMate
//
//  Main orchestrator for package installation across all stages.
//  Handles preflight, setupassistant, and userland phases with
//  proper status tracking and optional SwiftDialog UI.
//

import Foundation

public final class IAOrchestrator {
    nonisolated(unsafe) public static let shared = IAOrchestrator()
    
    /// Configuration for the orchestrator
    public struct OrchestratorConfig {
        public var enableDialog: Bool = true
        public var dialogTitle: String = "Setting up your Mac"
        public var dialogMessage: String = "Please wait while we configure your device..."
        public var dialogIcon: String? = nil
        public var blurScreen: Bool = false
        
        public init() {}

        /// The dialog settings for a run: the managed preferences, with CLI
        /// title and message overriding them, and --no-dialog or --silent
        /// turning the dialog off whatever `enableDialog` says.
        public init(
            preferences: BootstrapMateConfig,
            noDialog: Bool = false,
            silent: Bool = false,
            title: String? = nil,
            message: String? = nil
        ) {
            enableDialog = preferences.enableDialog && !noDialog && !silent
            dialogTitle = title ?? preferences.dialogTitle
            dialogMessage = message ?? preferences.dialogMessage
            dialogIcon = preferences.dialogIcon
            blurScreen = preferences.blurScreen
        }
    }
    
    public var config = OrchestratorConfig()

    /// Hashes of the package files this tool has installed. Replaceable so a
    /// test can point it somewhere other than the system path.
    public var ledger = InstallLedger()

    /// Where the last baseline's outcome is kept for the throttle.
    public var baselineStatePath = BaselineThrottle.defaultPath

    /// Removes the one-shot LaunchDaemon when a run ends. Replaceable so a
    /// test can run the orchestrator without touching launchd.
    public var finishRun: () -> Void = registerCleanupTasks

    /// Set once the preflight has chosen baseline mode for this run.
    private var baselineRun = false

    /// The stage whose items are being processed, for the last-run record.
    private var currentStage: RunItemStage = .setupassistant
    
    private init() {}
    
    // MARK: - Main Entry Point
    
    @discardableResult
    public func runAllStages(reboot: Bool) -> Bool {
        let startTime = Date()
        Logger.writeHeader("BootstrapMate Installation")
        if DryRun.isEnabled {
            Logger.setRunType(DryRun.runType)
            Logger.info("Dry run: items are downloaded and verified; nothing is installed or run")
        }
        
        // Initialize status tracking
        let version = BootstrapMateConstants.version
        StatusManager.shared.initialize(
            bootstrapUrl: ConfigManager.shared.config.jsonUrl ?? "",
            version: version
        )
        
        // Get manifest
        guard let manifest = ManifestManager.shared.getManifest() else {
            Logger.error("No manifest loaded.")
            Logger.writeSessionSummary(status: "failed")
            if !DryRun.isEnabled { finishRun() }
            return false
        }
        
        // Count total packages for progress
        let totalPackages = countTotalPackages(manifest)
        
        var success = true
        var preflightFailed = false
        var baseline = false

        // Phase 1: Preflight. It runs before the dialog exists: only a machine
        // that is actually being provisioned gets a window, so a skipped or
        // baseline run never puts one in front of a working user.
        if let preflight = manifest.preflight, !preflight.isEmpty {
            let preflightResult = runPreflightStage(preflight)

            if preflightResult == .skipBootstrap {
                // Preflight returned 0 - skip remaining stages and cleanup
                Logger.info("Preflight script returned 0. Skipping bootstrap and cleaning up.")
                Logger.setRunType("skip")
                StatusManager.shared.setPhaseStatus(phase: .preflight, stage: .completed)
                cleanupAndExit(success: true)
                return true
            } else if preflightResult == .baseline {
                // The throttle applies only once the preflight has chosen
                // baseline: a Mac put back on a provisioning manifest still
                // provisions, however recent its last baseline. A throttled run
                // downloads and installs nothing.
                let cfg = ConfigManager.shared.config
                let previous = BaselineThrottle.load(from: baselineStatePath)
                let decision = BaselineThrottle.decide(
                    state: previous,
                    minIntervalHours: cfg.baselineMinIntervalHours,
                    forceFilePresent: forceFilePresent(cfg.forceRunFile),
                    currentVersion: version
                )
                if case .skip(let reason) = decision {
                    Logger.info("Baseline throttle: skipping this baseline: \(reason)")
                    Logger.setRunType("skip")
                    cleanupAndExit(success: true)
                    return true
                }
                if case .run(let reason) = decision {
                    Logger.info("Baseline throttle: baseline allowed: \(reason)")
                }
                // Recorded before any item runs, so a run that is stopped or
                // loses its Mac to a restart is retried on the next trigger
                // instead of waiting out the interval.
                if !DryRun.isEnabled {
                    BaselineThrottle.save(
                        BaselineThrottle.started(after: previous, version: version),
                        to: baselineStatePath
                    )
                }
                baseline = true
                baselineRun = true
                Logger.setRunType("baseline")
            } else if preflightResult == .failed {
                // A failed preflight (download error / negative exit) still gates the
                // later phases, as it did before — only setupassistant *item* failures
                // are made non-blocking below.
                success = false
                preflightFailed = true
            }
        }

        if baseline {
            Logger.info("Baseline mode: refreshing setupassistant items without a dialog; userland is skipped.")
        } else if config.enableDialog {
            DialogManager.shared.initialize(
                title: config.dialogTitle,
                message: config.dialogMessage,
                totalPackages: totalPackages,
                icon: config.dialogIcon,
                blurScreen: config.blurScreen
            )
            for script in manifest.preflight ?? [] where script.type == "rootscript" {
                DialogManager.shared.addListItem(
                    name: script.name ?? script.file,
                    status: preflightFailed ? .fail : .success
                )
            }
        }

        // Phase 2: Setup Assistant — record item failures but never let them abort
        // the run, so the user-facing userland phase still runs even when an
        // individual setup package fails to download or install.
        if !preflightFailed, let setupassistant = manifest.setupassistant, !setupassistant.isEmpty {
            let items = baseline ? setupassistant.filter { $0.runsInBaseline } : setupassistant
            for item in setupassistant where baseline && !item.runsInBaseline {
                Logger.writeSkipped("\(item.name ?? item.file) (excluded from baseline)")
                Logger.recordItem(item.name ?? item.file, stage: .setupassistant, result: .skipped)
            }
            let setupSuccess = runSetupAssistantStage(items)
            success = success && setupSuccess
        }

        // Phase 3: Userland (wait for user session) — runs whenever userland items
        // exist, regardless of setupassistant outcomes, so a single failed setup
        // package (e.g. SwiftDialog failing to download) cannot strand provisioning.
        // A failed preflight still skips it.
        if baseline {
            StatusManager.shared.setPhaseStatus(phase: .userland, stage: .skipped)
        } else if !preflightFailed, let userland = manifest.userland, !userland.isEmpty {
            let userlandSuccess = runUserlandStage(userland)
            success = success && userlandSuccess
        }
        
        // Completion
        let duration = Date().timeIntervalSince(startTime)
        Logger.info("Bootstrap session completed in \(String(format: "%.1f", duration))s")
        
        if success {
            // A dry run changed nothing, so it must not mark the Mac complete.
            if !DryRun.isEnabled {
                StatusManager.shared.writeSuccessfulCompletionPlist()
            }
            Logger.writeCompletion("All stages completed successfully")
            
            DialogManager.shared.complete(message: "Setup Complete!")
            
            // Allow user to see completion before closing
            if config.enableDialog && DialogManager.shared.isDialogAvailable() {
                Thread.sleep(forTimeInterval: 3)
            }
        } else {
            Logger.error("Installation completed with errors")
            DialogManager.shared.updateProgressText(text: "Setup completed with errors")
        }
        
        // Close dialog
        DialogManager.shared.close()

        // Post a vendor-neutral run summary to the optional reporting endpoint
        // before cleanup boots us out. Best-effort and bounded by a short
        // timeout; a failure is logged but never fails the run.
        // Record the outcome for the baseline throttle: a baseline run sets the
        // clock for the next one; a provisioning run starts the record over.
        if !DryRun.isEnabled && !preflightFailed {
            if baseline {
                let state = BaselineThrottle.next(
                    after: BaselineThrottle.load(from: baselineStatePath),
                    status: success ? "completed" : "partial_failure",
                    version: version
                )
                BaselineThrottle.save(state, to: baselineStatePath)
                Logger.info("Baseline recorded as \(state.status) for the throttle")
            } else {
                BaselineThrottle.clear(at: baselineStatePath)
            }
        }

        // A dry run stops short of everything that acts on the Mac or tells
        // the fleet it was provisioned.
        if DryRun.isEnabled {
            Logger.info("Dry run: not reporting, rebooting or removing the LaunchDaemon")
            Logger.writeSessionSummary(status: preflightFailed ? "failed" : nil)
            return success
        }

        ReportManager.shared.sendRunSummary(success: success, startTime: startTime)

        // retainCache (default true) keeps payloads so a later run finds them
        // already downloaded. Set false, a successful run empties the cache.
        if success && !ConfigManager.shared.config.retainCache {
            Logger.info("retainCache is off: emptying the download cache")
            CleanupManager.shared.cleanCache()
        }

        // Close the session before cleanup: booting the daemon out signals this
        // process, and a summary written afterwards never reaches the log.
        // A failed preflight means the run did nothing it was asked to.
        Logger.writeSessionSummary(status: preflightFailed ? "failed" : nil)

        // Handle reboot, before cleanup: finishRun ends this process.
        // A baseline run lands on a machine someone is using — never reboot it.
        if reboot && success && !baseline {
            Logger.info("Reboot requested, triggering in 5 seconds...")
            CleanupManager.shared.triggerReboot(after: 5)
        }

        finishRun()
        return success
    }
    
    /// Whether the force file is present and only root could have put it
    /// there. One that any other account could have written is ignored.
    private func forceFilePresent(_ path: String) -> Bool {
        guard FileManager.default.fileExists(atPath: path) else { return false }
        if FileTrust.isTrustedMarker(path) { return true }
        Logger.warning("Ignoring force file \(path): it must be owned by root, in a directory only root can write")
        return false
    }

    // MARK: - Preflight Stage
    
    private enum PreflightResult {
        case continueBootstrap  // Exit code 1+ = continue with setup
        case skipBootstrap      // Exit code 0 = skip remaining stages
        case baseline           // Exit code 2 = refresh tooling, no provisioning
        case failed             // Script execution failed
    }
    
    private func runPreflightStage(_ items: [ManifestItem]) -> PreflightResult {
        Logger.writeSection("Preflight Stage")
        StatusManager.shared.setPhaseStatus(phase: .preflight, stage: .running)

        // Preflight runs rootscripts only, per the InstallApplications spec. Any
        // other item type in this stage is ignored — name it rather than dropping
        // it silently, so a mistyped manifest is visible in the log.
        for item in items where item.type != "rootscript" {
            Logger.warning("Ignoring preflight item \(item.name ?? item.file): preflight supports rootscript only (type: \(item.type))")
        }

        let scripts = items.filter { $0.type == "rootscript" }
        guard !scripts.isEmpty else {
            Logger.info("No preflight rootscript found, continuing with bootstrap")
            StatusManager.shared.setPhaseStatus(phase: .preflight, stage: .skipped)
            return .continueBootstrap
        }

        // Run every script in manifest order. The short-circuits are unchanged,
        // now applied per item: exit 0 skips the rest of the bootstrap, a download
        // error or a negative exit code fails the stage, and exit 1+ moves on to
        // the next script.
        var lastExitCode: Int32 = 1

        for script in scripts {
            let displayName = script.name ?? script.file

            // Check architecture skip condition
            if let skipIf = script.skipIf, ArchitectureSkip.shouldSkip(skipIf) {
                Logger.writeSkipped("\(displayName) (architecture: \(skipIf))")
                continue
            }

            Logger.writeProgress("Running preflight script", displayName)

            // Download if needed
            if !ManifestManager.shared.downloadIfNeeded(script) {
                Logger.error("Failed to download preflight script: \(displayName)")
                StatusManager.shared.setPhaseStatus(phase: .preflight, stage: .failed, errorMessage: "Download failed")
                return .failed
            }

            // A dry run cannot know what the script would decide without
            // running it, so it rehearses the full provisioning path.
            if DryRun.isEnabled {
                Logger.info("[Dry Run] Would run preflight script \(displayName); continuing as a provisioning run")
                continue
            }

            // Run the script and capture exit code
            let exitCode = ScriptManager.shared.runScriptWithExitCode(script)
            lastExitCode = exitCode

            switch PreflightDecision.from(exitCode: exitCode) {
            case .skip:
                // Exit 0 = Skip bootstrap, machine is already configured
                Logger.success("Preflight script exited 0 - skipping bootstrap")
                StatusManager.shared.setPhaseStatus(phase: .preflight, stage: .completed, exitCode: 0)
                return .skipBootstrap
            case .baseline:
                Logger.success("Preflight script exited \(exitCode) - running in baseline mode")
                StatusManager.shared.setPhaseStatus(phase: .preflight, stage: .completed, exitCode: Int(exitCode))
                return .baseline
            case .provision:
                // Exit 1+ = Continue with bootstrap
                Logger.info("Preflight script exited \(exitCode) - continuing with bootstrap")
            case .failed:
                // Negative exit code = error
                Logger.error("Preflight script failed with exit code \(exitCode)")
                StatusManager.shared.setPhaseStatus(phase: .preflight, stage: .failed, errorMessage: "Exit code: \(exitCode)", exitCode: Int(exitCode))
                return .failed
            }
        }

        StatusManager.shared.setPhaseStatus(phase: .preflight, stage: .completed, exitCode: Int(lastExitCode))
        return .continueBootstrap
    }
    
    // MARK: - Setup Assistant Stage
    
    private func runSetupAssistantStage(_ items: [ManifestItem]) -> Bool {
        Logger.writeSection("Setup Assistant Stage")
        currentStage = .setupassistant
        StatusManager.shared.setPhaseStatus(phase: .setupAssistant, stage: .running)
        DialogManager.shared.notifyPhaseStarted(phase: "Setup Assistant")
        
        // Add all items to dialog
        for item in items {
            let displayName = item.name ?? item.file
            DialogManager.shared.addListItem(name: displayName, status: .pending)
        }
        
        var allSuccess = true
        
        for item in items {
            let displayName = item.name ?? item.file
            
            // Check architecture skip condition
            if let skipIf = item.skipIf, ArchitectureSkip.shouldSkip(skipIf) {
                Logger.writeSkipped("\(displayName) (architecture: \(skipIf))")
                DialogManager.shared.notifyPackageSkipped(packageName: displayName, reason: "Not for this architecture")
                record(displayName, .skipped)
                continue
            }
            
            let success = processItem(item, phase: .setupAssistant)
            if !success {
                allSuccess = false
                // Continue processing remaining items even on failure
            }
        }
        
        let stage: InstallationStage = allSuccess ? .completed : .failed
        StatusManager.shared.setPhaseStatus(phase: .setupAssistant, stage: stage)
        
        return allSuccess
    }
    
    // MARK: - Userland Stage
    
    private func runUserlandStage(_ items: [ManifestItem]) -> Bool {
        Logger.writeSection("Userland Stage")
        currentStage = .userland
        StatusManager.shared.setPhaseStatus(phase: .userland, stage: .starting)
        DialogManager.shared.notifyPhaseStarted(phase: "Userland")
        
        // Wait for user session. A machine nobody logs into (a spare, a lab Mac
        // imaged ahead of term) must still finish the run and report, so the
        // wait is bounded and the stage is recorded as skipped on expiry.
        guard waitForUserSession() else {
            Logger.writeSkipped("Userland stage - no user logged in before the timeout expired")
            DialogManager.shared.updateProgressText(text: "No user logged in - skipping userland setup")
            StatusManager.shared.setPhaseStatus(
                phase: .userland,
                stage: .skipped,
                errorMessage: "No user logged in before the login timeout expired"
            )
            for item in items {
                record(item.name ?? item.file, .skipped)
            }
            return false
        }

        StatusManager.shared.setPhaseStatus(phase: .userland, stage: .running)
        
        // Add all items to dialog
        for item in items {
            let displayName = item.name ?? item.file
            DialogManager.shared.addListItem(name: displayName, status: .pending)
        }
        
        var allSuccess = true
        
        for item in items {
            let displayName = item.name ?? item.file
            
            // Check architecture skip condition
            if let skipIf = item.skipIf, ArchitectureSkip.shouldSkip(skipIf) {
                Logger.writeSkipped("\(displayName) (architecture: \(skipIf))")
                DialogManager.shared.notifyPackageSkipped(packageName: displayName, reason: "Not for this architecture")
                record(displayName, .skipped)
                continue
            }
            
            let success = processItem(item, phase: .userland)
            if !success {
                allSuccess = false
            }
        }
        
        let stage: InstallationStage = allSuccess ? .completed : .failed
        StatusManager.shared.setPhaseStatus(phase: .userland, stage: stage)
        
        return allSuccess
    }
    
    // MARK: - Item Processing
    
    private func processItem(_ item: ManifestItem, phase: InstallationPhase) -> Bool {
        let displayName = item.name ?? item.file
        
        Logger.writeProgress("Processing", displayName)
        
        switch item.type {
        case "package":
            return processPackage(item, displayName: displayName)
            
        case "rootscript":
            return processRootScript(item, displayName: displayName)
            
        case "userscript":
            return processUserScript(item, displayName: displayName)
            
        default:
            Logger.warning("Unknown item type: \(item.type)")
            DialogManager.shared.updateListItem(name: displayName, status: .fail, statusText: "Unknown type")
            record(displayName, .failed, error: "Unknown type: \(item.type)")
            return false
        }
    }
    
    private func processPackage(_ item: ManifestItem, displayName: String) -> Bool {
        // Check if already installed
        if let pkgID = item.packageid, let ver = item.version,
           PackageManager.shared.isPackageInstalled(packageID: pkgID, minVersion: ver) {
            Logger.writeSkipped("\(displayName) - already installed (>= \(ver))")
            DialogManager.shared.notifyPackageSkipped(packageName: displayName)
            record(displayName, .skipped)
            return true
        }

        // Baseline repeats on a machine in use: never reinstall, or even
        // download, a file already installed. The ledger is trusted unless the
        // package's receipt shows an older version than the manifest names,
        // which means it was replaced since and needs reinstalling.
        if baselineRun, ledger.contains(hash: item.hash), !receiptIsOlder(item) {
            Logger.writeSkipped("\(displayName) - this build was already installed by BootstrapMate")
            record(displayName, .skipped)
            return true
        }

        // Download
        DialogManager.shared.notifyDownloadStarted(packageName: displayName)
        
        guard ManifestManager.shared.downloadIfNeeded(item) else {
            Logger.writeError("Failed to download \(displayName)")
            DialogManager.shared.notifyPackageFailure(packageName: displayName, error: "Download failed")
            record(displayName, .failed, error: "Download failed")
            return false
        }
        
        // Install
        DialogManager.shared.notifyInstallStarted(packageName: displayName)

        // Per-item overrides fall back to the global managed config.
        let cfg = ConfigManager.shared.config
        let effectiveTeamID = item.expectedTeamID ?? cfg.expectedTeamID
        let effectiveAllowUnsigned = item.allowUnsigned ?? cfg.allowUnsigned
        let installSuccess = PackageManager.shared.installPackage(
            atPath: item.file,
            expectedTeamID: effectiveTeamID,
            allowUnsigned: effectiveAllowUnsigned,
            verifySignature: cfg.verifyPackageSignatures
        )
        
        if installSuccess && DryRun.isEnabled {
            Logger.writeSuccess("\(displayName) downloaded and verified (dry run, not installed)")
            DialogManager.shared.notifyPackageSuccess(packageName: displayName)
            record(displayName, .skipped)
        } else if installSuccess {
            ledger.record(hash: item.hash, name: displayName)
            Logger.writeSuccess("\(displayName) installed successfully")
            DialogManager.shared.notifyPackageSuccess(packageName: displayName)
            record(displayName, .installed)
        } else {
            Logger.writeError("Failed to install \(displayName)")
            DialogManager.shared.notifyPackageFailure(packageName: displayName, error: "Installation failed")
            record(displayName, .failed, error: "Installation failed")
        }
        
        return installSuccess
    }
    
    private func processRootScript(_ item: ManifestItem, displayName: String) -> Bool {
        DialogManager.shared.updateListItem(name: displayName, status: .wait, statusText: "Running...")
        
        // Download if needed
        guard ManifestManager.shared.downloadIfNeeded(item) else {
            Logger.writeError("Failed to download script \(displayName)")
            DialogManager.shared.notifyPackageFailure(packageName: displayName, error: "Download failed")
            record(displayName, .failed, error: "Download failed")
            return false
        }
        
        let success = ScriptManager.shared.runScript(item)
        
        if success && DryRun.isEnabled {
            Logger.writeSuccess("\(displayName) downloaded and verified (dry run, not run)")
            DialogManager.shared.notifyPackageSuccess(packageName: displayName)
            record(displayName, .skipped)
        } else if success {
            Logger.writeSuccess("\(displayName) completed")
            DialogManager.shared.notifyPackageSuccess(packageName: displayName)
            record(displayName, .installed)
        } else {
            Logger.writeError("\(displayName) failed")
            DialogManager.shared.notifyPackageFailure(packageName: displayName, error: "Script failed")
            record(displayName, .failed, error: "Script failed")
        }
        
        return success
    }
    
    private func processUserScript(_ item: ManifestItem, displayName: String) -> Bool {
        DialogManager.shared.updateListItem(name: displayName, status: .wait, statusText: "Running...")
        
        // Download if needed
        guard ManifestManager.shared.downloadIfNeeded(item) else {
            Logger.writeError("Failed to download user script \(displayName)")
            DialogManager.shared.notifyPackageFailure(packageName: displayName, error: "Download failed")
            record(displayName, .failed, error: "Download failed")
            return false
        }

        // A userscript has to run in the console user's context. Falling back to
        // root would silently put per-user work in root's home and defaults
        // domain while still reporting success, so fail the item instead.
        guard let consoleUser = SessionManager.shared.getValidConsoleUser() else {
            Logger.writeError("\(displayName) failed - no console user to run as")
            DialogManager.shared.notifyPackageFailure(packageName: displayName, error: "No console user")
            record(displayName, .failed, error: "No console user")
            return false
        }

        let success = ScriptManager.shared.runAsUser(item, uid: consoleUser.uid, username: consoleUser.username)

        if success && DryRun.isEnabled {
            Logger.writeSuccess("\(displayName) downloaded and verified (dry run, not run)")
            DialogManager.shared.notifyPackageSuccess(packageName: displayName)
            record(displayName, .skipped)
        } else if success {
            Logger.writeSuccess("\(displayName) completed")
            DialogManager.shared.notifyPackageSuccess(packageName: displayName)
            record(displayName, .installed)
        } else {
            Logger.writeError("\(displayName) failed")
            DialogManager.shared.notifyPackageFailure(packageName: displayName, error: "Script failed")
            record(displayName, .failed, error: "Script failed")
        }

        return success
    }

    // MARK: - Helper Methods

    /// True when the item names a package whose receipt is present but older
    /// than the manifest's version.
    private func receiptIsOlder(_ item: ManifestItem) -> Bool {
        guard let pkgID = item.packageid, let ver = item.version,
              PackageManager.shared.isPackageInstalled(packageID: pkgID, minVersion: nil) else {
            return false
        }
        return !PackageManager.shared.isPackageInstalled(packageID: pkgID, minVersion: ver)
    }

    private func record(_ name: String, _ result: RunItemResult, error: String? = nil) {
        Logger.recordItem(name, stage: currentStage, result: result, error: error)
    }
    
    private func countTotalPackages(_ manifest: BootstrapManifest) -> Int {
        var count = 0
        if let preflight = manifest.preflight { count += preflight.count }
        if let setup = manifest.setupassistant { count += setup.count }
        if let userland = manifest.userland { count += userland.count }
        return count
    }
    
    /// Wait for a real console user to log in, bounded by the
    /// `userlandLoginTimeout` managed preference (0 or negative waits forever).
    /// Returns false when the wait expired with nobody logged in.
    private func waitForUserSession() -> Bool {
        let timeout = TimeInterval(ConfigManager.shared.config.userlandLoginTimeout)
        let deadline: Date? = timeout > 0 ? Date().addingTimeInterval(timeout) : nil

        if deadline != nil {
            Logger.info("Waiting for user session (timeout: \(Int(timeout))s)...")
        } else {
            Logger.info("Waiting for user session (no timeout configured)...")
        }
        DialogManager.shared.updateProgressText(text: "Waiting for user to log in...")

        while true {
            // Skip system users
            if let consoleUser = SessionManager.shared.getValidConsoleUser() {
                Logger.success("User session detected: \(consoleUser.username) (uid: \(consoleUser.uid))")
                DialogManager.shared.updateProgressText(text: "User \(consoleUser.username) logged in, continuing...")
                Thread.sleep(forTimeInterval: 2) // Brief delay for UI stability
                return true
            }

            if let deadline = deadline, Date() >= deadline {
                Logger.warning("No user logged in after \(Int(timeout))s - giving up on the userland stage")
                return false
            }

            Logger.debug("No valid user session yet, waiting...")
            Thread.sleep(forTimeInterval: 2)
        }
    }
    
    private func cleanupAndExit(success: Bool) {
        Logger.writeSessionSummary()
        finishRun()
    }
}

// MARK: - Cleanup Registration

/// Set once a finished session starts booting its own LaunchDaemon out. The
/// bootout sends this process SIGTERM, and the SIGTERM handler reads this to
/// tell that expected signal from a real interruption.
public enum SessionTeardown {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var started = false

    public static var isUnderway: Bool {
        lock.lock(); defer { lock.unlock() }
        return started
    }

    public static func begin() {
        lock.lock(); started = true; lock.unlock()
    }
}

/// Ends a userscript-only run. When the run is the one-shot daemon's own, as
/// with the userscriptOnly preference, the daemon is removed so it does not run
/// again at every boot. launchd names the job in XPC_SERVICE_NAME. A run
/// started any other way, by hand or from a LaunchAgent, provisioned nothing
/// and leaves a pending daemon in place.
public func finishUserscriptRun(
    dryRun: Bool,
    environment: [String: String] = ProcessInfo.processInfo.environment,
    finishRun: () -> Void = registerCleanupTasks
) {
    guard !dryRun, environment["XPC_SERVICE_NAME"] == BootstrapMateConstants.daemonIdentifier else { return }
    finishRun()
}

public func registerCleanupTasks() {
    // One-shot teardown: the bootstrap daemon removes itself when the run
    // completes so launchd never re-runs it. The plist file is deleted first
    // (so a reboot cannot reload it), then the job is booted out as the final
    // act.
    //
    // The fire-and-forget userland work (e.g. the provisioning Munki run) is a
    // root child of this process. AbandonProcessGroup=true in the daemon plist
    // keeps it alive after we exit / get booted out — without it launchd would
    // SIGKILL the whole process group and strand the run.
    let identifier = BootstrapMateConstants.daemonIdentifier
    let plistPath = "/Library/LaunchDaemons/\(identifier).plist"

    Logger.info("Session complete — removing one-shot LaunchDaemon \(identifier)")

    if FileManager.default.fileExists(atPath: plistPath) {
        do {
            try FileManager.default.removeItem(atPath: plistPath)
            Logger.info("Removed \(plistPath)")
        } catch {
            Logger.warning("Could not remove \(plistPath): \(error.localizedDescription)")
        }
    }

    // Boot ourselves out last. This signals our own process, but the userland
    // child survives via AbandonProcessGroup. Fall back to the legacy
    // `launchctl remove` when bootout throws OR exits non-zero (older launchctl,
    // domain/permission issues) so the daemon never lingers loaded.
    SessionTeardown.begin()
    var bootedOut = false
    let bootout = Process()
    bootout.launchPath = "/bin/launchctl"
    bootout.arguments = ["bootout", "system/\(identifier)"]
    do {
        try bootout.run()
        bootout.waitUntilExit()
        bootedOut = bootout.terminationStatus == 0
    } catch {
        bootedOut = false
    }

    if !bootedOut {
        let legacy = Process()
        legacy.launchPath = "/bin/launchctl"
        legacy.arguments = ["remove", identifier]
        do {
            try legacy.run()
            legacy.waitUntilExit()
        } catch {
            Logger.warning("Could not remove LaunchDaemon \(identifier): \(error.localizedDescription)")
        }
    }
}

