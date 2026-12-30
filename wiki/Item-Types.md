# Item Types

Every item in a manifest carries a `type`, and the type decides what BootstrapMate does
with the downloaded payload. There are three: `package`, `rootscript` and `userscript`.
This page covers what each does, which fields matter for it, how success is judged, and the
traps in each.

The values are matched exactly and are case-sensitive. Anything else logs
`Unknown item type: <type>`, shows "Unknown type" in the dialog, and fails the item.

## Which fields apply to which type

| Field | `package` | `rootscript` | `userscript` |
|---|---|---|---|
| `file`, `hash`, `url`, `type` | Yes | Yes | Yes |
| `name` | Yes | Yes | Yes |
| `retries`, `retrywait`, `followRedirects` | Yes | Yes | Yes |
| `skipIf` | Yes | Yes | Yes |
| `baseline` | Yes | Yes | No effect (baseline skips `userland`) |
| `packageid`, `version` | Yes | No effect | No effect |
| `expectedTeamID`, `allowUnsigned` | Yes | No effect | No effect |
| `donotwait` | No effect | Yes | Yes |

## `package`

An Apple installer package, installed at the system root.

The sequence is: check whether it is already installed, download, verify the signature,
install. The already-installed check only happens when **both** `packageid` and `version`
are set — BootstrapMate reads `pkgutil --pkg-info-plist <packageid>` and skips the item if
the receipt's version is greater than or equal to `version`. A skip here is recorded as
skipped and shown in the dialog as already installed. In a baseline run, a package whose hash
is already in the install ledger is skipped the same way; see [Baseline Mode](Baseline-Mode).

Installation is `/usr/sbin/installer -pkg <file> -target /`. **Success is `installer`
exiting 0** — nothing else is checked. A package that installs cleanly but does nothing
useful is a success as far as BootstrapMate is concerned. A successful install adds the
file's hash to `/Library/Managed Bootstrap/installed.json`.

Before `installer` runs, the package's signature is checked with
`pkgutil --check-signature`. An untrusted or missing signature refuses the install unless
`allowUnsigned` is set, and an `expectedTeamID` mismatch refuses it unconditionally. See
[Security and Package Verification](Security-and-Package-Verification).

Gotchas:

* `-target /` is the only target. There is no way to install to a volume or a custom
  location, and `file` is the download destination, not an install destination.
* Distribution packages that would normally prompt, require a choices file, or refuse
  headless install will fail here, because there is no interactive installer.
* `donotwait` does nothing for packages. Every package install is waited on, with no
  timeout.
* Downloads are read fully into memory before being written to `file`, so a very large
  package is fully resident in RAM during the transfer.

## `rootscript`

An executable file run as root.

BootstrapMate downloads it, sets its permissions to `0755`, and runs it directly — the file
at `file` is the executable, so it needs a working shebang. There is no interpreter
argument and no way to pass arguments to the script. The environment inherits the daemon's,
with `PATH` set to `/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin` followed by the directories
listed in `/etc/paths.d`, and `BOOTSTRAPMATE_BASELINE_EXIT_CODE` set to `2`, and the working
directory is set to the script's own directory.

The `/etc/paths.d` directories are the ones a login shell gets from `path_helper`: the files are
read in name order, one directory per line. A script can therefore call a tool that puts itself
on `PATH` that way, such as `managedbootstrapinstall`, by its bare name. Because the script runs
as root, a file there is read only when it is a regular file, not a symlink, owned by root and
writable by root alone, and a directory is added only when it exists, is owned by root and is
writable by root alone. Relative paths, blank lines and repeats are skipped, and the added
directories always come after the five system ones.

**Success is exit code 0.** Any non-zero exit fails the item. Standard output is logged at
INFO and standard error at WARN unless the line states its own level (such as `ERROR` or `INFO`), which is
kept, each line prefixed `[OUTPUT] <file name>: ` (the last path component of `file`), which is
how you find out what a script actually did.

Scripts are **not** signature-checked. The SHA-256 `hash` is the only integrity control on
a script, which makes the manifest's own transport the thing you have to trust.

`rootscript` is also the only type `preflight` runs, and there its exit code means something
different — see [Stages](Stages). A `rootscript` in `userland` still runs as root.

## `userscript`

A script for per-user work, run in the `userland` stage **as the logged-in console user**.

BootstrapMate downloads it, sets it to `0755`, and runs it with
`launchctl asuser <uid> /usr/bin/sudo -u <user> <file>`. `launchctl asuser` puts the process in
the user's GUI bootstrap namespace, and `sudo -u` drops privileges to the user, so the script
gets that user's identity, home directory and defaults domain. The working directory is the
script's own directory, and `PATH` is set as for `rootscript`.

If there is no console user to run as, the item fails with `No console user` rather than falling
back to root. In a normal provisioning run that cannot happen, because `userland` only starts
once a user is logged in.

Success and output handling are the same as `rootscript`: exit 0 is success, output is captured
to the log with the `[OUTPUT]` prefix.

`--userscript` runs only the `userland` items of this type, each as the console user, and
nothing else.

## `donotwait` on either script type

With `donotwait: true` the script is launched and BootstrapMate continues immediately. The
item is marked successful the moment the process starts; its exit code is never read, and
its output is **not** captured to the log — a fire-and-forget script that fails leaves no
trace in the run.

This is the mechanism behind the handoff: because the daemon plist sets
`AbandonProcessGroup`, a `donotwait` child keeps running after BootstrapMate exits and its
LaunchDaemon is booted out. See [Handoff to Munki](Handoff-to-Munki).

## See also

* [Manifest Reference](Manifest-Reference)
* [Stages](Stages)
* [Retries and Timeouts](Retries-and-Timeouts)
* [Security and Package Verification](Security-and-Package-Verification)
* [Troubleshooting and Gotchas](Troubleshooting-and-Gotchas)
