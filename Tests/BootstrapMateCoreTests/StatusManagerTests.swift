import Foundation
import Testing
@testable import BootstrapMateCore

@Suite("Status Manager Tests")
struct StatusManagerTests {

    @Test("Phase results survive completion and are dropped when the next run starts")
    func completionKeepsPhases() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let status = StatusManager(
            statusPlistPath: directory.appendingPathComponent("status.plist").path,
            baseDirectory: directory.path
        )
        status.initialize(version: "2026.01.02.0304")

        status.setPhaseStatus(phase: .preflight, stage: .completed)
        status.setPhaseStatus(phase: .setupAssistant, stage: .completed)
        status.writeSuccessfulCompletionPlist()

        #expect(status.getLastRunVersion() == "2026.01.02.0304")
        #expect(status.getPhaseStatus(phase: .preflight)?.stage == .completed)
        #expect(status.getPhaseStatus(phase: .setupAssistant)?.stage == .completed)

        status.setPhaseStatus(phase: .userland, stage: .running)

        #expect(status.getLastRunVersion() == nil)
        #expect(status.getPhaseStatus(phase: .setupAssistant)?.stage == nil)
        #expect(status.getPhaseStatus(phase: .userland)?.stage == .running)
    }
}
