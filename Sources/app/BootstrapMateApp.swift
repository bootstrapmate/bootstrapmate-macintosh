//
//  BootstrapMateApp.swift
//  BootstrapMate
//
//  SwiftUI GUI for configuring BootstrapMate settings and running
//  the bootstrap process with real-time output.
//

import SwiftUI
import BootstrapMateCLI
import BootstrapMateCore
import BootstrapMateHelper

@main
struct BootstrapMateEntry {
    @MainActor
    static func main() {
        let arguments = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("-psn_") }
        switch arguments.first {
        case "--cli":
            BootstrapCLI.run(arguments: Array(arguments.dropFirst()))
        case "--helper":
            guard geteuid() == 0 else {
                FileHandle.standardError.write(Data("Helper mode requires root.\n".utf8))
                exit(EXIT_FAILURE)
            }
            HelperDaemon.run()
        case nil:
            if geteuid() == 0 || !CommandLine.arguments[0].hasSuffix("/Contents/MacOS/managedbootstrapinstall") {
                BootstrapCLI.run(arguments: [])
            } else {
                BootstrapMateApp.main()
            }
        default:
            BootstrapCLI.run(arguments: arguments)
        }
    }
}

struct BootstrapMateApp: App {
    @State private var xpcClient = XPCClient()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(xpcClient)
                .frame(minWidth: 700, minHeight: 500)
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 850, height: 748)
    }
}
