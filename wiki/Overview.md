# Overview

BootstrapMate ships as one package containing an app bundle with one executable, a
LaunchDaemon, and a shared core library, plus a manifest you supply. This page names each
moving part, says what it does, and says what runs as root. Read [How It Works](How-It-Works)
next for the order they act in.

## The app bundle

The package installs one non-relocatable bundle:

```
/Applications/Utilities/Managed Bootstrap Install.app
```

The bundle holds one executable, `Contents/MacOS/managedbootstrapinstall`. It runs as the
settings app, as the CLI (`--cli`) or as the privileged helper (`--helper`). The bundle identifier
is `com.github.bootstrapmate`. BootstrapMate requires an Apple silicon Mac; the binary is arm64 only.

## The CLI

The CLI does all the provisioning work. It lives inside the bundle at
`Contents/MacOS/managedbootstrapinstall`, with symlinks at
`/usr/local/bin/managedbootstrapinstall` and `/usr/local/bootstrapmate/managedbootstrapinstall`.
Scripts should call the `/usr/local/bin` path. It is a single flat command — there are no
subcommands — that loads its configuration, fetches the manifest, runs the preflight, then
either skips, runs a baseline or runs the full bootstrap, writes status and logs, optionally
posts a run summary, and removes its own LaunchDaemon. It runs as **root**; it writes under
`/Library`, invokes `/usr/sbin/installer` and `/usr/sbin/pkgutil`, and runs `rootscript`
items as root and `userscript` items as the console user. Its flags and exit codes are in the
[Command Line Reference](Command-Line-Reference).

Only one run happens at a time. The CLI takes an exclusive lock on
`/Library/Managed Bootstrap/.run.lock`; a second instance exits 0 straight away and leaves
the live run's records alone.

## The bootstrap LaunchDaemon

`/Library/LaunchDaemons/com.github.bootstrapmate.plist` is what starts an unattended run.
Its `ProgramArguments` is the binary inside the bundle and passes only `--cli`, so no settings
come from the command line and everything the run needs must come from the `com.github.bootstrapmate` managed-preferences
domain. It sets `RunAtLoad` so the package's postinstall load starts a run immediately, and
`AbandonProcessGroup` so a `donotwait` child survives the daemon being booted out. There is
no `KeepAlive` and no schedule: the run happens once, and the CLI deletes this plist on the
way out. That makes the daemon one-shot by design. See
[Setup Assistant and MDM Bootstrap](Setup-Assistant-and-MDM-Bootstrap).

## The core library

`BootstrapMateCore` is the shared Swift library holding every manager the CLI, the settings app
and the helper use: configuration and precedence, manifest decoding (JSON and YAML), downloading and
SHA-256 verification, signature policy, package and script execution, the orchestrator that
sequences the stages, the baseline throttle and install ledger, status writing, logging,
SwiftDialog control and reporting. It is not something you install or invoke separately; it
is named here because the log lines and behaviour described across this wiki come from it,
whichever front end started the run.

## The settings app

Opened as an app, the executable is a SwiftUI app with three tabs — Prefs, Run and Logs — for
editing settings, starting a run and reading past runs. It runs as the **logged-in user**,
never as root, and installs nothing itself: it asks the privileged helper to launch the CLI
and streams the CLI's output back into its own window, and it asks the helper to write
machine-level preferences. Settings a configuration profile forces are greyed out, with one
banner explaining that a profile configures them. See [Managed Bootstrap Install App](Managed-Bootstrap-Install-App).

## The root XPC helper

The privileged helper is the same executable run with `--helper`, registered as the LaunchDaemon
`com.github.bootstrapmate.helper`, exposing the Mach service
`com.github.bootstrapmate.helper`. It runs as **root** and exists only so the unprivileged
app can do two privileged things: run the CLI with arguments (and stop it with SIGTERM), and
write or remove a fixed set of preferences in the `com.github.bootstrapmate` domain. It
accepts a connection only from a client signed by its own Apple Team ID, so an unsigned or
ad-hoc-signed build refuses every connection. The CLI and the LaunchDaemon-driven run do not
use the helper.

## The manifest

The manifest is the document you author and host. It is a JSON or YAML file with up to
three optional top-level arrays — `preflight`, `setupassistant` and `userland` — each
holding items. An item is one package to install or one script to run, identified by a
URL, an absolute destination `file` and a SHA-256 `hash`. BootstrapMate has no built-in
list of software; the manifest is the entire policy. See
[Manifests](Manifests) and the [Manifest Reference](Manifest-Reference).

## State on disk

Everything BootstrapMate keeps lives under `/Library/Managed Bootstrap`, which is
`root:wheel` and writable by root alone:

| Path | What it holds |
|---|---|
| `logs/` | One session directory per run; see [Logging and Reporting](Logging-and-Reporting) |
| `cache/` | The default download location for payloads |
| `status.json` | Per-phase status |
| `last-run.json` | A summary of the most recent run |
| `installed.json` | The install ledger: hashes of package files BootstrapMate installed |
| `baseline.json` | The outcome of the last baseline run, for the throttle |
| `.run.lock` | The single-run lock |

A state file or cached payload that is not root-owned, or that another account could write,
is ignored. See [Security and Package Verification](Security-and-Package-Verification).

## The handoff target

BootstrapMate has no recurring schedule of its own and no notion of removing software;
nothing in it is aware of Munki. The intended shape is that your manifest installs and
configures an ongoing configuration manager — on macOS, Munki — and that manager takes over
from the first user session onward. Everything about that transfer is therefore something you
author as manifest items, not a feature you turn on. See [Handoff to Munki](Handoff-to-Munki).

## See also

* [How It Works](How-It-Works)
* [Stages](Stages)
* [Baseline Mode](Baseline-Mode)
* [Glossary](Glossary)
* [Deployment](Deployment)
