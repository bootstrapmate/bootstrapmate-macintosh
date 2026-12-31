import Testing
import Foundation
import CryptoKit
import Network
@testable import BootstrapMateCore

@Suite("BootstrapMateCore Tests")
struct BootstrapMateCoreTests {
    @Test("Placeholder test")
    func placeholder() {
        #expect(true)
    }
}

// MARK: - ReportManager Tests

@Suite("ReportManager Tests")
struct ReportManagerTests {

    @Test("Payload contains the core run-summary fields")
    func payloadShape() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let end = Date(timeIntervalSince1970: 1_000_042)
        let payload = ReportManager.buildPayload(
            success: true,
            startTime: start,
            endTime: end,
            version: "2026.06.14.1200",
            runId: "test-run-id",
            manifestUrl: "https://example.com/manifest.json",
            phases: ["Userland": ["stage": "Completed", "exitCode": 0]]
        )

        #expect(payload["tool"] as? String == "BootstrapMate")
        #expect(payload["platform"] as? String == "macOS")
        #expect(payload["success"] as? Bool == true)
        #expect(payload["runId"] as? String == "test-run-id")
        #expect(payload["version"] as? String == "2026.06.14.1200")
        #expect(payload["durationSeconds"] as? Int == 42)
        #expect(payload["manifestUrl"] as? String == "https://example.com/manifest.json")
        #expect(payload["phases"] != nil)
    }

    @Test("Payload serializes to JSON")
    func payloadSerializes() throws {
        let payload = ReportManager.buildPayload(
            success: false,
            startTime: Date(timeIntervalSince1970: 0),
            endTime: Date(timeIntervalSince1970: 5),
            version: "v",
            runId: "r",
            manifestUrl: "",
            phases: [:]
        )
        let data = try JSONSerialization.data(withJSONObject: payload)
        #expect(data.isEmpty == false)
    }
}

// MARK: - SignatureVerifier Tests

@Suite("SignatureVerifier Tests")
struct SignatureVerifierTests {

    private static let sampleSignedOutput = """
    Package "Example.pkg":
       Status: signed by a certificate trusted by macOS
       Certificate Chain:
        1. Developer ID Installer: Example Corp (AB12CD34EF)
           SHA256 Fingerprint:
               ...
        2. Developer ID Certification Authority
        3. Apple Root CA
    """

    @Test("Parses Team ID from leaf certificate line")
    func parsesTeamID() {
        #expect(SignatureVerifier.parseTeamID(from: Self.sampleSignedOutput) == "AB12CD34EF")
    }

    @Test("Returns nil when no Team ID is present")
    func noTeamID() {
        let output = "Package \"x.pkg\":\n   Status: no signature"
        #expect(SignatureVerifier.parseTeamID(from: output) == nil)
    }

    @Test("Signed package is allowed")
    func signedAllowed() {
        let decision = SignatureVerifier.shared.decide(.signed(teamID: "AB12CD34EF"), allowUnsigned: false)
        #expect(decision == .allow)
    }

    @Test("Untrusted package is denied by default")
    func untrustedDeniedByDefault() {
        let decision = SignatureVerifier.shared.decide(.untrusted(reason: "no signature"), allowUnsigned: false)
        if case .deny = decision { } else { Issue.record("expected deny") }
    }

    @Test("Untrusted package is allowed when allowUnsigned is set")
    func untrustedAllowedWhenOptedIn() {
        let decision = SignatureVerifier.shared.decide(.untrusted(reason: "no signature"), allowUnsigned: true)
        #expect(decision == .allow)
    }

    @Test("Team ID mismatch is denied even when allowUnsigned is set")
    func mismatchNeverBypassed() {
        let decision = SignatureVerifier.shared.decide(
            .teamIDMismatch(found: "ZZ99ZZ99ZZ", expected: "AB12CD34EF"),
            allowUnsigned: true
        )
        if case .deny = decision { } else { Issue.record("expected deny on Team ID mismatch") }
    }
}

// MARK: - ManifestDecoder Tests

@Suite("ManifestDecoder Tests")
struct ManifestDecoderTests {

    // Minimal valid manifest in both formats for testing
    private static let jsonManifest = """
    {
        "preflight": [
            {
                "file": "/tmp/preflight.sh",
                "hash": "abc123",
                "url": "https://example.com/preflight.sh",
                "type": "rootscript",
                "name": "Preflight"
            }
        ],
        "setupassistant": [],
        "userland": []
    }
    """

    private static let yamlManifest = """
    preflight:
      - file: /tmp/preflight.sh
        hash: abc123
        url: https://example.com/preflight.sh
        type: rootscript
        name: Preflight
    setupassistant: []
    userland: []
    """

    // MARK: - JSON Decoding

    @Test("Decode JSON manifest with .json URL hint")
    func decodeJSONWithHint() throws {
        let data = Data(Self.jsonManifest.utf8)
        let manifest = try ManifestDecoder.decode(
            BootstrapManifest.self,
            from: data,
            urlHint: "https://example.com/manifest.json"
        )
        #expect(manifest.preflight?.count == 1)
        #expect(manifest.preflight?.first?.name == "Preflight")
        #expect(manifest.preflight?.first?.type == "rootscript")
        #expect(manifest.setupassistant?.isEmpty == true)
    }

    @Test("Decode JSON manifest without URL hint (fallback)")
    func decodeJSONNoHint() throws {
        let data = Data(Self.jsonManifest.utf8)
        let manifest = try ManifestDecoder.decode(
            BootstrapManifest.self,
            from: data
        )
        #expect(manifest.preflight?.count == 1)
        #expect(manifest.preflight?.first?.hash == "abc123")
    }

    // MARK: - YAML Decoding

    @Test("Decode YAML manifest with .yaml URL hint")
    func decodeYAMLWithYamlHint() throws {
        let data = Data(Self.yamlManifest.utf8)
        let manifest = try ManifestDecoder.decode(
            BootstrapManifest.self,
            from: data,
            urlHint: "https://example.com/manifest.yaml"
        )
        #expect(manifest.preflight?.count == 1)
        #expect(manifest.preflight?.first?.name == "Preflight")
        #expect(manifest.preflight?.first?.url == "https://example.com/preflight.sh")
    }

    @Test("Decode YAML manifest with .yml URL hint")
    func decodeYAMLWithYmlHint() throws {
        let data = Data(Self.yamlManifest.utf8)
        let manifest = try ManifestDecoder.decode(
            BootstrapManifest.self,
            from: data,
            urlHint: "https://example.com/manifest.yml"
        )
        #expect(manifest.preflight?.count == 1)
        #expect(manifest.preflight?.first?.type == "rootscript")
    }

    @Test("Decode YAML manifest without URL hint (fallback from JSON)")
    func decodeYAMLNoHint() throws {
        let data = Data(Self.yamlManifest.utf8)
        let manifest = try ManifestDecoder.decode(
            BootstrapManifest.self,
            from: data
        )
        #expect(manifest.preflight?.count == 1)
        #expect(manifest.preflight?.first?.file == "/tmp/preflight.sh")
    }

    // MARK: - Format Detection

    @Test("URL with query params still detects extension")
    func urlWithQueryParams() throws {
        let data = Data(Self.yamlManifest.utf8)
        let manifest = try ManifestDecoder.decode(
            BootstrapManifest.self,
            from: data,
            urlHint: "https://example.com/manifest.yaml?token=abc"
        )
        #expect(manifest.preflight?.count == 1)
    }

    @Test("Extensionless URL falls back correctly for JSON")
    func extensionlessJSON() throws {
        let data = Data(Self.jsonManifest.utf8)
        let manifest = try ManifestDecoder.decode(
            BootstrapManifest.self,
            from: data,
            urlHint: "https://example.com/api/manifest"
        )
        #expect(manifest.preflight?.count == 1)
    }

    @Test("Extensionless URL falls back correctly for YAML")
    func extensionlessYAML() throws {
        let data = Data(Self.yamlManifest.utf8)
        let manifest = try ManifestDecoder.decode(
            BootstrapManifest.self,
            from: data,
            urlHint: "https://example.com/api/manifest"
        )
        #expect(manifest.preflight?.count == 1)
    }

    // MARK: - Error Cases

    @Test("Invalid data throws error")
    func invalidDataThrows() {
        let garbage = Data("not valid json or yaml content ][}{".utf8)
        #expect(throws: Error.self) {
            try ManifestDecoder.decode(
                BootstrapManifest.self,
                from: garbage,
                urlHint: "https://example.com/bad.json"
            )
        }
    }

    // MARK: - BootstrapConfig (ConfigManager path)

    private static let jsonConfig = """
    {
        "preflight": [
            {
                "file": "/tmp/pre.sh",
                "hash": "def456",
                "url": "https://example.com/pre.sh",
                "type": "rootscript"
            }
        ],
        "setupassistant": [],
        "userland": []
    }
    """

    private static let yamlConfig = """
    preflight:
      - file: /tmp/pre.sh
        hash: def456
        url: https://example.com/pre.sh
        type: rootscript
    setupassistant: []
    userland: []
    """

    @Test("Decode BootstrapConfig from JSON")
    func decodeConfigJSON() throws {
        let data = Data(Self.jsonConfig.utf8)
        let config = try ManifestDecoder.decode(
            BootstrapConfig.self,
            from: data,
            urlHint: "https://example.com/config.json"
        )
        #expect(config.preflight.count == 1)
        #expect(config.preflight.first?.hash == "def456")
    }

    @Test("Decode BootstrapConfig from YAML")
    func decodeConfigYAML() throws {
        let data = Data(Self.yamlConfig.utf8)
        let config = try ManifestDecoder.decode(
            BootstrapConfig.self,
            from: data,
            urlHint: "https://example.com/config.yaml"
        )
        #expect(config.preflight.count == 1)
        #expect(config.preflight.first?.hash == "def456")
    }

    // MARK: - Full Manifest with All Fields

    private static let fullYAMLManifest = """
    preflight:
      - file: /tmp/preflight.sh
        hash: abc123
        url: https://example.com/preflight.sh
        type: rootscript
        name: Preflight Check
        retries: 3
        retrywait: 5
        followRedirects: true
        donotwait: false
    setupassistant:
      - file: /tmp/munki.pkg
        hash: def456
        url: https://example.com/munki.pkg
        type: package
        name: Munki Tools
        packageid: com.googlecode.munki.core
        version: "6.0.0"
        retries: 2
        retrywait: 10
    userland:
      - file: /tmp/user.sh
        hash: ghi789
        url: https://example.com/user.sh
        type: userscript
        name: User Setup
        skipIf: x86_64
    """

    @Test("Decode full YAML manifest with all item fields")
    func fullYAMLManifestAllFields() throws {
        let data = Data(Self.fullYAMLManifest.utf8)
        let manifest = try ManifestDecoder.decode(
            BootstrapManifest.self,
            from: data,
            urlHint: "https://example.com/full.yml"
        )

        // Preflight
        let pre = try #require(manifest.preflight?.first)
        #expect(pre.name == "Preflight Check")
        #expect(pre.retries?.value == 3)
        #expect(pre.retrywait?.value == 5)
        #expect(pre.followRedirects == true)
        #expect(pre.donotwait == false)

        // Setup assistant
        let setup = try #require(manifest.setupassistant?.first)
        #expect(setup.type == "package")
        #expect(setup.packageid == "com.googlecode.munki.core")
        #expect(setup.version == "6.0.0")

        // Userland
        let user = try #require(manifest.userland?.first)
        #expect(user.skipIf == "x86_64")
    }
}

// MARK: - Logger Tests

@Suite("Logger Tests")
struct LoggerTests {

    private static let linePattern = #"^\[\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\] (DEBUG|INFO |WARN |ERROR) \S.*$"#

    private static func localDate(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        return calendar.date(from: components)!
    }

    private static func makeTempDirectory() throws -> String {
        let path = NSTemporaryDirectory() + "bootstrapmate-tests-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return path
    }

    @Test("Line format is timestamp, padded level, message")
    func lineFormat() {
        let date = Self.localDate(year: 2026, month: 9, day: 1, hour: 13, minute: 15, second: 14)
        #expect(Logger.formatLine(level: .info, message: "Session started", date: date)
            == "[2026-09-01 13:15:14] INFO  Session started")
        #expect(Logger.formatLine(level: .error, message: "Failed to load manifest", date: date)
            == "[2026-09-01 13:15:14] ERROR Failed to load manifest")
        #expect(Logger.formatLine(level: .warning, message: "Retrying", date: date)
            == "[2026-09-01 13:15:14] WARN  Retrying")
        #expect(Logger.formatLine(level: .debug, message: "Detail", date: date)
            == "[2026-09-01 13:15:14] DEBUG Detail")
        #expect(Logger.formatLine(level: .success, message: "Done", date: date)
            == "[2026-09-01 13:15:14] INFO  Done")
    }

    @Test func fileLinesStampEveryLineAndDropBlanks() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let stamp = formatter.string(from: date)
        let lines = Logger.fileLines(level: .info, message: "first\r\n\nsecond  \r\n", date: date)
        #expect(lines == ["[\(stamp)] INFO  first", "[\(stamp)] INFO  second"])
        #expect(Logger.fileLines(level: .info, message: "\n  \n", date: date).isEmpty)
    }

    @Test func sessionTeardownIsRecordedOnceBegun() {
        SessionTeardown.begin()
        #expect(SessionTeardown.isUnderway)
    }

    @Test func stderrLinesKeepTheLevelTheyState() {
        #expect(Logger.stderrLevel("2026-12-08 10:00:05 - INFO - Starting Inventory Enrollment") == .info)
        #expect(Logger.stderrLevel("ERROR: could not reach the server") == .error)
        #expect(Logger.stderrLevel("[DEBUG] payload size 12") == .debug)
        #expect(Logger.stderrLevel("WARNING: retrying") == .warning)
        #expect(Logger.stderrLevel("curl: (6) Could not resolve host") == .warning)
        #expect(Logger.stderrLevel("error: none, info only") == .warning)
    }

    @Test func outputLinesAreTaggedAndNamedForTheirSource() {
        let text = Logger.prefixLines("Starting cleanup...\n\nDone.\n", with: "[OUTPUT] preflight.sh: ")
        #expect(text == "[OUTPUT] preflight.sh: Starting cleanup...\n[OUTPUT] preflight.sh: Done.")
    }

    @Test("Every line written to the log file matches the convention")
    func fileLinesMatchConvention() throws {
        let directory = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(atPath: directory) }

        Logger.initialize(logDirectory: directory, version: "test", verboseConsole: false, silentMode: true)
        Logger.info("Session started")
        Logger.warning("Something odd")
        Logger.error("Failed to load manifest")
        Logger.debug("Detail")
        Logger.writeSection("Preflight")
        Logger.writeSuccess("Installed")

        let path = try #require(Logger.getLogFilePath())
        #expect(path.hasPrefix(directory))
        // The run's log lives in its session directory: logs/YYYY-MM-DD/HHMMSS/bootstrap.log.
        let relative = String(path.dropFirst(directory.count + 1))
        #expect(relative.range(of: #"^\d{4}-\d{2}-\d{2}/\d{6}(_\d)?/bootstrap\.log$"#, options: .regularExpression) != nil,
                "unexpected log path: \(relative)")
        let sessionDirectory = (path as NSString).deletingLastPathComponent
        #expect(FileManager.default.fileExists(atPath: sessionDirectory + "/events.jsonl"))
        #expect(FileManager.default.fileExists(atPath: sessionDirectory + "/session.json"))

        let content = try String(contentsOfFile: path, encoding: .utf8)
        let lines = content.split(separator: "\n").map(String.init)
        #expect(lines.count >= 18)
        for line in lines {
            #expect(line.range(of: Self.linePattern, options: .regularExpression) != nil, "unexpected line: \(line)")
        }
        #expect(lines.contains { $0.hasSuffix("] INFO  Session started") })
        #expect(lines.contains { $0.hasSuffix("] WARN  Something odd") })
        #expect(lines.contains { $0.hasSuffix("] ERROR Failed to load manifest") })
        #expect(lines.contains { $0.hasSuffix("] DEBUG Detail") })
        #expect(lines.contains { $0.hasSuffix("] INFO  [SECTION] Preflight") })
        #expect(!content.contains("WARNING"))
        #expect(!content.contains("] SUCCESS"))
    }

    @Test("Retention removes only .log files older than the window")
    func retentionSweep() throws {
        let directory = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(atPath: directory) }

        let fm = FileManager.default
        let now = Date()
        let day: TimeInterval = 24 * 60 * 60

        func create(_ name: String, ageInDays: Double) throws {
            let path = (directory as NSString).appendingPathComponent(name)
            fm.createFile(atPath: path, contents: Data("x".utf8))
            try fm.setAttributes([.modificationDate: now.addingTimeInterval(-ageInDays * day)], ofItemAtPath: path)
        }

        try create("2026-07-01-120000.log", ageInDays: 45)
        try create("2026-07-20-120000.log", ageInDays: 31)
        try create("2026-08-25-120000.log", ageInDays: 7)
        try create("notes.txt", ageInDays: 90)
        let subdir = (directory as NSString).appendingPathComponent("archive.log")
        try fm.createDirectory(atPath: subdir, withIntermediateDirectories: false)
        try fm.setAttributes([.modificationDate: now.addingTimeInterval(-90 * day)], ofItemAtPath: subdir)

        let removed = Logger.pruneLogFiles(in: directory, olderThan: Logger.retentionInterval, now: now)
        #expect(removed == 2)

        let remaining = Set(try fm.contentsOfDirectory(atPath: directory))
        #expect(remaining == ["2026-08-25-120000.log", "notes.txt", "archive.log"])
    }

    @Test("Retention tolerates a missing directory")
    func retentionMissingDirectory() {
        let missing = NSTemporaryDirectory() + "bootstrapmate-missing-" + UUID().uuidString
        #expect(Logger.pruneLogFiles(in: missing, olderThan: Logger.retentionInterval) == 0)
    }
}

