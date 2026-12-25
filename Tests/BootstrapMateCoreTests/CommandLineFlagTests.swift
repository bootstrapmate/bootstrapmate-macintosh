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
        #expect(command.userscript == nil)
        #expect(command.verbose == nil)
    }

    @Test("Userscript-only and verbose can be turned off as well as on")
    func flagsHaveBothForms() throws {
        let on = try BootstrapMate.parse(["--userscript", "--verbose"])
        #expect(on.userscript == true)
        #expect(on.verbose == true)
        let off = try BootstrapMate.parse(["--no-userscript", "--no-verbose"])
        #expect(off.userscript == false)
        #expect(off.verbose == false)
    }
}
