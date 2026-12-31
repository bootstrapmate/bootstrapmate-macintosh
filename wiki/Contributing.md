# Contributing

How the repository is laid out, how to build and test it, and what a good change or bug report
looks like. Read this before opening a pull request or filing an issue.

## Repository layout

This is what is actually in the tree:

```
Sources/
  cli/                    bootstrapmate.swift — the whole command-line tool
  core/
    Managers/             ConfigManager, ManifestManager, IAOrchestrator, PackageManager,
                          ScriptManager, NetworkManager, SignatureVerifier, DialogManager,
                          StatusManager, ReportManager, SessionManager, CleanupManager,
                          TaskManager, BootstrapConfig
    Utilities/            BootstrapMateConstants, BuildInfo, BuildVersion, Logger,
                          SessionLog, LastRun, RunLock, FileTrust, DryRun,
                          PreflightDecision, BaselineThrottle, InstallLedger,
                          ArchitectureSkip, ManagementDetector, ManifestDecoder,
                          ManifestGenerator, AuthorizationHeaderFile,
                          CommandLineRedaction, LaunchdServices
    XPC/                  HelperXPCProtocol, HelperPreferencePolicy, PreferenceEdits
  app/                    BootstrapMateApp.swift
    Services/             XPCClient, AdminAuthorization
    ViewModels/           SettingsViewModel
    Views/                ContentView, RunView, LogView, ConsoleView, SettingsView,
                          ServicesSection
  helper/                 HelperDaemon.swift, HelperCommandRunner.swift
Tests/
  BootstrapMateCoreTests/ BootstrapMateCoreTests.swift, CommandLineFlagTests.swift, LaunchdServicesTests.swift
packaging/
  LaunchDaemons/          com.github.bootstrapmate.plist,
                          com.github.bootstrapmate.helper.plist
  resources/              Info.plist.template
  scripts/                preinstall, postinstall
resources/                BootstrapMate.icon/, BootstrapMate.png, setup-notarization.sh
examples/                 manifest.json, manifest.yaml, config.mobileconfig,
                          preflight.sh, setup-credentials.sh, .env.example
Makefile
Package.swift
Package.resolved
AGENTS.md
```

The Project Structure section of `README.md` describes an older layout with
`Sources/BootstrapMateCore/` and `Sources/BootstrapMateCLI/`, and names example files that do not
exist under those names. Trust the tree. If you move something, fix the README in the same pull
request. `AGENTS.md` carries the repository's agent instructions.

Two SPM products are built from those sources: the `managedbootstrapinstall` executable (target
`BootstrapMateApp`) and the `BootstrapMateCore` library. The CLI and the privileged helper are
library targets (`BootstrapMateCLI`, `BootstrapMateHelper`) linked into that one executable.
`BootstrapMateCore` depends on one third-party package, Yams; the CLI additionally depends on
swift-argument-parser.

## Building and running the tests

```bash
swift build
```

```bash
swift test
```

```bash
swift build -c release --arch arm64
```

None of that needs signing credentials. The full signed and notarized package build is a
separate path — see [Building and Signing](Building-and-Signing).

Most tests use swift-testing: `import Testing`, `@Suite`, `@Test` and `#expect`;
`LaunchdServicesTests.swift` uses XCTest. The main test file holds over twenty suites, covering among other things the session log and last-run
record, the architecture skip, preflight decisions, the install ledger, dry runs, redirects,
managed preferences, the baseline throttle, run bounds, the build version, interrupted runs, file
trust, the management detector, the helper's preference policy, and the app-rename upgrade. A
deployment-target test fails if `Package.swift`, `Info.plist.template` and the preinstall disagree
on the macOS floor. The test target depends on `BootstrapMateCore` and `BootstrapMateCLI`, so the
app and the helper targets are verified by building and running them; logic worth testing belongs in
core.

The postinstall script can be exercised without touching the boot volume: with
`BOOTSTRAPMATE_TEST_ROOT` set to a scratch directory, every path is prefixed with it and
`launchctl` is skipped, and `BOOTSTRAPMATE_TEST_RUNNING_PID` stands in for a running job. The
installer never sets either.

CI runs on every pull request against `main`: dependency resolution, a debug build, `swift
test`, an arm64 release build, and an unsigned `pkgbuild` smoke test. It must be green
before a merge.