// MARK: - SessionLog Tests

@Suite("SessionLog Tests")
struct SessionLogTests {

    private func temporaryLogs() -> String {
        let path = NSTemporaryDirectory() + "bootstrapmate-session-" + UUID().uuidString
        try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return path
    }

    @Test("A run writes its files into logs/YYYY-MM-DD/HHMMSS")
    func sessionDirectoryIsSecondResolution() throws {
        let logs = temporaryLogs()
        let start = SessionLog.formatter("yyyy-MM-dd HH:mm:ss").date(from: "2026-09-03 04:11:07")!
        let session = try #require(SessionLog(logsDirectory: logs, version: "2026.09.03.0411", runType: "provisioning", start: start))

        #expect(session.sessionId == "2026-09-03-041107")
        #expect(session.sessionDir == logs + "/2026-09-03/041107")
        #expect(session.logFilePath.hasSuffix("/041107/bootstrap.log"))

        session.append(level: "INFO", message: "[SUCCESS] Installed Google Chrome", date: start)
        session.append(level: "ERROR", message: "postinstall returned 1", date: start)
        session.finish(end: start.addingTimeInterval(45))

        let events = try String(contentsOfFile: session.sessionDir + "/events.jsonl", encoding: .utf8)
            .split(separator: "\n").map(String.init)
        #expect(events.count == 2)
        let first = try #require(try JSONSerialization.jsonObject(with: Data(events[0].utf8)) as? [String: Any])
        #expect(first["event_type"] as? String == "item")
        #expect(first["status"] as? String == "SUCCESS")
        #expect(first["message"] as? String == "Installed Google Chrome")
        #expect(first["session_id"] as? String == "2026-09-03-041107")

        let record = try #require(try JSONSerialization.jsonObject(
            with: Data(contentsOf: URL(fileURLWithPath: session.sessionDir + "/session.json"))) as? [String: Any])
        #expect(record["status"] as? String == "partial_failure")
        #expect(record["duration_seconds"] as? Int == 45)
        #expect(record["tool_version"] as? String == "2026.09.03.0411")
        let summary = try #require(record["summary"] as? [String: Any])
        #expect(summary["errors"] as? Int == 1)
        #expect(summary["events"] as? Int == 2)
    }

    @Test("A second run in the same second gets a suffix")
    func sameSecondCollision() throws {
        let logs = temporaryLogs()
        let start = SessionLog.formatter("yyyy-MM-dd HH:mm:ss").date(from: "2026-09-03 04:11:07")!
        _ = try #require(SessionLog(logsDirectory: logs, version: "v", runType: "provisioning", start: start))
        let second = try #require(SessionLog(logsDirectory: logs, version: "v", runType: "provisioning", start: start))
        #expect(second.sessionId == "2026-09-03-041107_2")
    }

    @Test("A tagged message becomes an event type and status")
    func classification() {
        #expect(SessionLog.classify(level: "INFO", message: "[PROGRESS] Installing: Chrome").0 == "progress")
        #expect(SessionLog.classify(level: "INFO", message: "[PROGRESS] Installing: Chrome").1 == "PROGRESS")
        #expect(SessionLog.classify(level: "INFO", message: "[SKIPPED] Already current").1 == "SKIPPED")
        #expect(SessionLog.classify(level: "ERROR", message: "download failed").1 == "FAILED")
        #expect(SessionLog.classify(level: "INFO", message: "[OUTPUT] preinstall: hello").2 == "preinstall: hello")
        // An unknown bracket is left in the message rather than invented into a type.
        #expect(SessionLog.classify(level: "INFO", message: "[MDM] enrolled").2 == "[MDM] enrolled")
    }

    @Test("Retention removes day directories past the window")
    func retentionRemovesOldDays() throws {
        let logs = temporaryLogs()
        let now = SessionLog.formatter("yyyy-MM-dd HH:mm:ss").date(from: "2026-09-03 04:11:07")!
        let fm = FileManager.default
        for day in ["2026-07-01", "2026-08-30", "2026-09-03"] {
            try fm.createDirectory(atPath: logs + "/" + day + "/120000", withIntermediateDirectories: true)
        }

        let removed = SessionLog.prune(logsDirectory: logs, now: now)

        #expect(removed == 1)
        #expect(Set(try fm.contentsOfDirectory(atPath: logs)) == ["2026-08-30", "2026-09-03"])
    }
}

// MARK: - ArchitectureSkip Tests

@Suite("ArchitectureSkip Tests")
struct ArchitectureSkipTests {

    @Test("An item is skipped on the architecture its skipIf names")
    func skipsNamedArchitecture() {
        #expect(ArchitectureSkip.shouldSkip("arm64", currentArch: "arm64") == true)
        #expect(ArchitectureSkip.shouldSkip("apple_silicon", currentArch: "arm64") == true)
        #expect(ArchitectureSkip.shouldSkip("x86_64", currentArch: "x86_64") == true)
        #expect(ArchitectureSkip.shouldSkip("intel", currentArch: "x86_64") == true)
    }

    @Test("An item runs on the other architecture")
    func runsOnOtherArchitecture() {
        #expect(ArchitectureSkip.shouldSkip("arm64", currentArch: "x86_64") == false)
        #expect(ArchitectureSkip.shouldSkip("apple_silicon", currentArch: "x86_64") == false)
        #expect(ArchitectureSkip.shouldSkip("x86_64", currentArch: "arm64") == false)
        #expect(ArchitectureSkip.shouldSkip("intel", currentArch: "arm64") == false)
    }

    @Test("Matching is case-insensitive")
    func caseInsensitive() {
        #expect(ArchitectureSkip.shouldSkip("ARM64", currentArch: "arm64") == true)
        #expect(ArchitectureSkip.shouldSkip("Intel", currentArch: "x86_64") == true)
        #expect(ArchitectureSkip.shouldSkip("Apple_Silicon", currentArch: "x86_64") == false)
    }

    @Test("An unrecognized value never skips")
    func unknownValueRuns() {
        #expect(ArchitectureSkip.shouldSkip("", currentArch: "arm64") == false)
        #expect(ArchitectureSkip.shouldSkip("ppc", currentArch: "arm64") == false)
        #expect(ArchitectureSkip.shouldSkip("ppc", currentArch: "x86_64") == false)
    }

    @Test("The current architecture is one of the two we support")
    func currentArchitectureIsKnown() {
        #expect(["arm64", "x86_64"].contains(ArchitectureSkip.currentArchitecture()))
    }
}

// MARK: - PreflightDecision Tests

@Suite("PreflightDecision Tests")
struct PreflightDecisionTests {

    @Test("Exit 0 skips the bootstrap")
    func exitZeroSkips() {
        #expect(PreflightDecision.from(exitCode: 0) == .skip)
    }

    @Test("Exit 2 selects baseline mode")
    func exitTwoIsBaseline() {
        #expect(PreflightDecision.baselineExitCode == 2)
        #expect(PreflightDecision.from(exitCode: 2) == .baseline)
    }

    @Test("Other positive exits run the full bootstrap")
    func positiveExitsProvision() {
        #expect(PreflightDecision.from(exitCode: 1) == .provision)
        #expect(PreflightDecision.from(exitCode: 3) == .provision)
        #expect(PreflightDecision.from(exitCode: 255) == .provision)
    }

    @Test("Negative exits fail the stage")
    func negativeExitsFail() {
        #expect(PreflightDecision.from(exitCode: -1) == .failed)
    }

    @Test("Items run in baseline unless they opt out")
    func baselineOptOut() throws {
        let json = """
        [
          {"file": "/tmp/a.pkg", "hash": "h", "url": "https://example.com/a.pkg", "type": "package"},
          {"file": "/tmp/b.sh", "hash": "h", "url": "https://example.com/b.sh", "type": "rootscript", "baseline": false}
        ]
        """
        let items = try JSONDecoder().decode([ManifestItem].self, from: Data(json.utf8))
        #expect(items[0].runsInBaseline == true)
        #expect(items[1].runsInBaseline == false)
    }
}

// MARK: - InstallLedger Tests

@Suite("InstallLedger Tests")
struct InstallLedgerTests {

    @Test("A recorded hash is found again, case-insensitively")
    func recordsAndFinds() {
        let path = NSTemporaryDirectory() + "ledger-\(UUID().uuidString)/installed.json"
        defer { try? FileManager.default.removeItem(atPath: (path as NSString).deletingLastPathComponent) }
        let ledger = InstallLedger(path: path)

        #expect(ledger.contains(hash: "abc123") == false)
        ledger.record(hash: "ABC123", name: "Example")
        #expect(ledger.contains(hash: "abc123") == true)
        #expect(InstallLedger(path: path).contains(hash: "other") == false)
    }

    @Test("An empty hash is never recorded or matched")
    func ignoresEmptyHash() {
        let path = NSTemporaryDirectory() + "ledger-\(UUID().uuidString)/installed.json"
        defer { try? FileManager.default.removeItem(atPath: (path as NSString).deletingLastPathComponent) }
        let ledger = InstallLedger(path: path)

        ledger.record(hash: "", name: "Example")
        #expect(ledger.contains(hash: "") == false)
    }
}

// MARK: - LastRun Tests

@Suite("LastRun Tests")
struct LastRunTests {

    private func temporaryDir() -> String {
        let path = NSTemporaryDirectory() + "bootstrapmate-lastrun-" + UUID().uuidString
        try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return path
    }

    private func record(status: String = "completed", items: [RunItem]) -> LastRunRecord {
        return LastRunRecord(
            sessionId: "2026-10-04-213210",
            runType: "provisioning",
            status: status,
            toolVersion: "2026.10.04.2130",
            startTime: "2026-10-04T21:32:10.512Z",
            endTime: "2026-10-04T21:47:55.020Z",
            durationSeconds: 945,
            errors: 0,
            warnings: 0,
            items: items
        )
    }

    @Test("A clean run prints counts and no failure list")
    func noFailures() {
        let line = LastRun.summaryLine(for: record(items: [
            RunItem(name: "Tools", stage: .setupassistant, result: .installed),
            RunItem(name: "Agent", stage: .setupassistant, result: .skipped),
            RunItem(name: "Dock", stage: .userland, result: .installed)
        ]))
        #expect(line == "2026-10-04T21:47Z provisioning completed v2026.10.04.2130 installed=2 skipped=1 failed=0")
    }

    @Test("Failures are listed by name and error")
    func failuresListed() {
        let line = LastRun.summaryLine(for: record(status: "partial_failure", items: [
            RunItem(name: "Tools", stage: .setupassistant, result: .installed),
            RunItem(name: "Agent", stage: .setupassistant, result: .failed, error: "Download failed"),
            RunItem(name: "Dock", stage: .userland, result: .failed, error: "Script\nfailed")
        ]))
        #expect(line == "2026-10-04T21:47Z provisioning partial_failure v2026.10.04.2130 installed=1 skipped=0 failed=2: Agent: Download failed; Dock: Script failed")
    }

    @Test("A running record uses the start time")
    func runningUsesStart() {
        var r = record(status: "running", items: [])
        r.endTime = nil
        #expect(LastRun.summaryLine(for: r).hasPrefix("2026-10-04T21:32Z provisioning running "))
    }

    @Test("A long failure list is cut to the limit")
    func truncation() {
        let items = (1...200).map {
            RunItem(name: "Package number \($0)", stage: .userland, result: .failed, error: "Installation failed")
        }
        let line = LastRun.summaryLine(for: record(status: "partial_failure", items: items))
        #expect(line.utf8.count <= LastRun.maxLineLength)
        #expect(line.utf8.count >= LastRun.maxLineLength - 3)
        #expect(line.hasSuffix("..."))
        #expect(line.contains("failed=200: Package number 1: Installation failed;"))
        #expect(!line.contains("\n"))
    }

    @Test("Truncation never splits a multi-byte character")
    func truncationIsCharacterSafe() {
        let cut = LastRun.truncate(String(repeating: "é", count: 20), to: 10)
        #expect(cut == "ééé...")
    }

    @Test("An absent file reports no run")
    func absentFile() {
        #expect(LastRun.summaryLine(path: temporaryDir() + "/last-run.json") == "no run recorded")
    }

    @Test("Error is kept only for failures")
    func errorOnlyOnFailure() {
        #expect(RunItem(name: "a", stage: .userland, result: .installed, error: "x").error == nil)
        #expect(RunItem(name: "a", stage: .userland, result: .failed, error: "x").error == "x")
    }

