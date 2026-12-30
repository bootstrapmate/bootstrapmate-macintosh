# Release Notes

What has shipped, newest first. Read this when you are deciding whether to move your fleet to a
newer build, or when you are trying to work out which behaviour change explains something you
are seeing on a Mac.

## Versioning and where releases are published

Versions are date-based: `YYYY.MM.DD.HHMM`, taken from the build timestamp. Git tags carry the
same string with a leading `v`, for example `v2026.06.22.1234`. Pushing such a tag is what
triggers a release; there is no separate release branch. The scheme and its split into
`CFBundleShortVersionString` and `CFBundleVersion` are described on
[Building and Signing](Building-and-Signing).

Each release is published as a GitHub release on this repository with the installer package
`BootstrapMate-<version>.pkg`, which is **unsigned and un-notarized**. From the next release, each release also carries `BootstrapMate-<version>-signed.pkg`, signed and notarized; deploy that one. Earlier releases are unsigned.

`managedbootstrapinstall --version` prints the installed release, read from the app bundle.
Builds before v2026.10.05.0944 printed the current time instead; on those, read the bundle's
`CFBundleShortVersionString`. Builds before v2026.10.05.0926 install the bundle as
`/Applications/Utilities/BootstrapMate.app`:

```bash
defaults read /Applications/Utilities/BootstrapMate.app/Contents/Info CFBundleShortVersionString
```

## On main, not yet tagged

