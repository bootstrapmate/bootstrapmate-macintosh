import Testing
@testable import BootstrapMateCLI

@Suite("Command Line Flag Tests")
struct CommandLineFlagTests {

    @Test("A flag that is not given leaves the saved setting alone")
    func absentFlagsOverrideNothing() throws {
        let command = try BootstrapMate.parse([])
        #expect(command.reboot == nil)
        #expect(command.dryRun == nil)
        #expect(command.silent == nil)
    }
}