    @Test("A session writes last-run.json at start and at finish, with the corrected run type")
    func sessionWritesLastRun() throws {
        let root = temporaryDir()
        let logs = root + "/logs"
        let lastRunPath = root + "/last-run.json"
        let start = SessionLog.formatter("yyyy-MM-dd HH:mm:ss").date(from: "2026-10-04 14:32:10")!
        let session = try #require(SessionLog(
            logsDirectory: logs, version: "2026.10.04.1432", runType: "provisioning",
            lastRunPath: lastRunPath, start: start))

        let atStart = try #require(LastRun.read(from: lastRunPath))
        #expect(atStart.status == "running")
        #expect(atStart.runType == "provisioning")
        #expect(atStart.endTime == nil)
        let raw = try String(contentsOfFile: lastRunPath, encoding: .utf8)
        #expect(raw.contains("\"end_time\" : null"))

        session.setRunType("baseline")
        let sessionJSON = try #require(try JSONSerialization.jsonObject(
            with: Data(contentsOf: URL(fileURLWithPath: session.sessionDir + "/session.json"))) as? [String: Any])
        #expect(sessionJSON["run_type"] as? String == "baseline")
        #expect(LastRun.read(from: lastRunPath)?.runType == "baseline")

        session.recordItem(RunItem(name: "Tools", stage: .setupassistant, result: .installed))
        session.recordItem(RunItem(name: "Agent", stage: .setupassistant, result: .failed, error: "Download failed"))
        session.append(level: "ERROR", message: "Failed to download Agent", date: start)
        session.finish(end: start.addingTimeInterval(60))

        let atEnd = try #require(LastRun.read(from: lastRunPath))
        #expect(atEnd.status == "partial_failure")
        #expect(atEnd.runType == "baseline")
        #expect(atEnd.durationSeconds == 60)
        #expect(atEnd.errors == 1)
        #expect(atEnd.sessionId == session.sessionId)
        #expect(atEnd.items.count == 2)
        #expect(atEnd.items[1] == RunItem(name: "Agent", stage: .setupassistant, result: .failed, error: "Download failed"))
    }

    @Test("last-run.json sits beside the logs directory")
    func lastRunPathBesideLogs() {
        #expect(Logger.lastRunPath(forLogsDirectory: BootstrapMateConstants.logsDirectory) == BootstrapMateConstants.lastRunPath)
    }
}

@Suite("Deployment target Tests")
struct DeploymentTargetTests {

    /// The repository root, from this file's location in Tests/<target>/.
    private var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func read(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    @Test("Package.swift, the app's Info.plist and the preinstall gate name the same macOS")
    func floorsAgree() throws {
        let package = firstMatch(#"\.macOS\(\.v(\d+)\)"#, in: try read("Package.swift"))
        let plist = firstMatch(
            #"<key>LSMinimumSystemVersion</key>\s*<string>(\d+)\.0</string>"#,
            in: try read("packaging/resources/Info.plist.template")
        )
        let preinstall = firstMatch(#"MINIMUM_MACOS=(\d+)"#, in: try read("packaging/scripts/preinstall"))

        #expect(package != nil)
        #expect(package == plist)
        #expect(package == preinstall)
    }
}

// MARK: - DryRun Tests

/// Dry-run mode is one global switch, so these tests run one at a time and
/// always switch it back off.
@Suite("DryRun Tests", .serialized)
struct DryRunTests {

    private func temporaryDir() throws -> String {
        let path = NSTemporaryDirectory() + "bootstrapmate-dryrun-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return path
    }

    private func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Writes `contents` to a source file and returns a manifest item that
    /// downloads it (over file://) to `destination`.
    private func item(
        type: String,
        contents: String,
        in dir: String,
        destination: String,
        extra: String = ""
    ) throws -> (json: String, source: String) {
        let source = dir + "/source-" + UUID().uuidString
        let data = Data(contents.utf8)
        try data.write(to: URL(fileURLWithPath: source))
        let json = """
        {"file": "\(destination)", "hash": "\(sha256(data))", "url": "file://\(source)", "type": "\(type)", "name": "\((destination as NSString).lastPathComponent)"\(extra)}
        """
        return (json, source)
    }

    private func decode(_ json: String) throws -> ManifestItem {
        try JSONDecoder().decode(ManifestItem.self, from: Data(json.utf8))
    }

    @Test("A dry run still downloads each item and checks its hash")
    func downloadsAndVerifies() throws {
        let dir = try temporaryDir()
        defer { try? FileManager.default.removeItem(atPath: dir); DryRun.isEnabled = false }
        DryRun.isEnabled = true

        let destination = dir + "/payload.pkg"
        let good = try decode(item(type: "package", contents: "payload", in: dir, destination: destination).json)
        #expect(ManifestManager.shared.downloadIfNeeded(good))
        #expect(FileManager.default.fileExists(atPath: destination))

        // A wrong hash still fails, as it would in a real run.
        let source = dir + "/other"
        try Data("other".utf8).write(to: URL(fileURLWithPath: source))
        let bad = try decode("""
        {"file": "\(dir)/bad.pkg", "hash": "\(String(repeating: "0", count: 64))", "url": "file://\(source)", "type": "package", "retries": 1, "retrywait": 0}
        """)
        #expect(ManifestManager.shared.downloadIfNeeded(bad) == false)
    }

    @Test("A dry run never runs a root script; a real run does")
    func neverRunsScripts() throws {
        let dir = try temporaryDir()
        defer { try? FileManager.default.removeItem(atPath: dir); DryRun.isEnabled = false }
        let marker = dir + "/ran"
        let script = try decode(item(
            type: "rootscript",
            contents: "#!/bin/sh\ntouch '\(marker)'\nexit 0\n",
            in: dir,
            destination: dir + "/script.sh"
        ).json)

        DryRun.isEnabled = true
        #expect(ScriptManager.shared.runScriptWithExitCode(script) == 0)
        #expect(FileManager.default.fileExists(atPath: dir + "/script.sh"))
        #expect(FileManager.default.fileExists(atPath: marker) == false)

        DryRun.isEnabled = false
        #expect(ScriptManager.shared.runScriptWithExitCode(script) == 0)
        #expect(FileManager.default.fileExists(atPath: marker))
    }

    @Test("A dry run never hands a package to the installer")
    func neverInstalls() {
        defer { DryRun.isEnabled = false }
        let missing = NSTemporaryDirectory() + "bootstrapmate-missing-\(UUID().uuidString).pkg"

        // The installer fails on a missing package, so success proves it never ran.
        DryRun.isEnabled = true
        #expect(PackageManager.shared.installPackage(atPath: missing, verifySignature: false))

        DryRun.isEnabled = false
        #expect(PackageManager.shared.installPackage(atPath: missing, verifySignature: false) == false)
    }

    @Test("A dry run of a whole manifest installs nothing, runs nothing and leaves the ledger empty")
    func wholeRunChangesNothing() throws {
        let dir = try temporaryDir()
        let ledgerPath = dir + "/installed.json"
        let original = IAOrchestrator.shared.ledger
        let originalConfig = IAOrchestrator.shared.config
        defer {
            try? FileManager.default.removeItem(atPath: dir)
            DryRun.isEnabled = false
            IAOrchestrator.shared.ledger = original
            IAOrchestrator.shared.config = originalConfig
        }

        let preflightMarker = dir + "/preflight-ran"
        let scriptMarker = dir + "/script-ran"
        let preflight = try item(
            type: "rootscript",
            contents: "#!/bin/sh\ntouch '\(preflightMarker)'\nexit 0\n",
            in: dir,
            destination: dir + "/preflight.sh"
        )
        let package = try item(
            type: "package",
            contents: "not really a package",
            in: dir,
            destination: dir + "/tool.pkg",
            extra: #", "allowUnsigned": true"#
        )
        let script = try item(
            type: "rootscript",
            contents: "#!/bin/sh\ntouch '\(scriptMarker)'\nexit 0\n",
            in: dir,
            destination: dir + "/setup.sh"
        )
        let manifestPath = dir + "/manifest.json"
        try Data("""
        {"preflight": [\(preflight.json)], "setupassistant": [\(package.json), \(script.json)]}
        """.utf8).write(to: URL(fileURLWithPath: manifestPath))

        #expect(ManifestManager.shared.loadManifest(
            from: "file://\(manifestPath)",
            followRedirects: false,
            authHeader: nil,
            skipValidation: false
        ))

        ManifestManager.shared.setDryRun(true)
        var config = IAOrchestrator.OrchestratorConfig()
        config.enableDialog = false
        IAOrchestrator.shared.config = config
        IAOrchestrator.shared.ledger = InstallLedger(path: ledgerPath)

        #expect(IAOrchestrator.shared.runAllStages(reboot: true))

        // Everything was downloaded and verified...
        #expect(FileManager.default.fileExists(atPath: dir + "/preflight.sh"))
        #expect(FileManager.default.fileExists(atPath: dir + "/tool.pkg"))
        #expect(FileManager.default.fileExists(atPath: dir + "/setup.sh"))
        // ...and nothing ran or was recorded.
        #expect(FileManager.default.fileExists(atPath: preflightMarker) == false)
        #expect(FileManager.default.fileExists(atPath: scriptMarker) == false)
        #expect(FileManager.default.fileExists(atPath: ledgerPath) == false)
    }
}

// MARK: - Redirect Tests

/// A one-route-pair HTTP server on localhost: `/redirect` answers 302 to
/// `/target`, and `/target` answers 200 with a fixed body.
private final class RedirectServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "redirect-server")
    private(set) var port: UInt16 = 0

    init() throws {
        listener = try NWListener(using: .tcp, on: .any)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { state in
            if case .ready = state { ready.signal() }
        }
        listener.newConnectionHandler = { [queue] connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                let response: String
                if request.hasPrefix("GET /redirect") {
                    response = "HTTP/1.1 302 Found\r\nLocation: /target\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                } else {
                    response = "HTTP/1.1 200 OK\r\nContent-Length: 6\r\nConnection: close\r\n\r\ntarget"
                }
                connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
                    connection.cancel()
                })
            }
        }
        listener.start(queue: queue)
        _ = ready.wait(timeout: .now() + 5)
        port = listener.port?.rawValue ?? 0
    }

    func stop() { listener.cancel() }
}

private final class Box<T>: @unchecked Sendable { var value: T; init(_ v: T) { value = v } }

@Suite("Redirect Tests")
struct RedirectTests {

    private func fetch(_ url: URL, follow: Bool) -> (Data?, Error?) {
        let done = DispatchSemaphore(value: 0)
        let result = Box<(Data?, Error?)>((nil, nil))
        NetworkManager.shared.downloadData(from: url, followRedirects: follow, authHeader: nil) { data, error in
            result.value = (data, error)
            done.signal()
        }
        _ = done.wait(timeout: .now() + 10)
        return result.value
    }

    private func download(_ url: URL, to path: String, follow: Bool) -> Bool {
        let done = DispatchSemaphore(value: 0)
        let ok = Box(false)
        NetworkManager.shared.downloadFile(toPath: path, from: url.absoluteString, followRedirects: follow, authHeader: nil) { result in
            if case .success = result { ok.value = true }
            done.signal()
        }
        _ = done.wait(timeout: .now() + 10)
        return ok.value
    }

    @Test("A redirect is followed when followRedirects is on")
    func follows() throws {
        let server = try RedirectServer()
        defer { server.stop() }
        let url = URL(string: "http://127.0.0.1:\(server.port)/redirect")!

        let (data, error) = fetch(url, follow: true)
        #expect(error == nil)
        #expect(data.flatMap { String(data: $0, encoding: .utf8) } == "target")

        let path = NSTemporaryDirectory() + "redirect-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: path) }
        #expect(download(url, to: path, follow: true))
        #expect(FileManager.default.contents(atPath: path) == Data("target".utf8))
    }

    @Test("A redirect is refused, and the download fails, when followRedirects is off")
    func refuses() throws {
        let server = try RedirectServer()
        defer { server.stop() }
        let url = URL(string: "http://127.0.0.1:\(server.port)/redirect")!

        let (data, error) = fetch(url, follow: false)
        #expect(data == nil)
        #expect(error?.localizedDescription.contains("302") == true)

        let path = NSTemporaryDirectory() + "redirect-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: path) }
        #expect(download(url, to: path, follow: false) == false)
        #expect(FileManager.default.fileExists(atPath: path) == false)
    }

    @Test("Redirects are followed by default")
    func defaultIsOn() {
        #expect(BootstrapMateConfig().followRedirects == true)
    }
}

// MARK: - Managed preference Tests

@Suite("Managed preference Tests")
struct ManagedPreferenceTests {

    @Test("Defaults: the cache is kept and the network wait is 120 seconds")
    func defaults() {
        let config = BootstrapMateConfig()
        #expect(config.retainCache == true)
        #expect(config.networkTimeout == 120)
        #expect(config.enableDialog == true)
    }

    @Test("Dialog settings come from the preferences")
    func dialogFromPreferences() {
        var prefs = BootstrapMateConfig()
        prefs.enableDialog = false
        prefs.dialogTitle = "Title"
        prefs.dialogMessage = "Message"
        prefs.dialogIcon = "/tmp/icon.png"
        prefs.blurScreen = true

        let config = IAOrchestrator.OrchestratorConfig(preferences: prefs)
        #expect(config.enableDialog == false)
        #expect(config.dialogTitle == "Title")
        #expect(config.dialogMessage == "Message")
        #expect(config.dialogIcon == "/tmp/icon.png")
        #expect(config.blurScreen == true)
    }

    @Test("CLI title and message override the preferences; --no-dialog and --silent win over enableDialog")
    func cliOverrides() {
        let prefs = BootstrapMateConfig(enableDialog: true, dialogTitle: "Pref title", dialogMessage: "Pref message")

        let fromCLI = IAOrchestrator.OrchestratorConfig(preferences: prefs, title: "CLI title", message: "CLI message")
        #expect(fromCLI.enableDialog == true)
        #expect(fromCLI.dialogTitle == "CLI title")
        #expect(fromCLI.dialogMessage == "CLI message")

        #expect(IAOrchestrator.OrchestratorConfig(preferences: prefs, noDialog: true).enableDialog == false)
        #expect(IAOrchestrator.OrchestratorConfig(preferences: prefs, silent: true).enableDialog == false)
    }

    @Test("The keys that were never used are listed as unsupported")
    func unsupportedKeys() {
        for key in ["installPath", "iapath", "daemonIdentifier", "ldidentifier", "agentIdentifier", "laidentifier"] {
            #expect(ConfigManager.unsupportedKeys.contains(key))
        }
    }

    @Test("Cleaning the cache empties the directory and keeps it")
    func cleanCache() throws {
        let dir = NSTemporaryDirectory() + "bootstrapmate-cache-" + UUID().uuidString
        defer { try? FileManager.default.removeItem(atPath: dir) }
        try FileManager.default.createDirectory(atPath: dir + "/sub", withIntermediateDirectories: true)
        try Data("x".utf8).write(to: URL(fileURLWithPath: dir + "/a.pkg"))
        try Data("y".utf8).write(to: URL(fileURLWithPath: dir + "/sub/b.sh"))

        CleanupManager.shared.cleanCache(at: dir)

        #expect(FileManager.default.fileExists(atPath: dir))
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir).isEmpty)
    }
}

// MARK: - App rename upgrade Tests

