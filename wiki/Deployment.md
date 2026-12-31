# Deployment

How BootstrapMate gets onto a Mac and how it gets invoked. Read this when you are building
the enrollment package for a new fleet, or when you need to make an already-provisioned Mac
run the bootstrap again.

## The installer package

BootstrapMate ships as a single flat installer package with the identifier
`com.github.bootstrapmate`, named `BootstrapMate-<version>.pkg`. Its payload is the bootstrap
LaunchDaemon plist, `/etc/paths.d/bootstrapmate`, which adds the bundle's `Contents/MacOS` to
`PATH`, and one
non-relocatable app bundle:

```
/Applications/Utilities/Managed Bootstrap Install.app
```

The bundle holds one executable, `managedbootstrapinstall`, at `Contents/MacOS`. It runs as the
settings app, as the CLI (`--cli`) or as the privileged helper (`--helper`). The helper's launchd
plist travels inside the bundle at
`Contents/Library/LaunchDaemons/com.github.bootstrapmate.helper.plist`. BootstrapMate requires an
Apple silicon Mac; the binary is arm64 only.

The package requires macOS 14 or later. Its preinstall script compares the running macOS major
version against 14 and fails the install on an older Mac, with
`BootstrapMate requires macOS 14 or later; this Mac runs <version>.`, rather than leaving a daemon
there that cannot launch.

From the next release, each release also carries `BootstrapMate-<version>-signed.pkg`, signed and
notarized; deploy that one. Earlier releases are unsigned. To ship
under your own identity, or to deploy an earlier release, sign, notarize and staple the unsigned
package in your own pipeline — see
[Building and Signing](Building-and-Signing).

## What the postinstall does

The package's postinstall script runs as root and, in order:

1. Creates `/Library/Managed Bootstrap/logs` and `/Library/Managed Bootstrap/cache`, makes the
   whole `/Library/Managed Bootstrap` tree `root:wheel` with group and other write removed, and
   sets the three directories to `755`. It does this before the daemon can start, so the first
   run always has somewhere to log, and anything an earlier build left there becomes root-only.
2. Logs the version the CLI reports and writes `/etc/paths.d/bootstrapmate`, whose one line is
   `/Applications/Utilities/Managed Bootstrap Install.app/Contents/MacOS`. It creates no
   symlinks. It removes the ones earlier builds left —
   `/usr/local/bin/managedbootstrapinstall`, `/usr/local/bootstrapmate/managedbootstrapinstall`
   and `/usr/local/bootstrapmate/installapplications` — each only when it is a symlink into the
   app bundle, so an unrelated file at one of those paths stays. It also removes the empty
   placeholder earlier builds shipped, and `/usr/local/bootstrapmate` itself once it is empty.
3. Copies the helper's plist out of the bundle to
   `/Library/LaunchDaemons/com.github.bootstrapmate.helper.plist`, rewrites its
   `BundleProgram` key into an absolute `ProgramArguments` entry, boots out any loaded helper,
   runs `launchctl bootstrap system` on it and checks that launchd loaded it.
4. Sets `/Library/LaunchDaemons/com.github.bootstrapmate.plist` to `644 root:wheel`. If a
   BootstrapMate run is in progress, it leaves that run alone and does not reload the daemon:
   the running job finishes on the binary it started with and removes its own daemon, and the
   next policy run loads the new one. Otherwise it runs `launchctl enable`, then
   `launchctl bootout` to clear any idle job loaded under that label, then
   `launchctl bootstrap system` on the plist.
5. Removes `/Applications/Utilities/BootstrapMate.app`, the bundle name builds before the rename
   used, if it is present. This happens last, once the new CLI is in place and both daemons have
   been reloaded from the new bundle, so a Mac never has two apps or none.

The script prints everything it does, and Installer records that in `/var/log/install.log`. It
writes no log file of its own: it runs as root, and a fixed file name in a folder anyone can
write to would let a planted link choose what root appends to. Those lines are the first place
to look when a package installed but nothing happened.

The script also refuses to follow a link. The install fails if `/Library/Managed Bootstrap`, or
its `logs` or `cache` folder, is a link or not a folder, and ownership and permissions are set
on the folders and files in that tree only. The `PATH` entry is written to a new file in
`/private/etc/paths.d` and renamed into place, so a link at that name is replaced rather than
written through.

## The LaunchDaemon

The bootstrap run is driven by one daemon:

| | |
|---|---|
| Label | `com.github.bootstrapmate` |
| Plist | `/Library/LaunchDaemons/com.github.bootstrapmate.plist` |
| Program | `/Applications/Utilities/Managed Bootstrap Install.app/Contents/MacOS/managedbootstrapinstall` |
| Keys | `RunAtLoad` true, `AbandonProcessGroup` true |

`ProgramArguments` carries the executable path and passes only `--cli`, so no settings come from
the command line. There is no `KeepAlive`,
no schedule, and no `StandardOutPath` or `StandardErrorPath` — all output goes to the tool's own
log directory.

`AbandonProcessGroup` is what lets `donotwait` items keep running after the daemon boots
itself out at the end of the run.

The daemon is **one-shot**. At the end of every run except a dry run — successful, failed,
skipped or throttled — BootstrapMate deletes its own plist and runs
`launchctl bootout system/com.github.bootstrapmate`. An absent plist on a provisioned Mac is the
normal, expected state — not evidence of a failed install.

## MDM delivery

BootstrapMate is delivered like any other enrollment-time package. In vendor-neutral terms you
need two things assigned to the device at Automated Device Enrollment:

* **A bootstrap package.** Deliver the signed `.pkg` through whichever mechanism your MDM
  offers for installing a package during enrollment — an `InstallEnterpriseApplication`
  command, a "custom bootstrap package", or the equivalent pre-stage package slot. The
  postinstall loads the daemon, and `RunAtLoad` starts the run immediately.
* **A configuration profile** carrying the preference domain `com.github.bootstrapmate`. This
  is how the run learns what to install.

The daemon passes only `--cli`, so no settings come from the command line, and **the manifest URL
for a daemon-driven run must come from the profile.** Set `url` (aliases `jsonurl`, `JsonUrl`, `ConfigURL`, `ManifestURL`) in a
`com.apple.configuration.plist` payload scoped to the system, with `PreferenceDomain` set to
`com.github.bootstrapmate`. If the manifest is behind an authenticated endpoint, add `headers`
in the same payload. See [Preferences](Preferences) for the full key list and
[Serving Manifests and Packages](Serving-Manifests-and-Packages) for hosting.

If the profile has not landed by the time the daemon starts, BootstrapMate waits for it: with
no `--jsonurl` and no manifest URL it rereads managed preferences once a second for up to 300
seconds before logging `Management configuration not received within 300s` and continuing. If
no manifest URL has arrived by then the run exits 1.

`/etc/paths.d` is read only by login shells. Manifest scripts, which run with a fixed `PATH`,
and MDM extension attributes must call the CLI by its full in-app path, `/Applications/Utilities/Managed Bootstrap Install.app/Contents/MacOS/managedbootstrapinstall`.
`managedbootstrapinstall --last-run` is a ready-made one-line result for an MDM custom attribute.

## Re-running and repeating

The daemon removes itself after a run, so rebooting alone will not repeat the bootstrap. Pick
one of these.

Reinstall the package. The postinstall lays the plist back down and loads it, which starts a
fresh run:

```
sudo installer -pkg BootstrapMate-<version>.pkg -target /
```

Or invoke the CLI directly, which is the better option when you are testing a manifest. This
bypasses the profile's manifest URL:

```
sudo managedbootstrapinstall --jsonurl https://example.com/bootstrap/manifest.yaml --verbose
```

Add `--dry-run --no-dialog` to download and verify the manifest's items without installing
anything. Every flag is listed in [Command Line Reference](Command-Line-Reference).

A run invoked by hand still performs the one-shot cleanup at the end, so it deletes the
LaunchDaemon plist if one is present. Only one run happens at a time; a second invocation while
one is going exits 0 at once.

To keep in-use Macs on the published tooling, schedule a run from your MDM and have the
preflight return 2 for those Macs. The baseline throttle keeps a generous schedule from
repeating downloads; see [Baseline Mode](Baseline-Mode).

What makes a re-run cheaper rather than repeating work: a payload whose SHA-256 already matches
a root-owned file at `file` is not downloaded again, a package whose `packageid` and `version`
are both set and already satisfied by a pkgutil receipt is not reinstalled, and in a baseline
run a package in the install ledger is skipped.

## See also

* [Setup Assistant and MDM Bootstrap](Setup-Assistant-and-MDM-Bootstrap)
* [Preferences](Preferences)
* [Baseline Mode](Baseline-Mode)
* [Command Line Reference](Command-Line-Reference)
* [Handoff to Munki](Handoff-to-Munki)
* [Troubleshooting and Gotchas](Troubleshooting-and-Gotchas)
