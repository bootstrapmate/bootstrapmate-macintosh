# Command Line Reference

Every flag the BootstrapMate CLI accepts, its type, default and effect. You need this page when
you are testing a manifest by hand, or reading the command line the helper used out of a log.
In a normal enrollment the LaunchDaemon passes only `--cli`, so no settings come from the command line, and
everything comes from the profile instead — see [Preferences](Preferences).

The command is a single flat command. There are no subcommands.

On an installed Mac the binary is inside the app bundle, at:

```
/Applications/Utilities/Managed Bootstrap Install.app/Contents/MacOS/managedbootstrapinstall
```

The package adds that folder to `PATH` through `/etc/paths.d/bootstrapmate`, so a Terminal window
opened after the install runs `managedbootstrapinstall` by name. There is no symlink. A script,
a launchd job or an MDM command does not read `/etc/paths.d` and should use the full path.
The tool installs packages and runs scripts as root, so start a run with `sudo`. `--last-run`,
`--version` and `--help` only read, and need no privileges.

The usage text printed by `--help` names the command `bootstrapmate`, the name of the build
product; the installed file is `managedbootstrapinstall`.

## Flag summary

| Flag | Type | Default | Summary |
|---|---|---|---|
| `--jsonurl <string>` | Option | none | Manifest URL to load |
| `--headers <string>` | Option | none | `Authorization` header value for downloads |
| `--dry-run`, `--no-dry-run` | Flag | the `dryRun` preference, else off | Download and verify every item; install nothing, run no scripts |
| `--follow-redirects`, `--no-follow-redirects` | Flag | the `followRedirects` preference, else on | Follow or refuse HTTP redirects |
| `--userscript`, `--no-userscript` | Flag | the `userscriptOnly` preference, else off | Run only userland scripts, then exit |
| `--reboot`, `--no-reboot` | Flag | the `reboot` preference, else off | Reboot after a successful provisioning run |
| `--silent`, `--no-silent` | Flag | the `silentMode` preference, else off | No console output, no dialog |
| `--verbose`, `--no-verbose` | Flag | the `verboseMode` preference, else off | Debug lines on the console, and the effective configuration |
| `--no-dialog` | Flag | `false` | Disable the SwiftDialog window |
| `--dialog-title <string>` | Option | the `dialogTitle` preference | Dialog title |
| `--dialog-message <string>` | Option | the `dialogMessage` preference | Dialog message |
| `--network-timeout <int>` | Option | the `networkTimeout` preference, else `120` | Seconds to wait for network |
| `--reporting-url <string>` | Option | none | Endpoint to POST the run summary to |
| `--no-verify-signature` | Flag | `false` | Skip package signature verification |
| `--expected-team-id <string>` | Option | none | Require this Apple Team ID |
| `--allow-unsigned` | Flag | `false` | Allow untrusted or unsigned packages |
| `--last-run` | Flag | `false` | Print the last run's summary as one line and exit |
| `--version` | Flag | — | Print the installed build's version and exit |
| `--help`, `-h` | Flag | — | Print usage and exit |

### `--jsonurl <string>`

* **Type**: String
* **Default**: none

The URL of the manifest to download and execute. Overrides the `url` preference. If neither is
set, BootstrapMate waits up to 300 seconds for a management profile, then exits 1.

### `--cli` and `--helper`

The binary also runs the settings app and the privileged helper, and its first argument picks the
mode. `--cli` runs the command-line tool with the arguments that follow it; use it in your own
daemon or wrapper. `--helper` runs the privileged helper and requires root. With no arguments it
runs the command-line tool when run as root or by its bare name from `PATH`, and opens the
settings app when a user runs the full path inside the bundle. Any other first argument is passed to the command-line tool.

### `--headers <string>`

* **Type**: String
* **Default**: none