/// Runs the real postinstall against a scratch root laid out like a Mac with
/// the pre-rename BootstrapMate.app installed, after the installer has laid
/// down the new payload. launchd is never touched under a test root.
@Suite("App rename upgrade Tests")
struct AppRenameUpgradeTests {

    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private let newApp = "/Applications/Utilities/Managed Bootstrap Install.app"
    private let oldApp = "/Applications/Utilities/BootstrapMate.app"

    private func write(_ text: String, to path: String, executable: Bool = false) throws {
        try FileManager.default.createDirectory(
            atPath: (path as NSString).deletingLastPathComponent,
            withIntermediateDirectories: true
        )
        try Data(text.utf8).write(to: URL(fileURLWithPath: path))
        if executable {
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        }
    }

    private func programArguments(_ plistPath: String) -> [String]? {
        guard let data = FileManager.default.contents(atPath: plistPath),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let args = plist["ProgramArguments"] as? [String] else { return nil }
        return args
    }

    @Test("The LaunchDaemon runs the CLI at the path the code expects")
    func daemonPathMatchesConstant() {
        let plist = repoRoot.appendingPathComponent("packaging/LaunchDaemons/com.github.bootstrapmate.plist").path
        #expect(programArguments(plist) == [BootstrapMateConstants.executablePath, "--cli"])
        #expect(BootstrapMateConstants.executablePath.hasPrefix(newApp + "/"))
    }

    @Test("An upgrade from BootstrapMate.app leaves one app, no links, a PATH entry and the state untouched")
    func upgradeOverOldLayout() throws {
        _ = try runUpgrade(runningPid: nil)
    }

    @Test("An upgrade leaves alone anything at the old paths that is not a link into the app")
    func upgradeLeavesUnrelatedFilesAlone() throws {
        let fm = FileManager.default
        let bin = "/usr/local/bin/managedbootstrapinstall"
        let dir = "/usr/local/bootstrapmate"
        _ = try runUpgrade(runningPid: nil, unrelated: { root in
            // A script someone else put at the PATH name, a link in the old
            // directory that points elsewhere, and a file of their own there.
            try fm.removeItem(atPath: root + bin)
            try self.write("#!/bin/sh\necho mine\n", to: root + bin, executable: true)
            try fm.removeItem(atPath: root + dir + "/managedbootstrapinstall")
            try fm.createSymbolicLink(atPath: root + dir + "/managedbootstrapinstall", withDestinationPath: "/usr/bin/true")
            try self.write("keep", to: root + dir + "/notes.txt")
        }, verify: { root in
            #expect(fm.contents(atPath: root + bin) == Data("#!/bin/sh\necho mine\n".utf8))
            let foreignLink = try fm.destinationOfSymbolicLink(atPath: root + dir + "/managedbootstrapinstall")
            #expect(foreignLink == "/usr/bin/true")
            #expect(fm.contents(atPath: root + dir + "/notes.txt") == Data("keep".utf8))
            // Ours still go: the old-name link and the placeholder.
            #expect((try? fm.destinationOfSymbolicLink(atPath: root + dir + "/installapplications")) == nil)
            #expect(fm.fileExists(atPath: root + dir + "/.placeholder") == false)
        })
    }

    @Test("An upgrade during a run never boots the running job out; an idle one is reloaded")
    func upgradeLeavesRunningJobAlone() throws {
        // The daemon's own bootout, not the helper's (.helper suffix).
        func bootsOutDaemon(_ log: String) -> Bool {
            log.split(separator: "\n").contains { $0.hasSuffix("skipped: launchctl bootout system/com.github.bootstrapmate") }
        }

        let busy = try runUpgrade(runningPid: "4242")
        #expect(busy.contains("run is in progress (pid 4242)"))
        #expect(!bootsOutDaemon(busy))
        #expect(!busy.split(separator: "\n").contains { $0.hasSuffix("/com.github.bootstrapmate.plist") && $0.contains("skipped: launchctl bootstrap") })

        let idle = try runUpgrade(runningPid: nil)
        #expect(bootsOutDaemon(idle))
        #expect(idle.split(separator: "\n").contains { $0.hasSuffix("/com.github.bootstrapmate.plist") && $0.contains("skipped: launchctl bootstrap") })
    }

    @Test("The postinstall writes no log file, so a link planted at the old log name is never written through")
    func plantedLogLinkIsNeverWritten() throws {
        let fm = FileManager.default
        let script = try String(contentsOf: repoRoot.appendingPathComponent("packaging/scripts/postinstall"), encoding: .utf8)
        #expect(!script.contains("/tmp"))
        #expect(!script.contains("tee "))
        let preinstall = try String(contentsOf: repoRoot.appendingPathComponent("packaging/scripts/preinstall"), encoding: .utf8)
        #expect(!preinstall.contains("/tmp"))

        let log = try runUpgrade(runningPid: nil, unrelated: { root in
            try self.write("untouched", to: root + "/victim")
            try fm.createDirectory(atPath: root + "/tmp", withIntermediateDirectories: true)
            try fm.createSymbolicLink(atPath: root + "/tmp/bootstrapmate-postinstall.log", withDestinationPath: root + "/victim")
        }, verify: { root in
            #expect(fm.contents(atPath: root + "/victim") == Data("untouched".utf8))
            let link = try fm.destinationOfSymbolicLink(atPath: root + "/tmp/bootstrapmate-postinstall.log")
            #expect(link == root + "/victim")
            let inTmp = try fm.contentsOfDirectory(atPath: root + "/tmp")
            #expect(inTmp == ["bootstrapmate-postinstall.log"])
        })
        // The record goes to standard output, which Installer keeps.
        #expect(log.contains("=== BootstrapMate postinstall completed ==="))
    }

    @Test("A link planted at the paths.d entry name is replaced, not written through")
    func plantedPathEntryLinkIsReplaced() throws {
        let fm = FileManager.default
        let entry = "/private/etc/paths.d/bootstrapmate"
        _ = try runUpgrade(runningPid: nil, unrelated: { root in
            try self.write("untouched", to: root + "/victim")
            try fm.createDirectory(atPath: root + "/private/etc/paths.d", withIntermediateDirectories: true)
            try fm.createSymbolicLink(atPath: root + entry, withDestinationPath: root + "/victim")
        }, verify: { root in
            #expect(fm.contents(atPath: root + "/victim") == Data("untouched".utf8))
            // The entry is now a file of its own; runUpgrade checked its line.
            #expect((try? fm.destinationOfSymbolicLink(atPath: root + entry)) == nil)
            let inPathsD = try fm.contentsOfDirectory(atPath: root + "/private/etc/paths.d")
            #expect(inPathsD == ["bootstrapmate"])
        })
    }

    @Test("A linked paths.d folder is not written into, and the install carries on")
    func linkedPathsFolderIsRefused() throws {
        let fm = FileManager.default
        let log = try runUpgrade(runningPid: nil, pathEntryExpected: false, unrelated: { root in
            try fm.createDirectory(atPath: root + "/elsewhere", withIntermediateDirectories: true)
            try fm.createDirectory(atPath: root + "/private/etc", withIntermediateDirectories: true)
            try fm.createSymbolicLink(atPath: root + "/private/etc/paths.d", withDestinationPath: root + "/elsewhere")
        }, verify: { root in
            let behindLink = try fm.contentsOfDirectory(atPath: root + "/elsewhere")
            #expect(behindLink == [])
        })
        #expect(log.contains("PATH entry not written"))
    }

    @Test("A linked Managed Bootstrap folder, or a linked logs or cache folder in it, fails the install")
    func linkedManagedFolderIsRefused() throws {
        let fm = FileManager.default
        for linked in ["", "/logs", "/cache"] {
            let root = NSTemporaryDirectory() + "bootstrapmate-linked-" + UUID().uuidString
            defer { try? fm.removeItem(atPath: root) }
            try stageNewPayload(root)
            try write("theirs", to: root + "/elsewhere/keep.txt")
            try fm.setAttributes([.posixPermissions: 0o666], ofItemAtPath: root + "/elsewhere/keep.txt")
            let managed = root + "/Library/Managed Bootstrap"
            if !linked.isEmpty { try fm.createDirectory(atPath: managed, withIntermediateDirectories: true) }
            try fm.createSymbolicLink(atPath: managed + linked, withDestinationPath: root + "/elsewhere")

            let result = try runPostinstall(root: root, runningPid: nil)
            #expect(result.status != 0, "installed over a linked \(linked.isEmpty ? "Managed Bootstrap" : linked) folder")
            #expect(result.output.contains("refusing to install over it"))
            // Nothing was created or changed behind the link, and no job was loaded.
            #expect(try fm.contentsOfDirectory(atPath: root + "/elsewhere") == ["keep.txt"])
            let mode = (try fm.attributesOfItem(atPath: root + "/elsewhere/keep.txt")[.posixPermissions] as? Int) ?? 0
            #expect(mode == 0o666)
            #expect(!result.output.contains("launchctl"))
            #expect(fm.fileExists(atPath: root + "/private/etc/paths.d/bootstrapmate") == false)
        }
    }

    /// The files the new package's payload puts on disk.
    private func stageNewPayload(_ root: String) throws {
        let fm = FileManager.default
        try write("#!/bin/sh\necho 2026.10.04.1228\n", to: root + newApp + "/Contents/MacOS/managedbootstrapinstall", executable: true)
        try fm.createDirectory(atPath: root + newApp + "/Contents/Library/LaunchDaemons", withIntermediateDirectories: true)
        try fm.copyItem(
            atPath: repoRoot.appendingPathComponent("packaging/LaunchDaemons/com.github.bootstrapmate.helper.plist").path,
            toPath: root + newApp + "/Contents/Library/LaunchDaemons/com.github.bootstrapmate.helper.plist"
        )
        try fm.createDirectory(atPath: root + "/Library/LaunchDaemons", withIntermediateDirectories: true)
        try fm.copyItem(
            atPath: repoRoot.appendingPathComponent("packaging/LaunchDaemons/com.github.bootstrapmate.plist").path,
            toPath: root + "/Library/LaunchDaemons/com.github.bootstrapmate.plist"
        )
    }

    /// Runs the postinstall against `root` and returns its exit status and
    /// what it printed, which is its only record.
    private func runPostinstall(root: String, runningPid: String?) throws -> (status: Int32, output: String) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/zsh")
        task.arguments = [repoRoot.appendingPathComponent("packaging/scripts/postinstall").path]
        var environment = ["BOOTSTRAPMATE_TEST_ROOT": root, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        if let runningPid { environment["BOOTSTRAPMATE_TEST_RUNNING_PID"] = runningPid }
        task.environment = environment
        let output = Pipe()
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        try task.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return (task.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    /// Runs the postinstall over the pre-rename layout and returns its log.
    /// `unrelated` puts something that is not ours in the root beforehand;
    /// `verify` inspects the root after the script has run.
    private func runUpgrade(
        runningPid: String?,
        pathEntryExpected: Bool = true,
        unrelated: ((String) throws -> Void)? = nil,
        verify: ((String) throws -> Void)? = nil
    ) throws -> String {
        let fm = FileManager.default
        let root = NSTemporaryDirectory() + "bootstrapmate-upgrade-" + UUID().uuidString
        defer { try? fm.removeItem(atPath: root) }
        let stub = "#!/bin/sh\necho 2026.10.04.1228\n"

        // The layout an install of the pre-rename build leaves behind.
        for binary in ["managedbootstrapinstall", "BootstrapMateGUI", "BootstrapMateHelper"] {
            try write(stub, to: root + oldApp + "/Contents/MacOS/" + binary, executable: true)
        }
        try fm.createDirectory(atPath: root + "/usr/local/bootstrapmate", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: root + "/usr/local/bin", withIntermediateDirectories: true)
        try fm.createSymbolicLink(
            atPath: root + "/usr/local/bootstrapmate/managedbootstrapinstall",
            withDestinationPath: root + oldApp + "/Contents/MacOS/managedbootstrapinstall"
        )
        try fm.createSymbolicLink(
            atPath: root + "/usr/local/bin/managedbootstrapinstall",
            withDestinationPath: root + oldApp + "/Contents/MacOS/managedbootstrapinstall"
        )
        // The first builds linked the command under its old name, and every
        // build until now shipped a placeholder to create the directory.
        try fm.createSymbolicLink(
            atPath: root + "/usr/local/bootstrapmate/installapplications",
            withDestinationPath: root + oldApp + "/Contents/MacOS/installapplications"
        )
        try write("", to: root + "/usr/local/bootstrapmate/.placeholder")
        if let unrelated { try unrelated(root) }
        try write("{}", to: root + "/Library/Managed Bootstrap/installed.json")
        try write("{\"status\":\"completed\"}", to: root + "/Library/Managed Bootstrap/last-run.json")
        // An earlier build, or anything else, left the tree writable by others.
        for path in ["/Library/Managed Bootstrap", "/Library/Managed Bootstrap/installed.json"] {
            try fm.setAttributes([.posixPermissions: 0o777], ofItemAtPath: root + path)
        }

        // The new payload puts all roles in the same executable.
        try stageNewPayload(root)

        let result = try runPostinstall(root: root, runningPid: runningPid)
        #expect(result.status == 0)

        // One app: the old bundle is gone, the new one is in place.
        #expect(fm.fileExists(atPath: root + oldApp) == false)
        #expect(fm.isExecutableFile(atPath: root + newApp + "/Contents/MacOS/managedbootstrapinstall"))

        // The command is on PATH through paths.d, as the boot volume path.
        if pathEntryExpected {
            let pathEntry = try String(contentsOfFile: root + "/private/etc/paths.d/bootstrapmate", encoding: .utf8)
            #expect(pathEntry == newApp + "/Contents/MacOS\n")
        }
        #expect(BootstrapMateConstants.executablePath == newApp + "/Contents/MacOS/managedbootstrapinstall")

        // Nothing links to the command, and the old links are gone.
        if let verify {
            try verify(root)
        } else {
            for link in ["/usr/local/bin/managedbootstrapinstall",
                         "/usr/local/bootstrapmate/managedbootstrapinstall",
                         "/usr/local/bootstrapmate/installapplications"] {
                #expect((try? fm.destinationOfSymbolicLink(atPath: root + link)) == nil, "\(link) is still a link")
                #expect(fm.fileExists(atPath: root + link) == false)
            }
            #expect(fm.fileExists(atPath: root + "/usr/local/bootstrapmate") == false)
            // The directory other tools share stays.
            #expect(fm.fileExists(atPath: root + "/usr/local/bin"))
        }

        // launchd runs both jobs from the new bundle on the boot volume.
        #expect(programArguments(root + "/Library/LaunchDaemons/com.github.bootstrapmate.plist") == [BootstrapMateConstants.executablePath, "--cli"])
        #expect(programArguments(root + "/Library/LaunchDaemons/com.github.bootstrapmate.helper.plist")
                == [BootstrapMateConstants.executablePath, "--helper"])

        // The managed tree is writable by its owner alone.
        for path in ["", "/logs", "/cache", "/installed.json", "/last-run.json"] {
            let mode = (try fm.attributesOfItem(atPath: root + "/Library/Managed Bootstrap" + path)[.posixPermissions] as? Int) ?? 0o777
            #expect(mode & 0o022 == 0, "\(path) is writable by group or others")
        }

        // State under /Library/Managed Bootstrap survives.
        #expect(fm.contents(atPath: root + "/Library/Managed Bootstrap/installed.json") == Data("{}".utf8))
        #expect(fm.fileExists(atPath: root + "/Library/Managed Bootstrap/last-run.json"))
        return result.output
    }
}

// MARK: - Baseline throttle Tests

@Suite("Baseline throttle Tests")
struct BaselineThrottleTests {

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func state(_ status: String, hoursAgo: Double, failures: Int = 0) -> BaselineState {
        BaselineState(endTime: now.addingTimeInterval(-hoursAgo * 3600), status: status, consecutiveFailures: failures)
    }

