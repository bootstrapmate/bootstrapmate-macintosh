//
//  DialogManager.swift
//  BootstrapMate
//
//  SwiftDialog integration for user-facing progress UI during enrollment.
//  Gracefully degrades to headless mode if SwiftDialog is not available.
//

import Foundation

public final class DialogManager {
    nonisolated(unsafe) public static let shared = DialogManager()
    
    /// Where the dialog command lives, in the order tried: inside the Managed
    /// Notifications Dialog app, then the link older builds of that tool
    /// installed, which is all a Mac that has not been upgraded has.
    static let dialogPathCandidates = [
        "/Applications/Utilities/Managed Notifications Dialog.app/Contents/MacOS/managednotificationsdialog",
        "/usr/local/bin/dialog"
    ]

    /// The first candidate that is an executable file, or nil when none is.
    static func resolveDialogPath(
        candidates: [String] = dialogPathCandidates,
        isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> String? {
        candidates.first(where: isExecutable)
    }

    // SwiftDialog paths
    private let dialogPath: String
    private let defaultCommandFile = "/var/tmp/dialog.log"
    /// The swiftDialog authorisation key, for when a configuration profile
    /// forces AuthorisationKey and dialog shows nothing to a caller without it.
    private let authorisationKeyPath = "/Library/Managed Notifications/.authkey"
    
    // State
    private var dialogProcess: Process?
    private var commandFilePath: String
    private var isAvailable: Bool = false
    private var isRunning: Bool = false
    private var totalItems: Int = 0
    private var completedItems: Int = 0
    
    private init() {
        self.commandFilePath = defaultCommandFile
        let resolved = Self.resolveDialogPath()
        self.dialogPath = resolved ?? Self.dialogPathCandidates[0]
        self.isAvailable = resolved != nil
        
        if !isAvailable {
            Logger.debug("SwiftDialog not found at \(Self.dialogPathCandidates.joined(separator: " or ")) - running in headless mode")
        }
    }
    
    // MARK: - Public API
    
    /// Check if SwiftDialog is available
    public func isDialogAvailable() -> Bool {
        return isAvailable
    }
    
    /// Initialize and launch the dialog window
    public func initialize(
        title: String,
        message: String,
        totalPackages: Int,
        icon: String? = nil,
        blurScreen: Bool = false
    ) {
        guard isAvailable else {
            Logger.debug("Dialog not available, skipping initialization")
            return
        }
        
        // Reset state
        self.totalItems = totalPackages
        self.completedItems = 0
        
        // Clear command file
        clearCommandFile()
        
        // Build dialog arguments
        var arguments: [String] = [
            "--title", title,
            "--message", message,
            "--progress", String(totalPackages),
            "--progresstext", "Preparing...",
            "--commandfile", commandFilePath,
            "--button1text", "Please Wait",
            "--button1disabled"
        ]
        
        if let iconPath = icon, !iconPath.isEmpty {
            arguments.append(contentsOf: ["--icon", iconPath])
        } else {
            // Use SF Symbol for default icon
            arguments.append(contentsOf: ["--icon", "SF=gearshape.2.fill"])
        }
        
        if blurScreen {
            arguments.append("--blurscreen")
        }
        
        // Launch dialog process
        launchDialog(arguments: arguments)
    }
    
    /// Add a new list item with initial status
    public func addListItem(
        name: String,
        status: DialogStatus = .pending,
        statusText: String = ""
    ) {
        let command = buildListItemCommand(
            action: "add",
            title: name,
            status: status,
            statusText: statusText
        )
        writeCommand(command)
        Logger.debug("Dialog: Added list item '\(name)' with status \(status.rawValue)")
    }
    
    /// Update an existing list item's status
    public func updateListItem(
        name: String,
        status: DialogStatus,
        statusText: String = ""
    ) {
        // SwiftDialog uses simplified syntax for updates
        let statusStr = statusText.isEmpty ? status.rawValue : "\(status.rawValue), statustext: \(statusText)"
        let command = "listitem: title: \(name), status: \(statusStr)"
        writeCommand(command)
        
        // Track completion for progress
        if status == .success || status == .fail {
            completedItems += 1
            let progressPercent = totalItems > 0 ? (completedItems * 100) / totalItems : 0
            updateProgress(percent: progressPercent)
        }
    }
    
    /// Update the progress bar value (0-100)
    public func updateProgress(percent: Int) {
        writeCommand("progress: \(min(100, max(0, percent)))")
    }
    
    /// Update the progress bar text
    public func updateProgressText(text: String) {
        writeCommand("progresstext: \(text)")
    }
    
    /// Update the dialog title
    public func updateTitle(title: String) {
        writeCommand("title: \(title)")
    }
    
    /// Update the dialog message
    public func updateMessage(message: String) {
        writeCommand("message: \(message)")
    }
    
    /// Mark progress as complete
    public func complete(message: String = "Setup Complete") {
        updateProgressText(text: message)
        writeCommand("progress: complete")
        writeCommand("button1text: Done")
        writeCommand("button1: enable")
        Logger.info("Dialog: Marked as complete")
    }
    
    /// Close the dialog window
    public func close() {
        guard isRunning else { return }
        
        writeCommand("quit:")
        
        // Give dialog time to close gracefully using Thread.sleep instead of async
        Thread.sleep(forTimeInterval: 0.5)
        terminateDialog()
    }
    
    /// Force terminate the dialog (for error scenarios)
    public func terminateDialog() {
        guard isRunning, let process = dialogProcess else { return }
        
        if process.isRunning {
            process.terminate()
        }
        
        dialogProcess = nil
        isRunning = false
        Logger.debug("Dialog process terminated")
    }
    
    // MARK: - Private Methods
    
    private func launchDialog(arguments: [String]) {
        guard !isRunning else {
            Logger.warning("Dialog already running, skipping launch")
            return
        }
        
        let process = Process()
        process.executableURL = URL(fileURLWithPath: dialogPath)
        process.arguments = arguments
        process.environment = Self.dialogEnvironment(
            base: ProcessInfo.processInfo.environment,
            key: Self.authorisationKey(at: authorisationKeyPath))
        
        // Don't capture output - let it run independently
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        
        do {
            try process.run()
            dialogProcess = process
            isRunning = true
            Logger.info("SwiftDialog launched successfully")
        } catch {
            Logger.error("Failed to launch SwiftDialog: \(error.localizedDescription)")
            isRunning = false
        }
    }
    
    /// The key in `path`, when only a trusted account could have written it.
    /// The file is read rather than passed along by name, so a key that is
    /// missing or untrusted leaves dialog to run as it would with no key.
    static func authorisationKey(at path: String) -> String? {
        guard FileTrust.isTrustedFile(path),
              let data = FileManager.default.contents(atPath: path),
              let text = String(data: data, encoding: .utf8)
        else { return nil }
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty ? nil : key
    }

    /// dialog's environment: ours, with the key in DIALOG_AUTH_KEY. The key goes
    /// in the environment, which only root and the process's own account can
    /// read, never in the arguments, which every account can see.
    static func dialogEnvironment(base: [String: String], key: String?) -> [String: String] {
        var environment = base
        environment.removeValue(forKey: "DIALOG_AUTH_KEY")
        if let key { environment["DIALOG_AUTH_KEY"] = key }
        return environment
    }

    private func writeCommand(_ command: String) {
        guard isAvailable && isRunning else { return }
        // The command file sits in a directory every account can write, so it
        // is opened without following a link, and only a file this process
        // owns is written to.
        let fd = Darwin.open(commandFilePath, O_WRONLY | O_APPEND | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o644)
        guard fd >= 0 else {
            Logger.debug("Failed to open dialog command file \(commandFilePath): errno \(errno)")
            return
        }
        defer { Darwin.close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_mode & S_IFMT == S_IFREG else {
            Logger.warning("Not writing to dialog command file \(commandFilePath): it is not a file this process owns")
            return
        }
        let data = Array((command + "\n").utf8)
        _ = data.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
    }

    /// Replaces whatever is at the command file, a link included, with a new
    /// empty file this process owns.
    private func clearCommandFile() {
        do {
            try FileTrust.writeNewFile(Data(), to: commandFilePath)
        } catch {
            Logger.debug("Failed to clear command file: \(error.localizedDescription)")
        }
    }
    
    private func buildListItemCommand(
        action: String,
        title: String,
        status: DialogStatus,
        statusText: String
    ) -> String {
        var command = "listitem: \(action), title: \(title), status: \(status.rawValue)"
        if !statusText.isEmpty {
            command += ", statustext: \(statusText)"
        }
        return command
    }
}

// MARK: - Dialog Status Enum

public enum DialogStatus: String {
    case none = "none"
    case pending = "pending"
    case wait = "wait"
    case success = "success"
    case fail = "fail"
    case error = "error"
    case progress = "progress"
}

// MARK: - Convenience Extension for Package Processing

public extension DialogManager {
    
    /// Helper for package download phase
    func notifyDownloadStarted(packageName: String) {
        updateListItem(name: packageName, status: .wait, statusText: "Downloading...")
        updateProgressText(text: "Downloading \(packageName)...")
    }
    
    /// Helper for package installation phase
    func notifyInstallStarted(packageName: String) {
        updateListItem(name: packageName, status: .wait, statusText: "Installing...")
        updateProgressText(text: "Installing \(packageName)...")
    }
    
    /// Helper for package success
    func notifyPackageSuccess(packageName: String) {
        updateListItem(name: packageName, status: .success, statusText: "Installed")
    }
    
    /// Helper for package failure
    func notifyPackageFailure(packageName: String, error: String) {
        updateListItem(name: packageName, status: .fail, statusText: error)
    }
    
    /// Helper for package skipped
    func notifyPackageSkipped(packageName: String, reason: String = "Already installed") {
        updateListItem(name: packageName, status: .success, statusText: reason)
    }
    
    /// Helper for phase transition
    func notifyPhaseStarted(phase: String) {
        updateProgressText(text: "Phase: \(phase)")
        Logger.writeSection("Processing \(phase) packages")
    }
}