* Put the command on `PATH` through `/etc/paths.d/bootstrapmate` and stop installing symlinks
  (#77). An upgrade removes the `/usr/local/bin/managedbootstrapinstall` and
  `/usr/local/bootstrapmate` links earlier builds left. A script that called one of those paths
  must call
  `/Applications/Utilities/Managed Bootstrap Install.app/Contents/MacOS/managedbootstrapinstall`
  instead. The progress window runs the dialog command inside `Managed Notifications Dialog.app`
  when it is there, and `/usr/local/bin/dialog` otherwise. Manifest scripts now get the
  directories listed in `/etc/paths.d` on `PATH`, after the system ones, so they can still call
  such a tool by its bare name; see [Item Types](Item-Types).
* Publish a signed, notarized `-signed.pkg` beside the unsigned one (`855bc64`, PR #29).
* Issue the `--reboot` restart before the run ends, stop noisy scripts hanging the run, and let the
  saved `reboot`, `dryRun` and `silentMode` settings apply when their flags are absent (`578fcd5`,
  PR #69). A Mac whose preferences or profile already set one of these to `true` now acts on it.

## pilot-v2026.12.23.2234

Pre-release, 2026-12-23.

* Send the `Authorization` header only to the manifest's host, and read it from a root-only file
  (`0f16016`, PR #48).
* Redact credentials from recorded command lines (`e7fd936`, PR #49).

## v2026.12.09.1628

Tagged commit `059c50d`, 2026-12-09. The latest release.

* Log the SIGTERM from the run's own bootout at INFO (`059c50d`, PR #66).

## v2026.12.09.1551

Tagged commit `7dc479e`, 2026-12-09. The same changes up to PR #62 were first published as the
pre-release pilot-v2026.12.01.1420.

* Show one profile banner and a Services list in Prefs (PRs #54, #58).
* Ask for an administrator on Save instead of saving automatically (PR #56).
* Move the documentation links to the bottom bar and show the authorization header as status
  only (PRs #59, #60).
* Ship one executable, `managedbootstrapinstall`, built for arm64 only (PR #62).
* Keep the level a script states on its stderr lines (PR #64).

## v2026.10.08.0533

Tagged commit `398b7f4`, 2026-10-08.

* Fill the Logs tab when there are no logs (`263d6cb`, PR #45). The settings app's Logs tab shows
  an empty state naming the logs directory instead of a blank pane.
* Pass the swiftDialog authorisation key, and treat empty header and icon settings as unset
  (`398b7f4`, PRs #46 and #47).

## v2026.10.06.1846

Tagged commit `aa32c9e`, 2026-10-06.

* Limit the helper's preference writes to BootstrapMate's own keys (`aa32c9e`, PR #44). The
  privileged helper writes only the fifteen keys the Prefs tab edits, only in the
  `com.github.bootstrapmate` domain, only with the expected type, and never a key a configuration
  profile forces. See [Managed Bootstrap Install App](Managed-Bootstrap-Install-App).

## v2026.10.06.1727

Tagged commit `deba8c9`, 2026-10-06.

* Run a new version's baseline, retry interrupted runs, and act only on root-owned files
  (`333d6c2`, PR #42). A BootstrapMate version that has not completed a baseline is exempt from
  the interval; an interrupted baseline is retried by the next run; `/Library/Managed Bootstrap`
  is kept `root:wheel` and root-writable only, and state files, cached payloads and the force file
  that another account could have written are ignored. Only one run happens at a time, and the
  postinstall leaves a run in progress alone. See [Baseline Mode](Baseline-Mode) and
  [Security and Package Verification](Security-and-Package-Verification).
* Lock a settings field only when a configuration profile forces it (`deba8c9`, PR #43).

## v2026.10.05.0944

Tagged commit `c7638f3`, 2026-10-05.

* Report the build's real version and never leave a run stuck as running (`c7638f3`, PR #41).
  `--version`, the log header, `session.json`, `last-run.json` and the report carry the version
  read from the app bundle. SIGTERM closes the session as `interrupted`, and a run left `running`
  by a crash is marked `interrupted` by the next one.

## v2026.10.05.0926

Tagged commit `99dd11c`, 2026-10-05.

* Rename the app to Managed Bootstrap Install (`697a887`, PR #37). The bundle installs as
  `/Applications/Utilities/Managed Bootstrap Install.app`; an upgrade removes
  `/Applications/Utilities/BootstrapMate.app`. The CLI, LaunchDaemon label, bundle identifier,
  preference domain and `/Library/Managed Bootstrap` keep their names.
* Honour the managed preference keys that were read and ignored (`d15bed3`, PR #38).
  `networkTimeout`, `enableDialog`, `dialogTitle`, `dialogMessage`, `dialogIcon`, `blurScreen` and
  `retainCache` take effect; `installPath`, `daemonIdentifier` and `agentIdentifier` are dropped
  and logged as unsupported. See [Preferences](Preferences).
* Honour `followRedirects` instead of always following redirects (`9ff101f`, PR #36), with
  `--follow-redirects` / `--no-follow-redirects` and the per-item field.
* Make `--dry-run` download and verify but never install, run scripts or record (`622cd42`,
  PR #35).
* Set macOS 14 as the one deployment floor and fix the `retrywait` default in the examples
  (`2b55d76`, PR #34). The package preinstall refuses older Macs.
* Throttle baseline runs and bound retries so a run never repeats unintentionally (`5f8e16f`,
  PR #39), and apply the throttle only after the preflight chooses baseline mode (`99dd11c`,
  PR #40). Download attempts are capped at 5 and the wait at 60 seconds.

## v2026.10.04.1228

Tagged commit `7fdb091`, 2026-10-04.

* Label sessions with the preflight's run mode and keep a last-run summary (`7fdb091`, PR #33).
  `run_type` records `skip`, `baseline` or `provisioning`; `/Library/Managed Bootstrap/last-run.json`
  and `managedbootstrapinstall --last-run` summarise the most recent run. See
  [Logging and Reporting](Logging-and-Reporting).

## v2026.10.03.1235

Tagged commit `063e271`, 2026-10-03.

* Let the GUI run the bootstrap and put the CLI on PATH (`063e271`, PR #31). The helper trusts
  clients signed by its own Team ID and runs the CLI from its own bundle, and the postinstall links
  `/usr/local/bin/managedbootstrapinstall`.

## v2026.10.01.1701

Tagged commit `6926e1d`, 2026-10-01.

* Add baseline mode for already-provisioned Macs (`6926e1d`, PR #30). A preflight exit of 2 runs
  `setupassistant` items with no dialog, no userland and no reboot; the install ledger skips
  packages BootstrapMate already installed; items opt out with `"baseline": false`. See
  [Baseline Mode](Baseline-Mode).
* Run userland scripts as the console user and bound the login wait (`4c3b0c6`, PR #28).
  `userscript` items run through `launchctl asuser` and `sudo -u`; `userlandLoginTimeout`
  (default 3600) bounds the wait for a user.
* Fix `skipIf` inversion, unchecked download status, and dropped preflight scripts (`148bba3`,
  PR #27). A `skipIf` item downloads on the architecture it is for; a non-2xx download fails with
  its status; every preflight `rootscript` runs.
* Read `AGENTS.md` as the repository's agent instructions (`ed45799`).

## v2026.09.03.1924

Tagged commit `7b431f0`, 2026-09-03.

* Give each run a session directory with structured events (`7b431f0`, PR #12). In place of a
  single flat `yyyy-MM-dd-HHmmss.log` at the logs root, each run owns
  `/Library/Managed Bootstrap/logs/YYYY-MM-DD/HHMMSS/`, holding `bootstrap.log` in the same
  line format as before, `events.jsonl` with one JSON record per log line, and `session.json`
  with the run's outcome, duration and error counts. Retention gained a cap of the newest 100
  session directories alongside the 30-day age sweep, and the GUI's Logs tab lists session
  directories as well as any flat file left by the previous layout. Scripts that globbed
  `logs/*.log` need updating to `logs/*/*/bootstrap.log`. See
  [Logging and Reporting](Logging-and-Reporting).

## v2026.09.02.2149

Tagged commit `f116e2c`, 2026-09-02.

* Stamp every log line, including captured script output (`1f01b46`). Output captured from
  `rootscript` and `userscript` items carries the same timestamp and level prefix as the
  rest of the log, so a script's output can be correlated with the surrounding run. See
  [Logging and Reporting](Logging-and-Reporting).

## v2026.09.02.0801

Tagged commit `a829cf5`, 2026-09-01.

* Align log file format with the shared convention and add 30-day retention (`a829cf5`, PR #9).
  Log files are named from the run's start time and a new file is written per run; files older
  than 30 days are deleted when the logger initialises.

## v2026.06.22.1234

Tagged commit `7c2f00d`, 2026-06-22.

* Rename CLI binary to `managedbootstrapinstall` and consolidate staging on
  `/Library/Managed Bootstrap` (`7c2f00d`, PR #6). This is the change that moved the on-disk
  paths documented in [Deployment](Deployment) and
  [Troubleshooting and Gotchas](Troubleshooting-and-Gotchas).
* Fetch bootstrap data uncached so manifest hash diffs always self-heal (`132b0aa`, PR #2). The
  URL session keeps no cache, so a stale copy cannot defeat the SHA-256 check.
* Post a vendor-neutral run summary on completion (`5464b52`, PR #5). See
  [Logging and Reporting](Logging-and-Reporting).
* Verify installer package signatures before running as root (`c64d3f0`, PR #3). See
  [Security and Package Verification](Security-and-Package-Verification).
* Rename MDM detector and references to Management (`a39ea15`, PR #4).
* Upgrade GitHub Actions to Node24-compatible versions (`08f9b47`).
* Strip user attribution from generated release notes (`a309a59`).

## v2026.06.09.2146

Tagged commit `65f3561`, 2026-06-09.

* CI: build on `macos-26` with Xcode 26 for the Liquid Glass SDK (`65f3561`).

## v2026.06.09.2141

Tagged commit `ef046ff`, 2026-06-09. The first tagged release.

* Add unsigned release workflow; Munki pipeline signs the pkg downstream (`ef046ff`). This
  established the current arrangement: the public repository builds and publishes an unsigned
  package, and signing happens in a private downstream pipeline.

### Before the first tag

Development up to that point is untagged. Grouped by theme, from the commit log:

* **Structure.** Refactor to standard Swift Package Manager structure (`e14fc5a`), add packaging
  source directory (`3471ca8`), add test suite structure (`398f247`), update build system
  configuration (`13ab0cc`), add GitHub Actions CI workflow (`37c314f`), rename source code
  folders (`31ecc0e`).
* **Manifests and configuration.** Implement support for YAML manifest formats (`8ada997`), add
  a configuration file for deployment settings (`2089a6c`), add cache directory constant
  (`dbf4682`), add example configuration files (`bd7e45f`), organise examples and scripts into a
  resources directory (`6f271c6`).
* **Run behaviour.** Make the bootstrap daemon one-shot and stop reaping the userland run
  (`401c042`), run userland regardless of `setupassistant` item failures (`286bf8a`, PR #1),
  handle SIGTERM to terminate SwiftDialog gracefully on exit (`bc0e9e9`).
* **GUI.** Add `LogView`, `RunView` and `SettingsView` (`2b6ddae`), auto-save and manifest
  preview in the settings view model (`05d0318`), a `TextEditor` for loaded content
  (`e0d0b25`), a save keyboard shortcut (`ba29179`), window size and debug output filtering
  (`11831bc`).
* **Packaging and assets.** Icon compilation and Info.plist app-icon support (`4c22f45`), icon
  artwork (`263ac59`, `4465b6b`).
* **Documentation.** Documentation and configuration templates (`e7a4162`), documentation
  cleanup (`341944d`), README description (`f9f51ed`).

## How to read this page

Each tagged release gets its own section here, newest first, listing the changes that landed
since the previous tag with the commit subjects as evidence. When a new tag is pushed, add a
section for it above the current top one rather than editing an existing section — released
notes describe what shipped and should not be rewritten afterwards.

## See also

* [Building and Signing](Building-and-Signing)
* [Deployment](Deployment)
* [Contributing](Contributing)
* [Troubleshooting and Gotchas](Troubleshooting-and-Gotchas)