    private func skips(_ decision: BaselineThrottle.Decision) -> Bool {
        if case .skip = decision { return true }
        return false
    }

    @Test("A young completed baseline skips the run")
    func youngBaselineSkips() {
        #expect(skips(BaselineThrottle.decide(state: state("completed", hoursAgo: 24), now: now)))
        #expect(skips(BaselineThrottle.decide(state: state("completed", hoursAgo: 143.9), now: now)))
    }

    @Test("An old completed baseline runs, so a weekly schedule still runs")
    func oldBaselineRuns() {
        #expect(!skips(BaselineThrottle.decide(state: state("completed", hoursAgo: 144), now: now)))
        #expect(!skips(BaselineThrottle.decide(state: state("completed", hoursAgo: 168), now: now)))
    }

    @Test("A failed baseline retries once after 24 hours, never sooner")
    func failedRetriesAfterADay() {
        for status in ["failed", "partial_failure"] {
            #expect(skips(BaselineThrottle.decide(state: state(status, hoursAgo: 2, failures: 1), now: now)))
            #expect(skips(BaselineThrottle.decide(state: state(status, hoursAgo: 23.9, failures: 1), now: now)))
            #expect(!skips(BaselineThrottle.decide(state: state(status, hoursAgo: 24, failures: 1), now: now)))
        }
    }

    @Test("Once the retry has failed too, the full interval applies")
    func retryUsedWaitsFullInterval() {
        #expect(skips(BaselineThrottle.decide(state: state("partial_failure", hoursAgo: 30, failures: 2), now: now)))
        #expect(!skips(BaselineThrottle.decide(state: state("partial_failure", hoursAgo: 144, failures: 2), now: now)))
    }

    @Test("The force file always lets the run go ahead")
    func forceFileRuns() {
        #expect(!skips(BaselineThrottle.decide(state: state("completed", hoursAgo: 1), now: now, forceFilePresent: true)))
        #expect(!skips(BaselineThrottle.decide(state: state("failed", hoursAgo: 1, failures: 3), now: now, forceFilePresent: true)))
    }

    @Test("No recorded baseline runs, and an interval of 0 turns the throttle off")
    func noStateAndDisabled() {
        #expect(!skips(BaselineThrottle.decide(state: nil, now: now)))
        #expect(!skips(BaselineThrottle.decide(state: state("completed", hoursAgo: 1), now: now, minIntervalHours: 0)))
    }

    @Test("The interval follows the preference")
    func customInterval() {
        #expect(!skips(BaselineThrottle.decide(state: state("completed", hoursAgo: 25), now: now, minIntervalHours: 24)))
        #expect(skips(BaselineThrottle.decide(state: state("completed", hoursAgo: 25), now: now, minIntervalHours: 48)))
    }

    @Test("Consecutive failures count up and reset on a completed baseline")
    func nextState() {
        let first = BaselineThrottle.next(after: nil, status: "partial_failure", endTime: now)
        #expect(first.consecutiveFailures == 1)
        let second = BaselineThrottle.next(after: first, status: "partial_failure", endTime: now)
        #expect(second.consecutiveFailures == 2)
        let done = BaselineThrottle.next(after: second, status: "completed", endTime: now)
        #expect(done.consecutiveFailures == 0)
        #expect(BaselineThrottle.next(after: done, status: "failed", endTime: now).consecutiveFailures == 1)
    }

    @Test("The state survives a save and load, and clearing removes it")
    func persistence() throws {
        let path = NSTemporaryDirectory() + "baseline-\(UUID().uuidString)/baseline.json"
        defer { try? FileManager.default.removeItem(atPath: (path as NSString).deletingLastPathComponent) }
        let saved = state("completed", hoursAgo: 3)
        #expect(BaselineThrottle.save(saved, to: path))
        #expect(BaselineThrottle.load(from: path) == saved)
        BaselineThrottle.clear(at: path)
        #expect(BaselineThrottle.load(from: path) == nil)
    }

    private func versioned(_ status: String, hoursAgo: Double, failures: Int = 0, completed: String?) -> BaselineState {
        BaselineState(
            endTime: now.addingTimeInterval(-hoursAgo * 3600), status: status, consecutiveFailures: failures,
            toolVersion: completed, completedVersion: completed
        )
    }

    @Test("A new BootstrapMate version runs its baseline however recent the last one")
    func versionChangeRuns() {
        let young = versioned("completed", hoursAgo: 1, completed: "2026.10.01.1000")
        #expect(!skips(BaselineThrottle.decide(state: young, now: now, currentVersion: "2026.10.05.0926")))
        // A record from a build that kept no version counts as a different one.
        #expect(!skips(BaselineThrottle.decide(state: state("completed", hoursAgo: 1), now: now, currentVersion: "2026.10.05.0926")))
    }

    @Test("The same version with a young completed baseline still skips")
    func sameVersionYoungSkips() {
        let young = versioned("completed", hoursAgo: 1, completed: "2026.10.05.0926")
        #expect(skips(BaselineThrottle.decide(state: young, now: now, currentVersion: "2026.10.05.0926")))
        let old = versioned("completed", hoursAgo: 144, completed: "2026.10.05.0926")
        #expect(!skips(BaselineThrottle.decide(state: old, now: now, currentVersion: "2026.10.05.0926")))
    }

    @Test("An interrupted or still-running baseline is retried at once, however recent")
    func interruptedRunsImmediately() {
        for status in ["interrupted", "running"] {
            let s = versioned(status, hoursAgo: 0.1, failures: 3, completed: "2026.10.05.0926")
            #expect(!skips(BaselineThrottle.decide(state: s, now: now, currentVersion: "2026.10.05.0926")))
        }
    }

    @Test("A failed baseline waits 24 hours, even on a new version")
    func failedWaitsADayEvenOnNewVersion() {
        for status in ["failed", "partial_failure"] {
            let s = versioned(status, hoursAgo: 2, failures: 1, completed: "2026.10.01.1000")
            #expect(skips(BaselineThrottle.decide(state: s, now: now, currentVersion: "2026.10.05.0926")))
            let day = versioned(status, hoursAgo: 24, failures: 1, completed: "2026.10.01.1000")
            #expect(!skips(BaselineThrottle.decide(state: day, now: now, currentVersion: "2026.10.05.0926")))
        }
    }

    @Test("A new version lifts the full interval after repeated failures, but not the 24 hours")
    func versionLiftsIntervalAfterRetry() {
        let used = versioned("partial_failure", hoursAgo: 30, failures: 2, completed: "2026.10.01.1000")
        #expect(skips(BaselineThrottle.decide(state: used, now: now, currentVersion: "2026.10.01.1000")))
        #expect(!skips(BaselineThrottle.decide(state: used, now: now, currentVersion: "2026.10.05.0926")))
        let recent = versioned("partial_failure", hoursAgo: 10, failures: 2, completed: "2026.10.01.1000")
        #expect(skips(BaselineThrottle.decide(state: recent, now: now, currentVersion: "2026.10.05.0926")))
    }

    @Test("The state records the running version and the last completed one")
    func versionsRecorded() {
        let done = BaselineThrottle.next(after: nil, status: "completed", endTime: now, version: "A")
        #expect(done.completedVersion == "A" && done.toolVersion == "A")
        let running = BaselineThrottle.started(after: done, version: "B", startTime: now)
        #expect(running.status == "running" && running.toolVersion == "B" && running.completedVersion == "A")
        let failed = BaselineThrottle.next(after: running, status: "partial_failure", endTime: now, version: "B")
        #expect(failed.completedVersion == "A" && failed.consecutiveFailures == 1)
        let rerun = BaselineThrottle.started(after: failed, version: "B", startTime: now)
        #expect(rerun.consecutiveFailures == 1)
        let fixed = BaselineThrottle.next(after: rerun, status: "completed", endTime: now, version: "B")
        #expect(fixed.completedVersion == "B" && fixed.consecutiveFailures == 0)
    }

    @Test("A record left running is marked interrupted; a finished one is left alone")
    func markInterrupted() throws {
        let dir = NSTemporaryDirectory() + "baseline-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/baseline.json"
        BaselineThrottle.save(BaselineThrottle.started(after: nil, version: "A", startTime: now), to: path)
        BaselineThrottle.markInterrupted(at: path)
        #expect(BaselineThrottle.load(from: path)?.status == "interrupted")
        BaselineThrottle.save(BaselineThrottle.next(after: nil, status: "completed", endTime: now, version: "A"), to: path)
        BaselineThrottle.markInterrupted(at: path)
        #expect(BaselineThrottle.load(from: path)?.status == "completed")
    }

    @Test("A record from a build that kept no versions still loads")
    func legacyRecordLoads() throws {
        let dir = NSTemporaryDirectory() + "baseline-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: dir) }
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let path = dir + "/baseline.json"
        try Data(#"{"consecutive_failures":0,"end_time":"2026-10-04T20:00:00Z","status":"completed"}"#.utf8)
            .write(to: URL(fileURLWithPath: path))
        let loaded = try #require(BaselineThrottle.load(from: path))
        #expect(loaded.status == "completed" && loaded.completedVersion == nil)
    }

    @Test("A baseline record that another account could have written is ignored")
    func untrustedRecordIgnored() throws {
        let dir = NSTemporaryDirectory() + "baseline-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/baseline.json"
        BaselineThrottle.save(state("completed", hoursAgo: 1), to: path)
        #expect(BaselineThrottle.load(from: path) != nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o666], ofItemAtPath: path)
        #expect(BaselineThrottle.load(from: path) == nil)
    }

    @Test("The default interval is 144 hours")
    func defaults() {
        #expect(BootstrapMateConfig().baselineMinIntervalHours == 144)
    }
}

// MARK: - Run bounds Tests

@Suite("Run bounds Tests")
struct RunBoundsTests {

    @Test("Download attempts are kept within 1 and the maximum")
    func attemptsClamp() {
        #expect(BootstrapMateConstants.downloadAttempts(requested: nil) == 3)
        #expect(BootstrapMateConstants.downloadAttempts(requested: 0) == 1)
        #expect(BootstrapMateConstants.downloadAttempts(requested: 1000) == BootstrapMateConstants.maxDownloadAttempts)
        #expect(BootstrapMateConstants.retryDelay(requested: 100_000) == BootstrapMateConstants.maxRetryDelay)
        #expect(BootstrapMateConstants.retryDelay(requested: -5) == 0)
    }

    @Test("The LaunchDaemon starts once at load and never relaunches itself")
    func daemonNeverLoops() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("packaging/LaunchDaemons/com.github.bootstrapmate.plist"))
        let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(plist["RunAtLoad"] as? Bool == true)
        for key in ["KeepAlive", "StartInterval", "StartCalendarInterval", "WatchPaths", "QueueDirectories", "StartOnMount"] {
            #expect(plist[key] == nil, "\(key) would relaunch the daemon")
        }
    }
}

// MARK: - Throttle after preflight Tests

/// Runs the orchestrator for real (no dry run) with a preflight that picks the
/// mode, and a young completed baseline on record. launchd is never touched.
/// An extension of the dry-run suite so the two never run at once: both drive
/// the shared orchestrator and the dry-run switch.
extension DryRunTests {

    private func throttleItem(_ name: String, _ contents: String, dir: String) throws -> String {
        let source = dir + "/src-" + name
        let data = Data(contents.utf8)
        try data.write(to: URL(fileURLWithPath: source))
        return """
        {"file": "\(dir)/\(name)", "hash": "\(sha256(data))", "url": "file://\(source)", "type": "rootscript", "name": "\(name)"}
        """
    }

    /// Returns whether the setupassistant script ran and whether it was
    /// downloaded, and the baseline state the run left. The recorded baseline
    /// ended an hour ago with `status`, on `completedVersion`.
    private func runWithYoungBaseline(
        preflightExit: Int,
        status: String = "completed",
        completedVersion: String? = BootstrapMateConstants.version
    ) throws -> (ran: Bool, downloaded: Bool, state: BaselineState?) {
        let dir = NSTemporaryDirectory() + "bootstrapmate-throttle-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let orchestrator = IAOrchestrator.shared
        let saved = (orchestrator.config, orchestrator.ledger, orchestrator.baselineStatePath, orchestrator.finishRun)
        defer {
            try? FileManager.default.removeItem(atPath: dir)
            orchestrator.config = saved.0
            orchestrator.ledger = saved.1
            orchestrator.baselineStatePath = saved.2
            orchestrator.finishRun = saved.3
        }

        let statePath = dir + "/baseline.json"
        BaselineThrottle.save(
            BaselineState(
                endTime: Date().addingTimeInterval(-3600), status: status, consecutiveFailures: 0,
                toolVersion: completedVersion, completedVersion: completedVersion
            ),
            to: statePath
        )

        let marker = dir + "/setup-ran"
        let preflight = try throttleItem("preflight.sh", "#!/bin/sh\nexit \(preflightExit)\n", dir: dir)
        let setup = try throttleItem("setup.sh", "#!/bin/sh\ntouch '\(marker)'\nexit 0\n", dir: dir)
        let manifest = dir + "/manifest.json"
        try Data("""
        {"preflight": [\(preflight)], "setupassistant": [\(setup)]}
        """.utf8).write(to: URL(fileURLWithPath: manifest))
        #expect(ManifestManager.shared.loadManifest(from: "file://\(manifest)", followRedirects: false, authHeader: nil, skipValidation: false))

        ManifestManager.shared.setDryRun(false)
        var config = IAOrchestrator.OrchestratorConfig()
        config.enableDialog = false
        orchestrator.config = config
        orchestrator.ledger = InstallLedger(path: dir + "/installed.json")
        orchestrator.baselineStatePath = statePath
        orchestrator.finishRun = {}

        #expect(orchestrator.runAllStages(reboot: false))
        return (
            FileManager.default.fileExists(atPath: marker),
            FileManager.default.fileExists(atPath: dir + "/setup.sh"),
            BaselineThrottle.load(from: statePath)
        )
    }

    @Test("A young baseline does not hold back a run the preflight sends to provisioning")
    func provisionRunsDespiteYoungBaseline() throws {
        let result = try runWithYoungBaseline(preflightExit: 1)
        #expect(result.ran)
    }

    @Test("A baseline chosen by the preflight is throttled: nothing is downloaded or run")
    func baselineIsThrottled() throws {
        let result = try runWithYoungBaseline(preflightExit: Int(PreflightDecision.baselineExitCode))
        #expect(result.ran == false)
        #expect(result.downloaded == false)
    }