## Conventions visible in the tree

* The package is Swift 6 (`swift-tools-version:6.0`) and targets macOS 14.
* Behaviour lives in `Sources/core`, not in the executables. `Sources/cli/bootstrapmate.swift`
  parses arguments and drives the orchestrator; the GUI never installs anything itself, it asks
  the helper over XPC. New provisioning logic belongs in a core manager.
* Managers are named `<Area>Manager` and live one type per file under `Managers/`. Each exposes a
  `nonisolated(unsafe) public static let shared` singleton that callers use rather than
  constructing an instance.
* Paths, identifiers and defaults are centralised in `BootstrapMateConstants`. Do not hardcode
  a path in a manager.
* All output goes through `Logger` so that it is timestamped, levelled and written to the run
  log. See [Logging and Reporting](Logging-and-Reporting).
* The manifest models are plain `Codable` structs with no `CodingKeys`. **The Swift property
  name is the wire format.** Renaming a property silently changes the key administrators must
  write in their manifests, so treat any rename there as a breaking change and update
  [Manifest Reference](Manifest-Reference) and the files in `examples/` with it.
* Adding a preference key means touching `ConfigManager` for the read, threading the value to
  the code that uses it, and — if the Prefs tab edits it — adding it to `HelperPreferencePolicy`
  and `ManagementDetector` too. A key that is read but never consumed is a bug; update
  [Preferences](Preferences) with any new key.
* Anything root reads back from disk goes through `FileTrust`, so a file another account could
  have written is never acted on.

## Branches and pull requests

Work on a branch and open a pull request against `main`; the history is merged pull requests,
with branches named for the change, such as `fix/userland-resilience`. Direct pushes to `main`
are not the norm.

Keep a pull request to one change. The commit subject is a plain, present-tense sentence saying
what the change does, for example "Run userland regardless of setupassistant item failures" —
no bracketed tags, no type prefixes on new commits.

If you are working on several things at once, the repository's convention is git worktrees
placed inside the repository at `./.worktrees/<name>`, not as sibling directories.

Releases are cut by pushing a `v<version>` tag; see [Release Notes](Release-Notes) for the
scheme. Do not tag as part of a feature pull request.

## Reporting a bug

Provisioning failures are almost always diagnosable from the run log, so include it. A good
report has:

* **The installed version** and **the last run's summary**:

  ```bash
  managedbootstrapinstall --version
  ```

  ```bash
  managedbootstrapinstall --last-run
  ```

* **The macOS version and architecture** of the affected Mac, and whether the run happened
  during Setup Assistant, after login, or was started by hand.
* **The relevant part of the run log** from the failed run's session directory,
  `/Library/Managed Bootstrap/logs/YYYY-MM-DD/HHMMSS/bootstrap.log`. Attach that run's
  `session.json` too — it is small and gives the outcome, duration and error count at a
  glance. Include the whole section around the failure rather than a single line — the line before an error usually says which item was
  being processed. [Logging and Reporting](Logging-and-Reporting) explains the format and which
  greps answer which question.
* **`/Library/Managed Bootstrap/status.json`**, which records the stage, exit code and last
  error per phase.
* **The postinstall's lines in `/var/log/install.log`** if the problem is that nothing ran at all — that is
  where the package install and the `launchctl` load leave their evidence.
* **The manifest item that failed**, with its `type`, `file`, `url` and `hash` fields, and the
  exact flags or managed-preference keys in effect.

Redact before you post. Issues on this repository are public: replace internal hostnames and
manifest URLs with `https://example.com/` equivalents, and remove serial numbers, user names
and Team IDs. The log's structure is what matters, not the values.

Check [Troubleshooting and Gotchas](Troubleshooting-and-Gotchas) first. Several behaviours that
look like bugs are known and documented there, including boolean preferences the CLI overrides,
and a missing LaunchDaemon plist after a completed run.

## See also

* [Building and Signing](Building-and-Signing)
* [Release Notes](Release-Notes)
* [Logging and Reporting](Logging-and-Reporting)
* [Troubleshooting and Gotchas](Troubleshooting-and-Gotchas)
* [Manifest Reference](Manifest-Reference)
