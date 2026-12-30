# FAQ

The questions administrators ask in the first week, answered from the shipping behaviour.
Where an answer turns on something surprising, it links to the page that covers it in
full.

## How is this different from InstallApplications?

BootstrapMate is a Swift tool descended from an InstallApplications migration, and it
keeps the vocabulary: the same three stages (`preflight`, `setupassistant`, `userland`),
the same item types, and the same key names for `hash`, `packageid`, `version`, `retries`,
`retrywait` and `donotwait`. What it adds is package signature verification with
`expectedTeamID` and `allowUnsigned`, YAML manifests alongside JSON, a baseline mode for
in-use Macs, a SwiftDialog progress window, per-run session logs and a last-run summary,
an optional run-summary POST, and a settings app. The most important difference in practice
is spelling: manifest keys decode against Swift property names, so it is `skipIf` and
`followRedirects` in camelCase, not `skip_if`.

## Does it replace Munki?

No. BootstrapMate installs what the manifest lists and deletes its own LaunchDaemon. It has
no schedule of its own, no check-in, no concept of uninstalling software and no awareness of
what should be on the Mac tomorrow. The intended shape is that its manifest installs and
configures Munki, and Munki manages the machine from then on. See
[Handoff to Munki](Handoff-to-Munki).

## Does BootstrapMate do the Munki handoff for me?

It does not — there is no Munki-specific code anywhere in it. Installing munkitools,
writing Munki's preferences and putting Munki into bootstrap mode are all things you
author as ordinary manifest items, typically a `package` followed by a `rootscript` in the
`setupassistant` stage. That is deliberate; it is also why nothing in the tool will warn
you if you forget.

## Can it keep already-provisioned Macs up to date?

For the tooling in its own manifest, yes. Have your preflight exit 2 on a Mac that is already
provisioned, and the run refreshes `setupassistant` items with no dialog, no `userland` and no
reboot, skipping packages already at the manifest's version or already installed by
BootstrapMate. A throttle keeps baselines at least six days apart by default. Something still has
to start the run — a package reinstall or your MDM's schedule. See [Baseline Mode](Baseline-Mode).

## What happens if the network is down?

The run waits for a usable network path for up to `--network-timeout` seconds, or the
`networkTimeout` preference (default 120), then does one DNS check as a last resort, then
continues regardless. A network timeout is never fatal on its own — you get
`Network check timed out - proceeding anyway` in the log, and the failure surfaces later as
download failures.

## What happens if a package fails?

It depends on the stage. A failure in `setupassistant` or `userland` is recorded against
that item, the remaining items still run, and the run as a whole exits 1 — a single bad
package must not strand provisioning. A `preflight` script that cannot be downloaded or
launched is different: it fails the phase and skips both remaining stages. There is no
retry on an install failure; `retries` and `retrywait` govern downloads only.

## Can items run as the logged-in user?

Yes. `userscript` items in `userland` run as the console user, through `launchctl asuser` and
`sudo -u`, so they get that user's home directory and defaults domain. `rootscript` items run as
root wherever they are. A `userscript` with no console user to run as fails rather than falling
back to root. See [Item Types](Item-Types).

## Can it run more than once?

The CLI can be run by hand as often as you like, one run at a time. The unattended daemon
cannot: cleanup at the end of every run — including a run that preflight skipped — deletes
`/Library/LaunchDaemons/com.github.bootstrapmate.plist` and boots the job out. To get another
unattended run, reinstall the package or have your MDM run the CLI. A missing plist is the normal
state of a Mac that has already provisioned, not a fault.

## Is a second run safe if the first one half-completed?

Broadly yes, but by re-doing work rather than by resuming it. Every run starts from the top
with a new run id, and the interrupted one is recorded as `interrupted`. Files whose SHA-256
already matches are not re-downloaded, and a `package` with both `packageid` and `version` set is
skipped when `pkgutil` already reports that receipt at that version or newer. Anything without
those two keys will be installed again, except in a baseline run, where the install ledger skips a
package file BootstrapMate already installed.

## How do I tell what version is installed?

Ask the CLI:

```
managedbootstrapinstall --version
```

It reads the app bundle's version, the same value the log header, `session.json`,
`last-run.json` and the report carry. `pkgutil --pkg-info com.github.bootstrapmate` gives the
version of the package receipt.

## How do I see how the last run went without reading logs?

```
managedbootstrapinstall --last-run
```

One line with the time, run type, status, version and item counts, plus each failed item and its
error. It is designed to be an MDM custom attribute. See [Logging and Reporting](Logging-and-Reporting).

## Are unsigned packages allowed?

Only if you say so. Every `package` item is checked with `pkgutil --check-signature` before
`installer` runs, and an untrusted or unsigned package is refused with
`Refusing to install <pkg>: untrusted or missing signature`. Setting `allowUnsigned` — as a
preference, as a per-item key, or with `--allow-unsigned` — permits it with a warning in
the log. A Team ID mismatch against `expectedTeamID` is refused in every case;
`allowUnsigned` does not override it. Scripts are never signature-checked at all — their
only protection is the SHA-256 hash, which is a good reason to host them somewhere you
control. See [Security and Package Verification](Security-and-Package-Verification).

## What happens if nobody ever logs in?

The `userland` stage waits up to `userlandLoginTimeout` seconds (default 3600) for a console
user. After that it records the stage and its items as skipped, and the run finishes, reports and
removes its LaunchDaemon, ending unsuccessful. Set the timeout to `0` to wait forever. If your
Macs may never see an interactive login, put the work in `setupassistant` instead.

## Do I need SwiftDialog?

No. BootstrapMate checks for the dialog command inside
`/Applications/Utilities/Managed Notifications Dialog.app`, then at `/usr/local/bin/dialog`; if it is at neither the run is headless and
every dialog call becomes a no-op. The run proceeds identically either way. You can also suppress
the window with the `enableDialog` preference, `--no-dialog` or `--silent`. The title, message,
icon and screen blur come from the `dialogTitle`, `dialogMessage`, `dialogIcon` and `blurScreen`
preferences, with `--dialog-title` and `--dialog-message` overriding the first two. Skip and
baseline runs never show a window.

If `/Library/Managed Notifications/.authkey` exists, is owned by root and only root can write it,
BootstrapMate passes its contents to swiftDialog as `DIALOG_AUTH_KEY`.

## Can I put the manifest behind authentication?

Yes. A complete header value passed as `--headers` (or set as `headers` in the profile) is sent
over https to the manifest's host only; payloads on other hosts are fetched without it (use
pre-signed URLs for those). Releases up to v2026.12.09.1628 send it to every download, whatever the host; the limit to the manifest's host arrives after that (pre-release pilot-v2026.12.23.2234 and main). A 401 or 403 fails the download and the log
says the origin is private and the request carried no valid `Authorization` header. See
[Serving Manifests and Packages](Serving-Manifests-and-Packages).

## Does it clean up what it downloaded?

Only if you ask. With `retainCache` at its default of `true`, payloads stay where each item's
`file` put them, so a later run finds them already present. Set `retainCache` to `false` and a
successful run empties `/Library/Managed Bootstrap/cache`. Files outside that directory are never
removed.

## What macOS versions does it run on?

macOS 14 or later. BootstrapMate requires an Apple silicon Mac; the binary is arm64 only. The floor is the same in `Package.swift`, the bundle's
`LSMinimumSystemVersion` and the package's preinstall script, which refuses the install on an
older Mac. Nothing needs macOS 15.

## What is the settings app for?

Editing BootstrapMate's machine-level preferences, starting a run and watching it, and reading
past runs, without a terminal. It runs as the logged-in user and uses a privileged helper for the
parts that need root. Enrollment does not need it. See
[Managed Bootstrap Install App](Managed-Bootstrap-Install-App).

## See also

* [How It Works](How-It-Works)
* [Baseline Mode](Baseline-Mode)
* [Troubleshooting and Gotchas](Troubleshooting-and-Gotchas)
* [Manifest Reference](Manifest-Reference)
* [Handoff to Munki](Handoff-to-Munki)
* [Glossary](Glossary)