    @Test("A new BootstrapMate version runs its baseline and records itself as completed")
    func newVersionRunsBaseline() throws {
        let result = try runWithYoungBaseline(
            preflightExit: Int(PreflightDecision.baselineExitCode),
            completedVersion: "2000.01.01.0000"
        )
        #expect(result.ran)
        #expect(result.state?.status == "completed")
        #expect(result.state?.completedVersion == BootstrapMateConstants.version)
    }

    @Test("An interrupted baseline is retried on the next run, however recent")
    func interruptedBaselineRetries() throws {
        let result = try runWithYoungBaseline(
            preflightExit: Int(PreflightDecision.baselineExitCode),
            status: "interrupted"
        )
        #expect(result.ran)
        #expect(result.state?.status == "completed")
    }

    @Test("A cached file another account could have written is discarded and fetched again")
    func untrustedCacheRefetched() throws {
        let dir = NSTemporaryDirectory() + "bootstrapmate-cache-" + UUID().uuidString
        defer { try? FileManager.default.removeItem(atPath: dir) }
        try FileManager.default.createDirectory(atPath: dir + "/cache", withIntermediateDirectories: true)
        let good = Data("#!/bin/sh\nexit 0\n".utf8)
        try good.write(to: URL(fileURLWithPath: dir + "/source.sh"))
        let item = try JSONDecoder().decode(ManifestItem.self, from: Data("""
        {"file": "\(dir)/cache/item.sh", "hash": "\(sha256(good))", "url": "file://\(dir)/source.sh", "type": "rootscript"}
        """.utf8))

        // Right bytes, but writable by others: replaced with a fresh copy.
        try good.write(to: URL(fileURLWithPath: item.file))
        try FileManager.default.setAttributes([.posixPermissions: 0o666], ofItemAtPath: item.file)
        #expect(ManifestManager.shared.downloadIfNeeded(item))
        #expect(FileTrust.isTrustedFile(item.file))

        // A link at the path is replaced, and what it pointed at is untouched.
        let elsewhere = dir + "/elsewhere"
        try Data("keep".utf8).write(to: URL(fileURLWithPath: elsewhere))
        try FileManager.default.removeItem(atPath: item.file)
        try FileManager.default.createSymbolicLink(atPath: item.file, withDestinationPath: elsewhere)
        #expect(ManifestManager.shared.downloadIfNeeded(item))
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: item.file)) == nil)
        #expect(FileManager.default.contents(atPath: elsewhere) == Data("keep".utf8))

        // A cache directory others can write is refused outright.
        try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: dir + "/cache")
        #expect(ManifestManager.shared.downloadIfNeeded(item) == false)
    }
}

// MARK: - Build version Tests

@Suite("Build version Tests")
struct BuildVersionTests {

    private func makeApp(short: String, build: String) throws -> (root: String, cli: String, link: String) {
        let root = NSTemporaryDirectory() + "bootstrapmate-version-" + UUID().uuidString
        let macOS = root + "/Managed Bootstrap Install.app/Contents/MacOS"
        try FileManager.default.createDirectory(atPath: macOS, withIntermediateDirectories: true)
        let cli = macOS + "/managedbootstrapinstall"
        FileManager.default.createFile(atPath: cli, contents: Data("#!/bin/sh\n".utf8))
        let plist: [String: Any] = ["CFBundleShortVersionString": short, "CFBundleVersion": build]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: URL(fileURLWithPath: root + "/Managed Bootstrap Install.app/Contents/Info.plist"))
        try FileManager.default.createDirectory(atPath: root + "/bin", withIntermediateDirectories: true)
        let link = root + "/bin/managedbootstrapinstall"
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: cli)
        return (root, cli, link)
    }

    @Test("The version comes from the bundle's Info.plist, is stable across reads, and resolves the PATH link")
    func readsInfoPlist() async throws {
        let app = try makeApp(short: "2026.10.05", build: "0926")
        defer { try? FileManager.default.removeItem(atPath: app.root) }

        let first = BuildInfo.version(executablePath: app.cli)
        try await Task.sleep(for: .seconds(1.2))
        let second = BuildInfo.version(executablePath: app.cli)
        #expect(first == "2026.10.05.0926")
        #expect(first == second)
        #expect(BuildInfo.version(executablePath: app.link) == "2026.10.05.0926")
    }

    @Test("Outside an app bundle the build-time value is used, never the clock")
    func fallbackIsNotTheClock() async throws {
        let loose = NSTemporaryDirectory() + "loose-binary"
        let first = BuildInfo.version(executablePath: loose)
        try await Task.sleep(for: .seconds(1.2))
        #expect(first == BuildVersion.value)
        #expect(BuildInfo.version(executablePath: loose) == first)

        let a = BootstrapMateConstants.version
        try await Task.sleep(for: .seconds(1.2))
        #expect(BootstrapMateConstants.version == a)
        let clock = DateFormatter()
        clock.dateFormat = "yyyy.MM.dd.HHmm"
        #expect(a != clock.string(from: Date()) || a == BuildVersion.value)
    }

    @Test("A short version that already carries the build is not doubled")
    func noDoubleBuild() throws {
        let app = try makeApp(short: "2026.10.05.0926", build: "0926")
        defer { try? FileManager.default.removeItem(atPath: app.root) }
        #expect(BuildInfo.version(executablePath: app.cli) == "2026.10.05.0926")
    }
}

// MARK: - Interrupted run Tests

@Suite("Interrupted run Tests")
struct InterruptedRunTests {

    private func record(status: String, id: String = "2026-10-04-132100") -> LastRunRecord {
        LastRunRecord(
            sessionId: id, runType: "baseline", status: status, toolVersion: "2026.10.04.1228",
            startTime: "2026-10-04T20:21:00.000Z", endTime: nil, durationSeconds: nil,
            errors: 0, warnings: 0, items: []
        )
    }

    @Test("A run left as running is recorded as interrupted, in last-run.json and its session.json")
    func orphanBecomesInterrupted() throws {
        let root = NSTemporaryDirectory() + "bootstrapmate-orphan-" + UUID().uuidString
        defer { try? FileManager.default.removeItem(atPath: root) }
        let logs = root + "/logs"
        let lastRun = root + "/last-run.json"
        let sessionDir = logs + "/2026-10-04/132100"
        try FileManager.default.createDirectory(atPath: sessionDir, withIntermediateDirectories: true)
        try Data(#"{"session_id":"2026-10-04-132100","status":"running"}"#.utf8)
            .write(to: URL(fileURLWithPath: sessionDir + "/session.json"))
        LastRun.write(record(status: "running"), to: lastRun)

        let orphan = LastRun.recoverInterrupted(lastRunPath: lastRun, logsDirectory: logs)
        #expect(orphan?.sessionId == "2026-10-04-132100")
        #expect(LastRun.read(from: lastRun)?.status == "interrupted")
        let session = try JSONSerialization.jsonObject(
            with: Data(contentsOf: URL(fileURLWithPath: sessionDir + "/session.json"))
        ) as? [String: Any]
        #expect(session?["status"] as? String == "interrupted")
        #expect(LastRun.summaryLine(path: lastRun).contains("interrupted"))
    }

    @Test("A run that finished is left alone")
    func finishedRunUntouched() {
        let root = NSTemporaryDirectory() + "bootstrapmate-orphan-" + UUID().uuidString
        defer { try? FileManager.default.removeItem(atPath: root) }
        let lastRun = root + "/last-run.json"
        LastRun.write(record(status: "completed"), to: lastRun)
        #expect(LastRun.recoverInterrupted(lastRunPath: lastRun, logsDirectory: root + "/logs") == nil)
        #expect(LastRun.read(from: lastRun)?.status == "completed")
        #expect(LastRun.recoverInterrupted(lastRunPath: root + "/missing.json", logsDirectory: root) == nil)
    }

    @Test("Only one run holds the lock; it frees when released")
    func singleInstance() throws {
        let path = NSTemporaryDirectory() + "bootstrapmate-lock-\(UUID().uuidString)/.run.lock"
        defer { try? FileManager.default.removeItem(atPath: (path as NSString).deletingLastPathComponent) }
        var first = RunLock.acquire(at: path)
        #expect(first != nil)
        #expect(RunLock.acquire(at: path) == nil)
        first = nil
        #expect(RunLock.acquire(at: path) != nil)
    }

    @Test("A session closed as interrupted writes that status to last-run.json")
    func sigtermStatus() throws {
        let root = NSTemporaryDirectory() + "bootstrapmate-sigterm-" + UUID().uuidString
        defer { try? FileManager.default.removeItem(atPath: root) }
        let lastRun = root + "/last-run.json"
        let session = try #require(SessionLog(logsDirectory: root + "/logs", version: "test", runType: "baseline", lastRunPath: lastRun))
        #expect(LastRun.read(from: lastRun)?.status == "running")
        session.finish(status: LastRun.interruptedStatus)
        #expect(LastRun.read(from: lastRun)?.status == "interrupted")
        session.finish()
        #expect(LastRun.read(from: lastRun)?.status == "interrupted")
    }
}

// MARK: - File trust Tests

@Suite("File trust Tests")
struct FileTrustTests {

    private func scratch() throws -> String {
        let dir = NSTemporaryDirectory() + "bootstrapmate-trust-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
        return dir
    }

    @Test("Only an owned file, writable by no one else, in a directory the same, is trusted")
    func trustedFile() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let file = dir + "/state.json"
        try Data("{}".utf8).write(to: URL(fileURLWithPath: file))
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file)
        #expect(FileTrust.isTrustedFile(file))

        try FileManager.default.setAttributes([.posixPermissions: 0o664], ofItemAtPath: file)
        #expect(!FileTrust.isTrustedFile(file))
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file)

        let link = dir + "/link.json"
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: file)
        #expect(!FileTrust.isTrustedFile(link))

        try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: dir)
        #expect(!FileTrust.isTrustedFile(file))
        #expect(!FileTrust.isTrustedDirectory(dir))
    }

    @Test("A force file counts only in a directory no other account can write")
    func forceMarker() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let marker = dir + "/.force"
        FileManager.default.createFile(atPath: marker, contents: nil)
        #expect(FileTrust.isTrustedMarker(marker))
        try FileManager.default.setAttributes([.posixPermissions: 0o1777], ofItemAtPath: dir)
        #expect(!FileTrust.isTrustedMarker(marker))
        #expect(!FileTrust.isTrustedMarker(dir + "/missing"))
    }

    @Test("Securing a directory removes write access for everyone but the owner")
    func secureDirectory() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let sub = dir + "/cache"
        #expect(FileTrust.secureDirectory(sub))
        try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: sub)
        // Only root can repair; any other account just reports it.
        #expect(FileTrust.secureDirectory(sub) == (geteuid() == 0))
        let link = dir + "/link"
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: sub)
        #expect(!FileTrust.secureDirectory(link))
    }

    @Test("A ledger another account could have written is ignored")
    func untrustedLedger() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let ledger = InstallLedger(path: dir + "/installed.json")
        ledger.record(hash: "abc", name: "item")
        #expect(ledger.contains(hash: "abc"))
        try FileManager.default.setAttributes([.posixPermissions: 0o666], ofItemAtPath: ledger.path)
        #expect(!ledger.contains(hash: "abc"))
    }

    @Test("The run lock never follows a link")
    func lockRefusesLink() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let target = dir + "/target"
        try FileManager.default.createSymbolicLink(atPath: dir + "/.run.lock", withDestinationPath: target)
        #expect(RunLock.acquire(at: dir + "/.run.lock") == nil)
        #expect(!FileManager.default.fileExists(atPath: target))
    }

    @Test("A last-run record whose session id is not a session id never names a path")
    func lastRunSessionIdChecked() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let outside = dir + "/session.json"
        try Data(#"{"status":"running"}"#.utf8).write(to: URL(fileURLWithPath: outside))
        let record = LastRunRecord(
            sessionId: "2026-10-04-../..", runType: "baseline", status: "running", toolVersion: "t",
            startTime: "2026-10-04T20:21:00.000Z", endTime: nil, durationSeconds: nil, errors: 0, warnings: 0, items: []
        )
        LastRun.write(record, to: dir + "/last-run.json")
        #expect(LastRun.recoverInterrupted(lastRunPath: dir + "/last-run.json", logsDirectory: dir + "/logs/a/b") != nil)
        #expect(FileManager.default.contents(atPath: outside) == Data(#"{"status":"running"}"#.utf8))
    }
}

// MARK: - ManagementDetector Tests

@Suite("ManagementDetector Tests")
struct ManagementDetectorTests {

    private func detector(forced: Set<String>, values: [String: String] = [:]) -> ManagementDetector {
        ManagementDetector(
            isForced: { key, _ in forced.contains(key) },
            readValue: { key, _ in values[key] }
        )
    }

    @Test("A key is managed only when a profile forces it")
    func forcedOnly() {
        let d = detector(forced: [])
        #expect(!d.isManaged(key: "jsonUrl"))
        #expect(d.allManagedKeys().isEmpty)
    }

    @Test("A forced alias locks its canonical key")
    func aliasLocksCanonical() {
        let d = detector(forced: ["ManifestURL"], values: ["ManifestURL": "https://example.com/m.json"])
        #expect(d.isManaged(key: "jsonUrl"))
        #expect(d.isManaged(key: "url"))
        #expect(d.managedValue(forKey: "jsonUrl") as? String == "https://example.com/m.json")
        #expect(d.allManagedKeys() == ["jsonUrl"])
    }

    @Test("Every GUI field can be locked by a profile")
    func everyFieldLockable() {
        let all = Set(ManagementDetector.keyAliases.values.flatMap { $0 })
        let d = detector(forced: all)
        for key in ["jsonUrl", "authorizationHeader", "followRedirects", "reboot", "silentMode",
                    "verboseMode", "dryRun", "userscriptOnly", "enableDialog", "dialogTitle",
                    "dialogMessage", "dialogIcon", "blurScreen", "retainCache", "networkTimeout"] {
            #expect(d.isManaged(key: key), "\(key) should be lockable")
        }
    }

    @Test("Save keys map to the canonical key")
    func canonicalMapping() {
        #expect(ManagementDetector.canonicalKey(for: "url") == "jsonUrl")
        #expect(ManagementDetector.canonicalKey(for: "headers") == "authorizationHeader")
        #expect(ManagementDetector.canonicalKey(for: "networkTimeout") == "networkTimeout")
    }
}

// MARK: - HelperPreferencePolicy Tests

@Suite("HelperPreferencePolicy Tests")
struct HelperPreferencePolicyTests {
    let notForced: (String) -> Bool = { _ in false }

    @Test("Accepts a known key of the right type in BootstrapMate's domain")
    func allowsKnownKey() {
        #expect(HelperPreferencePolicy.evaluate(domain: "com.github.bootstrapmate", key: "networkTimeout", kind: .int, isForced: notForced) == .allow)
        #expect(HelperPreferencePolicy.evaluate(domain: "com.github.bootstrapmate", key: "url", kind: .string, isForced: notForced) == .allow)
    }

    @Test("Refuses any other preference domain")
    func refusesOtherDomain() {
        #expect(HelperPreferencePolicy.evaluate(domain: "com.apple.loginwindow", key: "url", kind: .string, isForced: notForced) == .wrongDomain)
    }

    @Test("Refuses keys the Prefs window does not edit")
    func refusesUnknownKey() {
        #expect(HelperPreferencePolicy.evaluate(domain: "com.github.bootstrapmate", key: "Evil", kind: .string, isForced: notForced) == .unknownKey)
    }

