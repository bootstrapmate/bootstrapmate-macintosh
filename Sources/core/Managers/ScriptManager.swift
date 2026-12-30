//
//  ScriptManager.swift
//  BootstrapMate
//
//  Manages execution of rootscripts and userscripts from the manifest.
//

import Foundation

public final class ScriptManager {
    nonisolated(unsafe) public static let shared = ScriptManager()

    private init() {}

    /// The directories every manifest script gets on PATH, in order.
    static let basePathDirectories = ["/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]

    /// PATH for a manifest script: the system directories, then the
    /// directories named by the files in /etc/paths.d, which is what
    /// path_helper gives a login shell. A tool that puts itself on PATH that
    /// way can then be called by bare name from a script.
    ///
    /// The scripts run as root, and a directory someone else can write to on
    /// root's PATH lets them run code as root. So a file counts only when it is
    /// a regular file, not a symlink, owned by root and writable by root alone,
    /// and a directory is added only when it exists, is owned by root and is
    /// writable by root alone. Added directories always come after the system
    /// ones. `owner` is root; tests pass their own uid.
    static func scriptPATH(pathsDirectory: String = "/etc/paths.d", owner: uid_t = 0) -> String {
        var directories = basePathDirectories
        for directory in pathsDirectoryEntries(pathsDirectory, owner: owner) where !directories.contains(directory) {
            directories.append(directory)
        }
        return directories.joined(separator: ":")
    }

    /// The trusted directories listed under `pathsDirectory`: files in sorted
    /// name order, one directory per line, without blank lines, relative
    /// paths or repeats.
    static func pathsDirectoryEntries(_ pathsDirectory: String, owner: uid_t) -> [String] {
        // The folder itself must be trusted, or anyone could add a file to it.
        var folder = stat()
        guard stat(pathsDirectory, &folder) == 0, isTrusted(folder, type: S_IFDIR, owner: owner),
              let names = try? FileManager.default.contentsOfDirectory(atPath: pathsDirectory) else { return [] }

        var entries: [String] = []
        for name in names.sorted() {
            let file = pathsDirectory + "/" + name
            // lstat, so a symlink is seen as one and skipped.
            var info = stat()
            guard lstat(file, &info) == 0, isTrusted(info, type: S_IFREG, owner: owner),
                  let text = try? String(contentsOfFile: file, encoding: .utf8) else { continue }
            for line in text.split(whereSeparator: \.isNewline) {
                let directory = line.trimmingCharacters(in: .whitespaces)
                // A colon would smuggle a second directory past the checks.
                guard directory.hasPrefix("/"), !directory.contains(":"), !entries.contains(directory) else { continue }
                var target = stat()
                guard stat(directory, &target) == 0, isTrusted(target, type: S_IFDIR, owner: owner) else { continue }
                entries.append(directory)
            }
        }
        return entries
    }

    /// True for an item of the given type that `owner` owns and nobody else can write to.
    private static func isTrusted(_ info: stat, type: mode_t, owner: uid_t) -> Bool {
        info.st_mode & S_IFMT == type && info.st_uid == owner && info.st_mode & (S_IWGRP | S_IWOTH) == 0
    }

    /// Run only the manifest's `userscript` items.
    /// Returns true when every script succeeded, false when any failed.
    @discardableResult
    public func runUserScriptOnly() -> Bool {
        Logger.info("Running user script only mode.")
        guard let manifest = ManifestManager.shared.getManifest(),
              let userland = manifest.userland else {
            Logger.warning("No userland items to run.")
            return true
        }

        let scripts = userland.filter { $0.type == "userscript" }
        if scripts.isEmpty {
            Logger.warning("No userland items to run.")
            return true
        }

        // Invoked as root (from the daemon) every script has to be handed to the
        // console user; invoked as the user already (from a LaunchAgent) it runs
        // in the right context and needs no dispatch.
        let needsUserDispatch = geteuid() == 0
        let consoleUser = SessionManager.shared.getValidConsoleUser()

        var failures: [String] = []

        for item in scripts {
            let displayName = item.name ?? item.file

            if needsUserDispatch {
                guard let user = consoleUser else {
                    Logger.error("Cannot run \(displayName) as a user: no console user is logged in")
                    failures.append(displayName)
                    continue
                }
                if !runAsUser(item, uid: user.uid, username: user.username) {
                    failures.append(displayName)
                }
            } else if !runScript(item) {
                failures.append(displayName)
            }
        }

        if failures.isEmpty {
            Logger.success("All \(scripts.count) user script(s) completed successfully")
            return true
        }

        Logger.error("\(failures.count) of \(scripts.count) user script(s) failed: \(failures.joined(separator: ", "))")
        return false
    }

    /// Run a script and return success/failure (true = exit 0, false = non-zero)
    @discardableResult
    public func runScript(_ item: ManifestItem) -> Bool {
        let exitCode = runScriptWithExitCode(item)
        return exitCode == 0
    }
    
    /// Run a script and return the actual exit code
    /// Returns: Exit code (0+ for actual codes, -1 for execution errors)
    public func runScriptWithExitCode(_ item: ManifestItem) -> Int32 {
        Logger.debug("Running script: \(item.file) donotwait=\(item.donotwait == true)")
        
        // Ensure script is downloaded
        let ok = ManifestManager.shared.downloadIfNeeded(item)
        if !ok {
            Logger.error("Failed to prepare script: \(item.file)")
            return -1
        }

        // A dry run downloads and hash-checks the script but never runs it.
        if DryRun.isEnabled {
            Logger.info("[Dry Run] Would run \(item.file)")
            return 0
        }

        // Set executable permission
        do {
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: item.file)
        } catch {
            Logger.warning("Could not set executable permission: \(error.localizedDescription)")
        }

        // Handle async execution (donotwait)
        if item.donotwait == true {
            return runAsyncScript(item)
        } else {
            return runSyncScript(item)
        }
    }
    
