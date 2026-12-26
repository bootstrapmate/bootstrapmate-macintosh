# Managed Bootstrap Install App

The package installs a settings app, **Managed Bootstrap Install**, at
`/Applications/Utilities/Managed Bootstrap Install.app`. It edits BootstrapMate's machine-level
preferences, starts a run and streams its output, and shows past runs. This page covers what each
tab does, how it gets root without running as root, and why it may report the helper as
unavailable. The app is optional: enrollment runs come from the LaunchDaemon and never touch it.

## How it is put together

The app runs as the logged-in user. Everything that needs root goes through the privileged
helper, which is the same executable run with `--helper` as a LaunchDaemon
(`com.github.bootstrapmate.helper`) that the package postinstall loads and that exposes the Mach
service `com.github.bootstrapmate.helper`. The app asks the helper to do exactly two kinds of
thing:

* **Run or stop the CLI.** The helper launches `managedbootstrapinstall` from the same bundle with
  the arguments the app sends, streams each output line back, and reports the exit code. Stop sends
  the CLI SIGTERM, which closes SwiftDialog and records the run as `interrupted`.
* **Write or remove a preference** in the `com.github.bootstrapmate` domain, at machine level
  (`/Library/Preferences`), which is where the CLI reads it.

The helper accepts a connection only from a client signed by its own Apple Team ID, and the system
rechecks that on every message. An unsigned or ad-hoc signed bundle has no Team ID, so its helper
refuses every connection. So nothing else on the Mac can drive the helper. On a signed build,
standard users can run with the saved machine settings; running unsaved edits requires an
administrator.

The window opens at 850 × 748 and has three tabs.

## Prefs

The Prefs tab shows the app's name and description, the settings groups, a read-only Services list
of BootstrapMate's launchd jobs, and a bottom bar with Documentation, Report Issue, Revert and
Save. The settings are in four groups:

| Group | Settings | Preference key |
|---|---|---|
| Connection | Manifest URL, Authorization header, Follow HTTP redirects | `url`, `headers`, `followRedirects` |
| Behavior | Reboot after completion, Suppress console output, Enable verbose logging, Download and verify only, Only run userland scripts | `reboot`, `silentMode`, `verboseMode`, `dryRun`, `userscriptOnly` |
| Dialog | Show SwiftDialog UI during run, title, message, icon, Blur screen behind dialog | `enableDialog`, `dialogTitle`, `dialogMessage`, `dialogIcon`, `blurScreen` |
| Advanced | Keep downloaded payloads after a successful run, network timeout in seconds | `retainCache`, `networkTimeout` |

Changes are written only when you click Save (Cmd-S), which asks for an administrator name and
password; Revert discards them. The Authorization header is shown as status only (Set by profile,
Set or Not set); set it with a profile or the [secrets file](Preferences#headers).

An eye button beside the Manifest URL field (**Preview manifest content**) fetches the URL, with the header, and shows the document in a popover.

Forced settings are greyed out, with one banner explaining that a profile configures them. A key
counts as forced under any of its accepted spellings. The app does not try to save it, and the
helper refuses the write if asked. Keys set locally, for example by an earlier save from this app,
stay editable. When a profile forces every setting, Save and Revert are not shown.

The file these values are written to, `/Library/Preferences/com.github.bootstrapmate.plist`, is
also the file each run rewrites with its status, so a locally saved setting does not survive the
next run. Deliver settings a run depends on by configuration profile; see
[Troubleshooting and Gotchas](Troubleshooting-and-Gotchas).

The helper writes only these fourteen keys, each only with its expected type. Any other key, a
wrong type, another domain or a profile-forced key is refused, and the helper logs the refusal
with `NSLog`.

Saved Reboot after completion, Download and verify only, and Suppress console output toggles apply
to daemon-driven runs and app runs, and so do **Enable verbose logging** and **Only run userland
scripts**, although an app run always passes `--verbose`. Releases up to pilot-v2026.12.23.2234 override those last two on
every run. See [Preferences](Preferences).

## Run

The Run tab has a **Run Managed Bootstrap Install** button, **Stop**, **Clear**, and a **Debug**
toggle that shows or hides debug lines in the console view. A run with nothing unsaved passes only
`--verbose`. With unsaved edits it passes them as flags after an administrator prompt:
`--jsonurl`, `--no-follow-redirects`, `--dry-run` or `--no-dry-run`, `--reboot` or `--no-reboot`,
`--silent` or `--no-silent`, `--userscript` or `--no-userscript`, `--no-dialog`, and `--dialog-title`, `--dialog-message` or
`--network-timeout` when those differ from their defaults.
The output streams into the console view as it happens, and the tab ends on Completed or
`Failed (exit <code>)`.

The Run button is disabled, and the tab shows **Helper not available**, while the helper is not
reachable. A run started here obeys the same single-run lock as any other: if a run is already
going, the CLI exits at once.

## Logs

The Logs tab lists runs from `/Library/Managed Bootstrap/logs`, newest first: one entry per
session directory, showing that run's `bootstrap.log`, plus any flat per-run `.log` file at the
logs root. A filter box narrows the lines shown, and sidebar buttons open the selected log in the default
editor, open the logs folder in Finder, and reread the directory. With no runs yet, both panes fill
the window: the sidebar names the logs directory and the detail pane says there are no logs yet. See
[Logging and Reporting](Logging-and-Reporting).

## Helper not available

When the app cannot reach the helper, check these in order:

1. The bundle is signed with a Developer ID. An unsigned package's helper refuses every
   connection until the bundle is signed; see [Building and Signing](Building-and-Signing). From
   the next release, each release also carries `BootstrapMate-<version>-signed.pkg`, signed and
   notarized; deploy that one. Earlier releases are unsigned.
2. The helper is loaded:

```
launchctl print system/com.github.bootstrapmate.helper
```

3. The helper logs each connection it accepts or rejects, with the reason, to the unified log:

```
log show --predicate 'subsystem == "com.github.bootstrapmate.helper"' --last 1h
```

## See also

* [Overview](Overview)
* [Preferences](Preferences)
* [Command Line Reference](Command-Line-Reference)
* [Security and Package Verification](Security-and-Package-Verification)
* [Troubleshooting and Gotchas](Troubleshooting-and-Gotchas)