    @Test("Refuses a value of the wrong type")
    func refusesWrongType() {
        #expect(HelperPreferencePolicy.evaluate(domain: "com.github.bootstrapmate", key: "reboot", kind: .string, isForced: notForced) == .wrongType)
    }

    @Test("Refuses a key a profile forces, including removal")
    func refusesManagedKey() {
        let forced: (String) -> Bool = { $0 == "url" }
        #expect(HelperPreferencePolicy.evaluate(domain: "com.github.bootstrapmate", key: "url", kind: .string, isForced: forced) == .managed)
        #expect(HelperPreferencePolicy.evaluate(domain: "com.github.bootstrapmate", key: "url", kind: nil, isForced: forced) == .managed)
    }

    @Test("Allows removing an allowed key")
    func allowsRemoval() {
        #expect(HelperPreferencePolicy.evaluate(domain: "com.github.bootstrapmate", key: "dialogIcon", kind: nil, isForced: notForced) == .allow)
    }
}

@Suite("Managed preferences file check")
struct ManagedPreferencesFileTests {
    @Test("Finds a key set in a managed preferences plist, and only that key")
    func readsManagedFile() throws {
        let path = NSTemporaryDirectory() + "managed-\(UUID().uuidString).plist"
        defer { try? FileManager.default.removeItem(atPath: path) }
        try (["url": "https://example.invalid/m.json"] as NSDictionary).write(to: URL(fileURLWithPath: path))
        #expect(HelperPreferencePolicy.managedFileSetsKey("url", path: path))
        #expect(!HelperPreferencePolicy.managedFileSetsKey("networkTimeout", path: path))
        #expect(!HelperPreferencePolicy.managedFileSetsKey("url", path: path + ".missing"))
    }
}

@Suite("Dialog authorisation key and empty settings")
struct DialogAuthorisationKeyTests {
    @Test("Reads a trusted key file, trimming the trailing newline")
    func readsTrustedKey() throws {
        let dir = NSTemporaryDirectory() + "authkey-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755])
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/.authkey"
        FileManager.default.createFile(atPath: path, contents: Data("secret-key\n".utf8), attributes: [.posixPermissions: 0o600])
        #expect(DialogManager.authorisationKey(at: path) == "secret-key")
    }

    @Test("Ignores a missing, empty or world-writable key file")
    func ignoresUntrustedKey() throws {
        let dir = NSTemporaryDirectory() + "authkey-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755])
        defer { try? FileManager.default.removeItem(atPath: dir) }
        #expect(DialogManager.authorisationKey(at: dir + "/missing") == nil)
        let empty = dir + "/empty"
        FileManager.default.createFile(atPath: empty, contents: Data("\n".utf8), attributes: [.posixPermissions: 0o600])
        #expect(DialogManager.authorisationKey(at: empty) == nil)
        let open = dir + "/open"
        FileManager.default.createFile(atPath: open, contents: Data("key".utf8), attributes: nil)
        chmod(open, 0o666)
        #expect(DialogManager.authorisationKey(at: open) == nil)
    }

    @Test("Puts the key in DIALOG_AUTH_KEY and drops an inherited one when there is none")
    func environment() {
        let base = ["PATH": "/usr/bin", "DIALOG_AUTH_KEY": "inherited"]
        #expect(DialogManager.dialogEnvironment(base: base, key: "k")["DIALOG_AUTH_KEY"] == "k")
        #expect(DialogManager.dialogEnvironment(base: base, key: nil)["DIALOG_AUTH_KEY"] == nil)
        #expect(DialogManager.dialogEnvironment(base: base, key: nil)["PATH"] == "/usr/bin")
    }

    @Test("Runs the dialog command inside its app, and the old link only when the app is not there")
    func dialogPathPrefersTheApp() {
        let inApp = "/Applications/Utilities/Managed Notifications Dialog.app/Contents/MacOS/managednotificationsdialog"
        let link = "/usr/local/bin/dialog"
        #expect(DialogManager.dialogPathCandidates == [inApp, link])
        #expect(DialogManager.resolveDialogPath(isExecutable: { _ in true }) == inApp)
        #expect(DialogManager.resolveDialogPath(isExecutable: { $0 == link }) == link)
        #expect(DialogManager.resolveDialogPath(isExecutable: { _ in false }) == nil)
    }

    @Test("Treats an empty Authorization header as none")
    func emptyHeader() {
        #expect(NetworkManager.usableHeader(nil) == nil)
        #expect(NetworkManager.usableHeader("") == nil)
        #expect(NetworkManager.usableHeader("  ") == nil)
        #expect(NetworkManager.usableHeader("Basic abc") == "Basic abc")
    }
}

// MARK: - Command-line redaction

@Suite("Command-line redaction")
struct CommandLineRedactionTests {

    @Test("Hides the value after --headers and --reporting-header")
    func separateValue() {
        let args = ["managedbootstrapinstall", "--jsonurl", "https://example.com/m.json", "--headers", "Bearer abc", "--verbose"]
        #expect(CommandLineRedaction.redact(args) == ["managedbootstrapinstall", "--jsonurl", "https://example.com/m.json", "--headers", "<redacted>", "--verbose"])
        #expect(CommandLineRedaction.redact(["--reporting-header", "s3cret"]) == ["--reporting-header", "<redacted>"])
    }

    @Test("Hides the value in the --headers=value form, whatever the case")
    func equalsForm() {
        #expect(CommandLineRedaction.redact(["--headers=Basic dXNlcjpwYXNz"]) == ["--headers=<redacted>"])
        #expect(CommandLineRedaction.redact(["--HEADERS=x"]) == ["--HEADERS=<redacted>"])
    }

    @Test("Hides any argument that is an Authorization value")
    func authorizationValues() {
        #expect(CommandLineRedaction.redact(["Bearer abc"]) == ["<redacted>"])
        #expect(CommandLineRedaction.redact(["basic dXNlcjpwYXNz"]) == ["<redacted>"])
        #expect(CommandLineRedaction.redact(["Authorization: Bearer abc"]) == ["<redacted>"])
    }

    @Test("Leaves a command line with no credential exactly as it was")
    func noCredential() {
        let args = ["managedbootstrapinstall", "--jsonurl", "https://example.com/m.json", "--verbose", "--dry-run", "--dialog-title", "Basics"]
        #expect(CommandLineRedaction.redact(args) == args)
        #expect(CommandLineRedaction.redactedCommandLine(args) == args.joined(separator: " "))
    }

    @Test("A trailing --headers with no value is kept")
    func trailingOption() {
        #expect(CommandLineRedaction.redact(["--headers"]) == ["--headers"])
    }
}

// MARK: - Authorization header scope

/// An HTTP server on localhost that answers `/echo` with the Authorization
/// header it received (or `none`), and `/away` with a 302 to `/echo` on
/// `redirectHost`, the same server under another name.
private final class HeaderEchoServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "header-echo-server")
    private(set) var port: UInt16 = 0

    init(redirectHost: String) throws {
        listener = try NWListener(using: .tcp, on: .any)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { state in
            if case .ready = state { ready.signal() }
        }
        listener.newConnectionHandler = { [queue, weak self] connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                let response: String
                if request.hasPrefix("GET /away") {
                    let port = self?.port ?? 0
                    response = "HTTP/1.1 302 Found\r\nLocation: http://\(redirectHost):\(port)/echo\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                } else {
                    let auth = request.components(separatedBy: "\r\n")
                        .first { $0.lowercased().hasPrefix("authorization:") }
                        .map { String($0.dropFirst("authorization:".count)).trimmingCharacters(in: .whitespaces) }
                        ?? "none"
                    response = "HTTP/1.1 200 OK\r\nContent-Length: \(auth.utf8.count)\r\nConnection: close\r\n\r\n\(auth)"
                }
                connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
                    connection.cancel()
                })
            }
        }
        listener.start(queue: queue)
        _ = ready.wait(timeout: .now() + 5)
        port = listener.port?.rawValue ?? 0
    }

    func stop() { listener.cancel() }
}

@Suite("Authorization header scope")
struct AuthorizationHeaderScopeTests {

    private let manifest = URL(string: "https://manifests.example.com/bootstrap/management.json")!

    @Test("Sends the header to the manifest's host")
    func sameHost() {
        let pkg = URL(string: "https://manifests.example.com/pkgs/tool.pkg")!
        #expect(NetworkManager.header("Bearer abc", for: pkg, scope: manifest) == "Bearer abc")
    }

    @Test("Withholds the header from any other host")
    func otherHost() {
        let blob = URL(string: "https://account.blob.core.windows.net/pkgs/tool.pkg")!
        #expect(NetworkManager.header("Bearer abc", for: blob, scope: manifest) == nil)
        let sibling = URL(string: "https://cdn.manifests.example.com/tool.pkg")!
        #expect(NetworkManager.header("Bearer abc", for: sibling, scope: manifest) == nil)
    }

    @Test("Compares hosts without regard to case")
    func caseInsensitive() {
        let pkg = URL(string: "HTTPS://Manifests.EXAMPLE.com/pkgs/tool.pkg")!
        #expect(NetworkManager.header("Bearer abc", for: pkg, scope: manifest) == "Bearer abc")
    }

    @Test("Never sends the header over plain http, even to the manifest's host")
    func plainHTTP() {
        let plainManifest = URL(string: "http://manifests.example.com/bootstrap/management.json")!
        #expect(NetworkManager.header("Bearer abc", for: plainManifest, scope: plainManifest) == nil)
        let plainPkg = URL(string: "http://manifests.example.com/pkgs/tool.pkg")!
        #expect(NetworkManager.header("Bearer abc", for: plainPkg, scope: plainManifest) == nil)

        var redirect = URLRequest(url: URL(string: "http://manifests.example.com/other.json")!)
        redirect.setValue("Bearer abc", forHTTPHeaderField: "Authorization")
        #expect(RedirectPolicy.scopedRedirect(redirect, authScope: manifest).value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test("Withholds the header over a different scheme, or with no manifest")
    func schemeAndNoScope() {
        let plain = URL(string: "http://manifests.example.com/pkgs/tool.pkg")!
        #expect(NetworkManager.header("Bearer abc", for: plain, scope: manifest) == nil)
        let pkg = URL(string: "https://manifests.example.com/pkgs/tool.pkg")!
        #expect(NetworkManager.header("Bearer abc", for: pkg, scope: nil) == nil)
    }

    @Test("A redirect to another host drops the header; one on the same host keeps it")
    func redirectScope() {
        var away = URLRequest(url: URL(string: "https://account.blob.core.windows.net/pkgs/tool.pkg")!)
        away.setValue("Bearer abc", forHTTPHeaderField: "Authorization")
        away.setValue("kept", forHTTPHeaderField: "X-Other")
        let stripped = RedirectPolicy.scopedRedirect(away, authScope: manifest)
        #expect(stripped.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(stripped.value(forHTTPHeaderField: "X-Other") == "kept")

        var home = URLRequest(url: URL(string: "https://MANIFESTS.example.com/other.json")!)
        home.setValue("Bearer abc", forHTTPHeaderField: "Authorization")
        #expect(RedirectPolicy.scopedRedirect(home, authScope: manifest) == home)

        let bare = URLRequest(url: URL(string: "https://elsewhere.example.net/x")!)
        #expect(RedirectPolicy.scopedRedirect(bare, authScope: manifest) == bare)
    }

    private func fetch(_ url: URL, header: String?) -> String? {
        let done = DispatchSemaphore(value: 0)
        let body = Box<String?>(nil)
        NetworkManager.shared.downloadData(from: url, followRedirects: true, authHeader: header) { data, _ in
            body.value = data.flatMap { String(data: $0, encoding: .utf8) }
            done.signal()
        }
        _ = done.wait(timeout: .now() + 10)
        return body.value
    }

    @Test("Over the wire: a plain http manifest, and a redirect from it, get no header")
    func overTheWire() throws {
        let server = try HeaderEchoServer(redirectHost: "localhost")
        defer { server.stop() }
        let base = "http://127.0.0.1:\(server.port)"
        #expect(fetch(URL(string: "\(base)/echo")!, header: "Bearer abc") == "none")
        #expect(fetch(URL(string: "\(base)/away")!, header: "Bearer abc") == "none")
    }

    @Test("With no header anywhere, nothing is sent")
    func noHeaderAnywhere() throws {
        let resolved = ConfigManager.resolveAuthorizationHeader(
            commandLine: nil, preferences: "", file: { nil },
            manifestURL: manifest.absoluteString, preferencesURL: manifest.absoluteString, managedURL: nil)
        #expect(resolved.header == nil)
        #expect(resolved.source == .none)
        #expect(NetworkManager.header(resolved.header, for: manifest, scope: manifest) == nil)

        let server = try HeaderEchoServer(redirectHost: "127.0.0.1")
        defer { server.stop() }
        let echo = URL(string: "http://127.0.0.1:\(server.port)/echo")!
        #expect(fetch(echo, header: nil) == "none")

        let path = NSTemporaryDirectory() + "noauth-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let done = DispatchSemaphore(value: 0)
        NetworkManager.shared.downloadFile(toPath: path, from: echo.absoluteString, followRedirects: true, authHeader: nil) { _ in
            done.signal()
        }
        _ = done.wait(timeout: .now() + 10)
        #expect(FileManager.default.contents(atPath: path) == Data("none".utf8))
    }
}

@Suite("Authorization header file")
struct AuthorizationHeaderFileTests {

    /// A secrets directory and header file with the given modes.
    private func makeFile(_ contents: String, dirMode: mode_t = 0o700, fileMode: mode_t = 0o600) throws -> (dir: String, path: String) {
        let dir = NSTemporaryDirectory() + "secrets-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: false)
        let path = dir + "/AuthorizationHeader"
        FileManager.default.createFile(atPath: path, contents: Data(contents.utf8))
        chmod(path, fileMode)
        chmod(dir, dirMode)
        return (dir, path)
    }

    private func remove(_ dir: String) {
        chmod(dir, 0o700)
        try? FileManager.default.removeItem(atPath: dir)
    }

    @Test("Reads a 0600 file in a 0700 directory, trimmed")
    func readsSecureFile() throws {
        let (dir, path) = try makeFile("  Basic dXNlcjpwYXNz\n")
        defer { remove(dir) }
        #expect(AuthorizationHeaderFile.read(at: path) == "Basic dXNlcjpwYXNz")
    }

    @Test("Ignores a file group or world can read or write")
    func ignoresOpenFile() throws {
        for mode: mode_t in [0o644, 0o640, 0o604, 0o620, 0o602] {
            let (dir, path) = try makeFile("Bearer abc", fileMode: mode)
            defer { remove(dir) }
            #expect(AuthorizationHeaderFile.read(at: path) == nil)
        }
    }

    @Test("Ignores a file whose directory others can enter or write")
    func ignoresOpenDirectory() throws {
        for mode: mode_t in [0o755, 0o750, 0o711, 0o777] {
            let (dir, path) = try makeFile("Bearer abc", dirMode: mode)
            defer { remove(dir) }
            #expect(AuthorizationHeaderFile.read(at: path) == nil)
        }
    }

