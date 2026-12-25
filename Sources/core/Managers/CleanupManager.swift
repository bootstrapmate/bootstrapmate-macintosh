//  CleanupManager.swift
//  BootstrapMate
//
//  Ported from the installapplications Swift migration.
//

import Foundation

public class CleanupManager {
    nonisolated(unsafe) public static let shared = CleanupManager()

    public func registerLaunchDaemon(identifier: String, executablePath: String) throws {
        let plistContent: [String: Any] = [
            "Label": identifier,
            "ProgramArguments": [executablePath, "--cli"],
            "RunAtLoad": true,
            "KeepAlive": false
        ]

        let plistPath = "/Library/LaunchDaemons/\(identifier).plist"
        let plistURL = URL(fileURLWithPath: plistPath)
        let plistData = try PropertyListSerialization.data(fromPropertyList: plistContent, format: .xml, options: 0)

        try plistData.write(to: plistURL, options: [.atomic])
        try setPermissions(path: plistPath, permissions: 0o644)

        let loadTask = Process()
        loadTask.launchPath = "/bin/launchctl"
        loadTask.arguments = ["load", plistPath]
        try loadTask.run()
        loadTask.waitUntilExit()
    }

    public func registerLaunchAgent(identifier: String, path: String, userUID: uid_t) {
        let plistPath = "/Library/LaunchAgents/\(identifier).plist"
        let plist: [String: Any] = [
            "Label": identifier,
            "ProgramArguments": [path],
            "RunAtLoad": true
        ]

        do {
            let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try plistData.write(to: URL(fileURLWithPath: plistPath))
            Logger.log("LaunchAgent \(identifier) registered successfully at \(plistPath).")

            try FileManager.default.setAttributes([.posixPermissions: 0o644, .ownerAccountID: userUID],
                                                  ofItemAtPath: plistPath)
            Logger.log("Set ownership to UID \(userUID) for LaunchAgent \(identifier).")

        } catch {
            Logger.log("Failed to register LaunchAgent \(identifier): \(error.localizedDescription)")
        }
    }

    /// Runs a system command. Replaceable so a test can see which restart
    /// command is issued, and when, without restarting the Mac.
    public var runCommand: (_ path: String, _ arguments: [String]) -> Void = { path, arguments in
        let task = Process()
        task.executableURL = URL(fileURLWithPath: path)
        task.arguments = arguments
        do {
            try task.run()
            task.waitUntilExit()
            if task.terminationStatus != 0 {
                Logger.log("\(path) exited with status \(task.terminationStatus)")
            }
        } catch {
            Logger.log("Failed to run \(path): \(error.localizedDescription)")
        }
    }

    /// Set once the restart is about to be issued, so the SIGTERM it sends is
    /// not taken for an interrupted run.
    public private(set) var isRestartRequested = false

    public func triggerReboot(after seconds: Int) {
        Logger.log("Triggering reboot in \(seconds) seconds.")
        // Waits here: the caller exits as soon as this returns, and a restart
        // queued for later would be lost with the process.
        Thread.sleep(forTimeInterval: TimeInterval(seconds))
        isRestartRequested = true
        // shutdown, not an Apple event to System Events: the run is a root
        // LaunchDaemon, often with nobody logged in to receive one.
        runCommand("/sbin/shutdown", ["-r", "now"])
    }

    public func removeLaunchDaemon(identifier: String) {
        Logger.log("Removing LaunchDaemon: \(identifier)")
        let removeTask = Process()
        removeTask.launchPath = "/bin/launchctl"
        removeTask.arguments = ["remove", identifier]
        removeTask.launch()
        removeTask.waitUntilExit()

        let plistPath = "/Library/LaunchDaemons/\(identifier).plist"
        if FileManager.default.fileExists(atPath: plistPath) {
            try? FileManager.default.removeItem(atPath: plistPath)
        }
    }
    
    /// Cleans the cache directory (removes all files in /Library/Managed Bootstrap/cache/)
    /// Called after a successful bootstrap run when retainCache is false.
    public func cleanCache(at cacheDir: String = BootstrapMateConstants.cacheDirectory) {
        Logger.debug("Cleaning cache directory: \(cacheDir)")
        
        guard FileManager.default.fileExists(atPath: cacheDir) else {
            Logger.debug("Cache directory doesn't exist, nothing to clean")
            return
        }
        
        do {
            let files = try FileManager.default.contentsOfDirectory(atPath: cacheDir)
            var filesRemoved = 0
            
            for file in files {
                let filePath = (cacheDir as NSString).appendingPathComponent(file)
                try FileManager.default.removeItem(atPath: filePath)
                filesRemoved += 1
            }
            
            if filesRemoved > 0 {
                Logger.info("Cache cleaned: \(filesRemoved) file(s) removed from \(cacheDir)")
            } else {
                Logger.debug("Cache directory empty, no files to remove")
            }
        } catch {
            Logger.warning("Failed to clean cache: \(error.localizedDescription)")
        }
    }
}

private func setPermissions(path: String, permissions: Int) throws {
    try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: path)
}