    /// Run script asynchronously (fire and forget)
    private func runAsyncScript(_ item: ManifestItem) -> Int32 {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: item.file)
        
        // Set environment
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = Self.scriptPATH()
        // Lets a preflight script tell whether this build understands baseline
        // mode before it returns the baseline exit code.
        environment["BOOTSTRAPMATE_BASELINE_EXIT_CODE"] = String(PreflightDecision.baselineExitCode)
        task.environment = environment
        
        do {
            try task.run()
            Logger.info("Launched script asynchronously: \(item.file)")
            // For async scripts, we return 0 to indicate successful launch
            return 0
        } catch {
            Logger.error("Could not launch script: \(error.localizedDescription)")
            return -1
        }
    }
    
    /// Run script synchronously and wait for completion
    private func runSyncScript(_ item: ManifestItem) -> Int32 {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: item.file)
        
        // Set working directory to script location
        if let scriptDir = URL(fileURLWithPath: item.file).deletingLastPathComponent() as URL? {
            task.currentDirectoryURL = scriptDir
        }
        
        // Set environment
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = Self.scriptPATH()
        // Lets a preflight script tell whether this build understands baseline
        // mode before it returns the baseline exit code.
        environment["BOOTSTRAPMATE_BASELINE_EXIT_CODE"] = String(PreflightDecision.baselineExitCode)
        task.environment = environment
        
        // Capture output
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        task.standardOutput = outputPipe
        task.standardError = errorPipe
        
        do {
            try task.run()
        } catch {
            Logger.error("Could not run script: \(error.localizedDescription)")
            return -1
        }

        let (outputData, errorData) = drain(outputPipe, errorPipe)
        task.waitUntilExit()

        // Log output
        Logger.output(
            from: item.file,
            stdout: String(data: outputData, encoding: .utf8),
            stderr: String(data: errorData, encoding: .utf8)
        )
        
        let exitCode = task.terminationStatus
        
        if exitCode == 0 {
            Logger.success("Script succeeded: \(item.file)")
        } else {
            Logger.info("Script exited with code \(exitCode): \(item.file)")
        }
        
        return exitCode
    }
    
    /// Reads both pipes to the end, at the same time. Call it before waiting
    /// for the script: one that writes more than a pipe holds blocks until it
    /// is read, on whichever of the two is full.
    private func drain(_ output: Pipe, _ error: Pipe) -> (Data, Data) {
        nonisolated(unsafe) var errorData = Data()
        let errorRead = DispatchGroup()
        let errorHandle = error.fileHandleForReading
        DispatchQueue.global().async(group: errorRead) {
            errorData = errorHandle.readDataToEndOfFile()
        }
        let outputData = output.fileHandleForReading.readDataToEndOfFile()
        errorRead.wait()
        return (outputData, errorData)
    }

    /// Run a script in the console user's context.
    ///
    /// `launchctl asuser` only moves the process into the target user's GUI
    /// bootstrap namespace — it does not drop privileges — so the script is
    /// handed to `sudo -u` as well. Without that the script would still run as
    /// root, with root's HOME and user defaults domain, which is exactly what a
    /// `userscript` must not do.
    public func runAsUser(_ item: ManifestItem, uid: uid_t, username: String) -> Bool {
        Logger.debug("Running user script as \(username) (uid \(uid)): \(item.file)")

        let ok = ManifestManager.shared.downloadIfNeeded(item)
        if !ok {
            Logger.error("Failed to prepare user script: \(item.file)")
            return false
        }

        if DryRun.isEnabled {
            Logger.info("[Dry Run] Would run \(item.file) as \(username)")
            return true
        }

        do {
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: item.file)
        } catch {
            Logger.warning("Could not set executable permission: \(error.localizedDescription)")
        }

        // Use launchctl to enter the user's GUI domain, and sudo to become them
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        task.arguments = ["asuser", String(uid), "/usr/bin/sudo", "-u", username, item.file]

        // Set working directory to script location
        task.currentDirectoryURL = URL(fileURLWithPath: item.file).deletingLastPathComponent()

        // Set environment
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = Self.scriptPATH()
        task.environment = environment

        // Async execution (donotwait): fire and forget, no pipes to drain
        if item.donotwait == true {
            do {
                try task.run()
                Logger.info("Launched user script asynchronously: \(item.file)")
                return true
            } catch {
                Logger.error("Could not launch user script: \(error.localizedDescription)")
                return false
            }
        }

        // Capture output
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        task.standardOutput = outputPipe
        task.standardError = errorPipe

        do {
            try task.run()
        } catch {
            Logger.error("Could not run user script: \(error.localizedDescription)")
            return false
        }

        let (outputData, errorData) = drain(outputPipe, errorPipe)
        task.waitUntilExit()

        // Log output
        Logger.output(
            from: item.file,
            stdout: String(data: outputData, encoding: .utf8),
            stderr: String(data: errorData, encoding: .utf8)
        )

        let exitCode = task.terminationStatus

        if exitCode == 0 {
            Logger.success("User script completed: \(item.file)")
            return true
        }

        Logger.error("User script exited with code \(exitCode): \(item.file)")
        return false
    }
}