The complete value of an `Authorization` header, for example `Basic …` or `Bearer …`. It is
sent over https to the manifest's host only; payloads on other hosts are fetched without it (use
pre-signed URLs for those). Overrides the `headers` preference and the
[secrets file](Preferences#headers). Releases up to v2026.12.09.1628 send it to every download, whatever the host; the limit to the manifest's host arrives after that (pre-release pilot-v2026.12.23.2234 and main).

### `--dry-run`, `--no-dry-run`

* **Type**: Flag
* **Default**: the `dryRun` preference, else off

Rehearses the manifest against a real Mac without changing it. Every item is downloaded and its
hash checked, and every package's signature is checked, so a broken URL, a stale hash or an
untrusted package fails the rehearsal. Nothing is installed, no script runs (the preflight
included), nothing is added to the install ledger, and the run does not reboot, post a report,
mark the Mac complete or remove its LaunchDaemon. Because the preflight does not run, a dry run
always rehearses the provisioning path. Items are logged as `[Dry Run] Would install` or
`[Dry Run] Would run` and recorded as skipped, and the session's run type is `dry-run`.

### `--follow-redirects`, `--no-follow-redirects`

* **Type**: Flag pair
* **Default**: the `followRedirects` preference, which defaults to on

Redirects are followed by default, for the manifest and for every item. `--no-follow-redirects`
refuses them: a redirected download then fails with the 3xx status and the address it pointed
to, and the log names both. `--follow-redirects` turns following back on over a preference that
refuses them. An item's own `followRedirects` field still overrides either for that item.

### `--userscript`, `--no-userscript`

* **Type**: Flag
* **Default**: the `userscriptOnly` preference, else off

Runs only the items of type `userscript` in the `userland` stage, then exits. Invoked as root,
each script runs as the console user; if no user is logged in, each script fails. The preflight
does not run, so this mode is never throttled. Exits 0 when every script succeeded and 1 when any
failed. Releases up to pilot-v2026.12.23.2234 have no `--no-userscript` and ignore the preference.

### `--reboot`, `--no-reboot`

* **Type**: Flag
* **Default**: the `reboot` preference, else off

Reboots the Mac five seconds after the run finishes, only when the run succeeded and was not a
baseline run. A failed run, a baseline run and a dry run never reboot.

### `--silent`, `--no-silent`

* **Type**: Flag
* **Default**: the `silentMode` preference, else off

Suppresses all console output. It also disables the SwiftDialog window. File logging is
unaffected.

### `--verbose`, `--no-verbose`

* **Type**: Flag
* **Default**: the `verboseMode` preference, else off

Writes debug-level lines to the console, and makes BootstrapMate log the effective
configuration under `Current Configuration:` near the start of the run. This is the fastest way
to see which manifest URL and which security settings a Mac actually resolved. The settings app
adds this flag to every run it starts.

### `--no-dialog`

* **Type**: Flag
* **Default**: `false`

Runs headless, with no SwiftDialog progress window, whatever the `enableDialog` preference says.
The dialog is also skipped automatically when SwiftDialog is not installed, either at
`/Applications/Utilities/Managed Notifications Dialog.app/Contents/MacOS/managednotificationsdialog`
or at `/usr/local/bin/dialog`, and on skip and baseline runs.

### `--dialog-title <string>`

* **Type**: String
* **Default**: the `dialogTitle` preference, else `Setting up your Mac`

Sets the title of the progress window, overriding the preference.

### `--dialog-message <string>`

* **Type**: String
* **Default**: the `dialogMessage` preference, else `Please wait while we configure your device...`

Sets the message shown under the title, overriding the preference.

### `--network-timeout <int>`

* **Type**: Int
* **Default**: the `networkTimeout` preference, else `120`

How many seconds to wait for a satisfied network path before continuing. On timeout
BootstrapMate performs one DNS resolution as a last check, logs `Network check timed out -
proceeding anyway`, and carries on regardless. The wait is never fatal.

### `--reporting-url <string>`

* **Type**: String
* **Default**: none

Where to POST the JSON run summary when the run ends. Overrides the `reportingUrl` preference.
There is no matching flag for the reporting `Authorization` header, which can only come from
the `reportingHeader` preference.

### `--no-verify-signature`

* **Type**: Flag
* **Default**: `false`

Turns off package signature verification entirely. When absent, the flag does not force
verification on — the preference value, which defaults to enabled, decides. See
[Security and Package Verification](Security-and-Package-Verification).

### `--expected-team-id <string>`

* **Type**: String
* **Default**: none, meaning any signature macOS trusts is accepted

Requires installer packages to be signed by this ten-character Apple Team ID. A mismatch is
always refused, including when unsigned packages are allowed.

### `--allow-unsigned`

* **Type**: Flag
* **Default**: `false`

Allows a package with no signature, or one macOS does not trust, to install. When absent, the
flag does not force the opposite — the preference decides. It never overrides a Team ID
mismatch.

### `--last-run`

* **Type**: Flag
* **Default**: `false`

Prints the record in `/Library/Managed Bootstrap/last-run.json` as one line of at most 1000
bytes and exits 0, without starting a session, so it is safe to call while a run is going. The
line is suited to an MDM custom attribute or a script result:

```
2026-10-04T19:15Z provisioning partial_failure v2026.10.04.1200 installed=1 skipped=0 failed=1: Agent: Download failed
```

The fields are the end time (or the start time while a run is going) in UTC to the minute, the
run type, the status, the version, the item counts, and each failed item with its error. It
prints `no run recorded` when there is no file. See [Logging and Reporting](Logging-and-Reporting).

### `--version`

* **Type**: Flag

Prints the installed build's version, `YYYY.MM.DD.HHMM`, and exits. The value is read from the
app bundle's `Info.plist` (`CFBundleShortVersionString` joined to `CFBundleVersion`), following
any symlink to the bundle. A binary run outside a bundle prints the version
stamped in at build time, or `dev` for a plain `swift build`.

### `--help`, `-h`

* **Type**: Flag

Prints usage and exits.

## Exit codes

| Code | Meaning |
|---|---|
| `0` | All stages completed; or the preflight chose skip; or a baseline was throttled; or `--userscript` mode finished with every script succeeding; or another run already holds the lock; or `--last-run`, `--version` or `--help` |
| `1` | The manifest could not be downloaded or decoded; or no manifest URL was configured; or a stage failed (including an expired userland login wait); or a `--userscript` script failed; or the process received `SIGTERM` |

There are no other exit codes. A failed item inside a stage is recorded but does not by itself
abort the run, though it does make the run exit 1.

## Examples

Check which build is installed.

```
managedbootstrapinstall --version
```

Read how the last run ended.

```
managedbootstrapinstall --last-run
```

Run a manifest by hand.

```
sudo managedbootstrapinstall --jsonurl https://example.com/bootstrap/manifest.json
```

Rehearse a manifest without touching the Mac: verbose, headless, downloading and verifying but
installing nothing.

```
sudo managedbootstrapinstall --jsonurl https://example.com/bootstrap/manifest.json --verbose --dry-run --no-dialog
```

Run a manifest served from an origin that requires an `Authorization` header.

```
sudo managedbootstrapinstall --jsonurl https://example.com/bootstrap/manifest.json --headers "Bearer YOUR_AUTH_TOKEN_HERE"
```

Enforce a signer for every package in the run, and report the result to a collector.

```
sudo managedbootstrapinstall --jsonurl https://example.com/bootstrap/manifest.json --expected-team-id AB12CD34EF --reporting-url https://example.com/bootstrap/report
```

Refuse HTTP redirects for the manifest and every item.

```
sudo managedbootstrapinstall --jsonurl https://example.com/bootstrap/manifest.json --no-follow-redirects
```

Re-run only the userland scripts, as the logged-in user, on a Mac that is already provisioned.

```
sudo managedbootstrapinstall --jsonurl https://example.com/bootstrap/manifest.json --userscript --verbose
```

## See also

* [Preferences](Preferences)
* [Security and Package Verification](Security-and-Package-Verification)
* [Manifest Reference](Manifest-Reference)
* [Logging and Reporting](Logging-and-Reporting)
* [Troubleshooting and Gotchas](Troubleshooting-and-Gotchas)