    @Test("Ignores a link, an empty file and a missing one")
    func ignoresLinkEmptyMissing() throws {
        let (dir, path) = try makeFile("Bearer abc")
        defer { remove(dir) }
        let link = dir + "/Link"
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: path)
        #expect(AuthorizationHeaderFile.read(at: link) == nil)
        #expect(AuthorizationHeaderFile.read(at: dir + "/Missing") == nil)

        let (emptyDir, empty) = try makeFile(" \n")
        defer { remove(emptyDir) }
        #expect(AuthorizationHeaderFile.read(at: empty) == nil)
    }

    private static let managed = "https://manifests.example.com/bootstrap/management.json"

    private func resolve(
        commandLine: String? = nil,
        preferences: String? = nil,
        file: @escaping () -> String? = { nil },
        manifestURL: String? = managed,
        preferencesURL: String? = managed,
        managedURL: String? = managed
    ) -> (header: String?, source: AuthorizationHeaderSource) {
        ConfigManager.resolveAuthorizationHeader(
            commandLine: commandLine, preferences: preferences, file: file,
            manifestURL: manifestURL, preferencesURL: preferencesURL, managedURL: managedURL)
    }

    @Test("Precedence: command line, then preferences, then the file")
    func precedence() {
        let fileRead = Box(false)
        let file: () -> String? = { fileRead.value = true; return "Bearer file" }

        let cli = resolve(commandLine: "Bearer cli", preferences: "Bearer prefs", file: file)
        #expect(cli.header == "Bearer cli")
        #expect(cli.source == .commandLine)

        let prefs = resolve(preferences: "Bearer prefs", file: file)
        #expect(prefs.header == "Bearer prefs")
        #expect(prefs.source == .preferences)
        #expect(fileRead.value == false)

        let fromFile = resolve(preferences: "  ", file: file)
        #expect(fromFile.header == "Bearer file")
        #expect(fromFile.source == .secretsFile)
        #expect(fileRead.value == true)
    }

    @Test("A command-line manifest URL on a foreign host does not get the file's header")
    func fileHeaderForeignCommandLineURL() {
        let resolved = resolve(file: { "Bearer file" }, manifestURL: "https://attacker.example.net/x.json")
        #expect(resolved.header == nil)
        #expect(resolved.source == .none)
    }

    @Test("A command-line manifest URL on the managed host gets the file's header")
    func fileHeaderManagedHostCommandLineURL() {
        let resolved = resolve(file: { "Bearer file" }, manifestURL: "https://MANIFESTS.example.com/other/management.json")
        #expect(resolved.header == "Bearer file")
        #expect(resolved.source == .secretsFile)
    }

    @Test("The file's header needs a profile-managed manifest URL; a writable preference URL is not enough")
    func fileHeaderNeedsManagedURL() {
        let resolved = resolve(file: { "Bearer file" }, managedURL: nil)
        #expect(resolved.header == nil)
    }

    @Test("A command-line manifest URL on a foreign host does not inherit the preference header")
    func preferenceHeaderForeignCommandLineURL() {
        let unmanaged = resolve(preferences: "Bearer prefs", manifestURL: "https://attacker.example.net/x.json", managedURL: nil)
        #expect(unmanaged.header == nil)
        let managed = resolve(preferences: "Bearer prefs", manifestURL: "https://attacker.example.net/x.json")
        #expect(managed.header == nil)
        let sameHost = resolve(preferences: "Bearer prefs", manifestURL: "https://manifests.example.com/b.json", managedURL: nil)
        #expect(sameHost.header == "Bearer prefs")
    }

    @Test("A preference URL the user rewrote does not carry a profile-managed header off the managed host")
    func preferenceURLRewrittenUnderProfile() {
        let rewritten = "https://attacker.example.net/x.json"
        let resolved = resolve(preferences: "Bearer prefs", manifestURL: rewritten, preferencesURL: rewritten)
        #expect(resolved.header == nil)
    }

    @Test("A plain http manifest gets no configured header, and a refused header does not fall through to the file")
    func plainHTTPAndNoFallthrough() {
        let plain = "http://manifests.example.com/bootstrap/management.json"
        #expect(resolve(file: { "Bearer file" }, manifestURL: plain).header == nil)
        let fileRead = Box(false)
        let refused = resolve(preferences: "Bearer prefs", file: { fileRead.value = true; return "Bearer file" },
                              manifestURL: "https://attacker.example.net/x.json")
        #expect(refused.header == nil)
        #expect(fileRead.value == false)
    }

    @Test("The default location is the root-only secrets directory")
    func defaultPath() {
        #expect(AuthorizationHeaderFile.defaultPath == "/Library/Managed Bootstrap/Secrets/AuthorizationHeader")
    }
}

// MARK: - Prefs edits and explicit Save

@Suite("Prefs edits")
struct BootstrapPreferenceEditsTests {
    let notManaged: (String) -> Bool = { _ in false }

    @Test("No edits means nothing to save")
    func unchangedHasNoWrites() {
        let saved = BootstrapPreferenceSnapshot()
        #expect(BootstrapPreferenceEdits.writes(from: saved, to: saved, isManaged: notManaged).isEmpty)
    }

    @Test("Only changed keys are written, and an emptied string is removed")
    func changedKeysOnly() {
        let saved = BootstrapPreferenceSnapshot()
        var edited = saved
        edited.reboot = true
        edited.networkTimeout = 300
        edited.dialogTitle = ""
        let writes = BootstrapPreferenceEdits.writes(from: saved, to: edited, isManaged: notManaged)
        #expect(writes == [.bool("reboot", true), .remove("dialogTitle"), .int("networkTimeout", 300)])
    }

    @Test("A key a profile manages is never written")
    func skipsManagedKeys() {
        let saved = BootstrapPreferenceSnapshot()
        var edited = saved
        edited.url = "https://example.invalid/m.json"
        edited.reboot = true
        let managed: (String) -> Bool = { ["url"].contains($0) }
        #expect(BootstrapPreferenceEdits.writes(from: saved, to: edited, isManaged: managed) == [.bool("reboot", true)])
    }

    @Test("The helper refuses to write the authorization header")
    func helperRefusesHeader() {
        let notForced: (String) -> Bool = { _ in false }
        #expect(HelperPreferencePolicy.evaluate(domain: "com.github.bootstrapmate", key: "headers", kind: .string, isForced: notForced) == .unknownKey)
        #expect(HelperPreferencePolicy.evaluate(domain: "com.github.bootstrapmate", key: "headers", kind: nil, isForced: notForced) == .unknownKey)
    }

    @Test("Recording every successful write leaves nothing unsaved")
    func recordClearsPending() {
        var saved = BootstrapPreferenceSnapshot()
        var edited = saved
        edited.url = "https://example.invalid/m.json"
        edited.blurScreen = true
        edited.dialogIcon = "gearshape"
        for write in BootstrapPreferenceEdits.writes(from: saved, to: edited, isManaged: notManaged) {
            BootstrapPreferenceEdits.record(write, into: &saved)
        }
        #expect(saved == edited)
        #expect(BootstrapPreferenceEdits.writes(from: saved, to: edited, isManaged: notManaged).isEmpty)
    }

    @Test("A failed write stays pending, and reverting to the saved values clears it")
    func failedWriteStaysPending() {
        let saved = BootstrapPreferenceSnapshot()
        var edited = saved
        edited.reboot = true
        edited.dryRun = true
        var applied = saved
        BootstrapPreferenceEdits.record(.bool("reboot", true), into: &applied)
        #expect(BootstrapPreferenceEdits.writes(from: applied, to: edited, isManaged: notManaged) == [.bool("dryRun", true)])
        #expect(BootstrapPreferenceEdits.writes(from: applied, to: applied, isManaged: notManaged).isEmpty)
    }

    @Test("The helper's admin right is the system administrator right")
    func adminRight() {
        #expect(kHelperAdminRight == "system.privilege.admin")
    }
}

@Suite("Run argument policy")
struct HelperRunPolicyTests {
    @Test("A run with the machine's settings needs no administrator")
    func savedSettingsRun() {
        #expect(!HelperRunPolicy.requiresAdmin([]))
        #expect(!HelperRunPolicy.requiresAdmin(["--verbose"]))
        #expect(!HelperRunPolicy.requiresAdmin(["--verbose", "--dry-run"]))
    }

    @Test("Any argument that changes the source, credentials or behaviour needs an administrator")
    func customArgumentsNeedAdmin() {
        #expect(HelperRunPolicy.requiresAdmin(["--verbose", "--jsonurl", "https://example.invalid/m.json"]))
        #expect(HelperRunPolicy.requiresAdmin(["--headers", "Bearer x"]))
        #expect(HelperRunPolicy.requiresAdmin(["--no-follow-redirects"]))
        #expect(HelperRunPolicy.requiresAdmin(["--allow-unsigned"]))
        #expect(HelperRunPolicy.requiresAdmin(["--reboot"]))
        #expect(HelperRunPolicy.requiresAdmin(["--network-timeout", "30"]))
    }

    @Test("A value that looks like a harmless flag does not hide the option before it")
    func optionValueCannotLaunderFlag() {
        #expect(HelperRunPolicy.requiresAdmin(["--dialog-title", "--verbose"]))
    }
}

// MARK: - Reboot Tests

extension DryRunTests {

    @Test("A requested restart is issued before the run removes its LaunchDaemon and returns")
    func restartIssuedBeforeRunEnds() throws {
        let dir = NSTemporaryDirectory() + "bootstrapmate-reboot-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let orchestrator = IAOrchestrator.shared
        let saved = (orchestrator.config, orchestrator.baselineStatePath, orchestrator.finishRun)
        let savedRunCommand = CleanupManager.shared.runCommand
        let events = EventRecorder()
        let restart = "/sbin/shutdown -r now"
        // Never restored to the real command while a restart could still be queued.
        CleanupManager.shared.runCommand = { path, arguments in events.add(([path] + arguments).joined(separator: " ")) }
        orchestrator.finishRun = { events.add("finish") }
        defer {
            try? FileManager.default.removeItem(atPath: dir)
            orchestrator.config = saved.0
            orchestrator.baselineStatePath = saved.1
            orchestrator.finishRun = saved.2
            if events.all.contains(restart) { CleanupManager.shared.runCommand = savedRunCommand }
        }

        let manifest = dir + "/manifest.json"
        try Data(#"{"setupassistant": []}"#.utf8).write(to: URL(fileURLWithPath: manifest))
        #expect(ManifestManager.shared.loadManifest(from: "file://\(manifest)", followRedirects: false, authHeader: nil, skipValidation: false))
        ManifestManager.shared.setDryRun(false)
        var config = IAOrchestrator.OrchestratorConfig()
        config.enableDialog = false
        orchestrator.config = config
        orchestrator.baselineStatePath = dir + "/baseline.json"

        #expect(orchestrator.runAllStages(reboot: true))
        #expect(events.all == [restart, "finish"])
        #expect(CleanupManager.shared.isRestartRequested)
    }
}

private final class EventRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [String] = []
    func add(_ event: String) { lock.lock(); events.append(event); lock.unlock() }
    var all: [String] { lock.lock(); defer { lock.unlock() }; return events }
}

// MARK: - Script Output Tests

extension DryRunTests {

    @Test("A script that writes more than a pipe holds still finishes", arguments: ["", " >&2"])
    func largeOutput(redirect: String) throws {
        let dir = NSTemporaryDirectory() + "bootstrapmate-output-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let json = try throttleItem("loud.sh", "#!/bin/sh\nhead -c 300000 /dev/zero | tr '\\0' x\(redirect)\nexit 3\n", dir: dir)
        let item = try JSONDecoder().decode(ManifestItem.self, from: Data(json.utf8))
        DryRun.isEnabled = false

        let done = DispatchSemaphore(value: 0)
        let exitCode = ExitBox()
        DispatchQueue.global().async {
            exitCode.value = ScriptManager.shared.runScriptWithExitCode(item)
            done.signal()
        }
        #expect(done.wait(timeout: .now() + 30) == .success)
        #expect(exitCode.value == 3)
    }
}

private final class ExitBox: @unchecked Sendable {
    var value: Int32?
}

// MARK: - Userscript-only teardown Tests

@Suite("Userscript-only teardown Tests")
struct UserscriptTeardownTests {

    private func removals(dryRun: Bool, serviceName: String?) -> Int {
        var count = 0
        let environment = serviceName.map { ["XPC_SERVICE_NAME": $0] } ?? [:]
        finishUserscriptRun(dryRun: dryRun, environment: environment) { count += 1 }
        return count
    }

    @Test("The one-shot daemon's own userscript-only run removes it")
    func daemonRunRemovesDaemon() {
        #expect(removals(dryRun: false, serviceName: BootstrapMateConstants.daemonIdentifier) == 1)
    }

    @Test("A dry run, or a run started some other way, leaves the daemon alone")
    func otherRunsLeaveDaemon() {
        #expect(removals(dryRun: true, serviceName: BootstrapMateConstants.daemonIdentifier) == 0)
        #expect(removals(dryRun: false, serviceName: "0") == 0)
        #expect(removals(dryRun: false, serviceName: "com.github.bootstrapmate.helper") == 0)
        #expect(removals(dryRun: false, serviceName: nil) == 0)
    }
}

// MARK: - Package architecture Tests

@Suite("Package architecture Tests")
struct PackageArchitectureTests {

    private var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    /// Runs the preinstall with `sysctl` and `sw_vers` replaced by stubs.
    private func preinstall(arm64: Bool) throws -> (status: Int32, message: String) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("preinstall-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        // An Intel Mac has no hw.optional.arm64, so sysctl prints nothing and fails.
        let stubs = [
            "sysctl": arm64 ? "echo 1" : "exit 1",
            "sw_vers": "echo 15.0"
        ]
        var script = try String(
            contentsOf: root.appendingPathComponent("packaging/scripts/preinstall"), encoding: .utf8
        )
        for (name, body) in stubs {
            let stub = directory.appendingPathComponent(name)
            try "#!/bin/sh\n\(body)\n".write(to: stub, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stub.path)
            for prefix in ["/usr/sbin/", "/usr/bin/"] {
                script = script.replacingOccurrences(of: prefix + name, with: stub.path)
            }
        }
        let copy = directory.appendingPathComponent("preinstall")
        try script.write(to: copy, atomically: true, encoding: .utf8)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = [copy.path]
        let errors = Pipe()
        process.standardError = errors
        try process.run()
        let data = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    @Test("The preinstall refuses an Intel Mac and says why")
    func refusesIntel() throws {
        let result = try preinstall(arm64: false)
        #expect(result.status == 1)
        #expect(result.message.contains("Apple silicon"))
    }

    @Test("The preinstall accepts an Apple silicon Mac")
    func acceptsAppleSilicon() throws {
        #expect(try preinstall(arm64: true).status == 0)
    }

    @Test("Setup scripts only tell the reader to run files that exist", arguments: [
        "examples/setup-credentials.sh", "resources/setup-notarization.sh"
    ])
    func setupScriptsNameRealCommands(path: String) throws {
        let text = try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        let regex = try NSRegularExpression(pattern: #"\./([A-Za-z0-9_-]+\.sh)"#)
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let name = String(text[try #require(Range(match.range(at: 1), in: text))])
            #expect(
                FileManager.default.fileExists(atPath: root.appendingPathComponent(name).path),
                "\(path) says to run ./\(name)"
            )
        }
    }
}
