# How It Works

This page is the order of events in a single BootstrapMate run, with the trigger and the
security context of each step. Read it when a run did something you did not expect and you
need to know which step you are looking at in the log.

Everything below happens in **one process, running as root**, from start to exit. The only
other processes are the ones it starts: `installer`, your scripts (`userscript` items run as
the console user through `launchctl asuser` and `sudo -u`), and SwiftDialog.

## 1. Invocation

Three things start the CLI. The package's postinstall boots out and then loads
`/Library/LaunchDaemons/com.github.bootstrapmate.plist`, whose `RunAtLoad` starts a run
immediately as root — this is the Setup Assistant path, and the daemon passes only
`--cli`, so no settings come from the command line and the configuration must already be in the `com.github.bootstrapmate`
managed-preferences domain. An administrator can run the binary by hand with flags. The
settings app can start one through the root XPC helper, and always adds `--verbose`.

`--last-run` is answered before anything else: the CLI prints the one-line summary of
`/Library/Managed Bootstrap/last-run.json` and exits 0 without starting a session.

## 2. Startup, locking and logging

The CLI makes sure `/Library/Managed Bootstrap`, its `logs` and its `cache` directories exist
and are `root:wheel` and writable by root alone, repairing ownership and mode where it can.
A directory it cannot secure is reported on stderr as
`bootstrapmate: <dir> is missing, not a directory, or writable by an account other than root`.

It then takes the run lock at `/Library/Managed Bootstrap/.run.lock`. If another run holds
it, the CLI writes `bootstrapmate: another run is in progress; exiting` to stderr and exits 0.

With the lock held, a previous run left at `running` in `last-run.json` — one that crashed,
was killed outright or lost its Mac to a restart — is marked `interrupted` there and in its own
`session.json`, and an unfinished baseline record is marked interrupted too.

The logger applies retention — removing day directories older than 30 days, capping the
surviving session directories at the newest 100, and deleting any loose `.log` at the logs
root older than 30 days — creates this run's session directory `YYYY-MM-DD/HHMMSS/` and opens
`bootstrap.log` and `events.jsonl` inside it, and writes the session header. A SIGTERM handler
is installed: it closes SwiftDialog, closes the session as `interrupted`, marks a running
baseline interrupted, and exits 1. That is the path for the app's Stop button, a shutdown or
a `launchctl bootout`.

## 3. Waiting for the machine to be ready

Three waits follow, in this order, and none of them is fatal:

* **Network.** An `NWPathMonitor` waits for a satisfied path, for `--network-timeout` seconds
  if that was passed, otherwise the `networkTimeout` preference (default 120). On timeout it
  does one synchronous DNS resolution of `apple.com` as a last check, then logs either
  `Network is available` or `Network check timed out - proceeding anyway` and continues
  either way.
* **Data volume.** If `/Library/Managed Bootstrap` is not writable — which happens early
  in Setup Assistant — it polls `/Library` once a second for up to 30 seconds before
  proceeding regardless.
* **Management profile.** Only when no `--jsonurl` was passed and no manifest URL is
  configured yet, it rereads managed preferences once a second for up to 300 seconds,
  logging progress every 30. On expiry it logs
  `Management configuration not received within 300s` and continues, which then produces
  `No manifest URL configured…` and exit 1.

## 4. Configuration and manifest fetch

CLI arguments are applied over the managed preferences, which are applied over the
built-in defaults; with `--verbose` the effective configuration is printed under
`Current Configuration:`. See [Preferences](Preferences) for the precedence rules, including
the two boolean flags that always override their preference. The authorization header, if
configured, is sent over https to the manifest's host only; payloads on other hosts are fetched
without it (use pre-signed URLs for those). Releases up to v2026.12.09.1628 send it to every download, whatever the host; the limit to the manifest's host arrives after that (pre-release pilot-v2026.12.23.2234 and main).

The manifest is then downloaded, with caching disabled and a 60-second ceiling, and decoded —
YAML for a `.yaml`/`.yml` path, JSON for `.json`, and JSON-then-YAML for anything else. A
non-2xx response, a refused redirect, or a decode failure ends the run with exit 1 before any
stage begins, and the session closes as `failed`. Outside a dry run the LaunchDaemon is
still removed.

If `--userscript` was passed, the run short-circuits here: only `userland` items of type
`userscript` run, each as the console user, and the process exits 0 if they all succeeded
and 1 otherwise. The preflight does not run.

## 5. Preflight and the run mode

Stages always run in the order `preflight` → `setupassistant` → `userland`, and items run in
the order you wrote them.

**Preflight** runs every item of type `rootscript` in the array, in order; an item of any other
type is ignored with a warning naming it. Each script's exit code is read:

| Exit code | Decision |
|---|---|
| `0` | **Skip.** The run type becomes `skip`, the run ends and the LaunchDaemon removes itself. |
| `2` | **Baseline.** The baseline throttle decides whether this baseline goes ahead. |
| Any other positive | **Provision.** The next preflight script runs; after the last one the full bootstrap follows. |
| Negative (download or launch failure) | **Failed.** Both remaining stages are skipped and the run ends as `failed`. |

With no preflight array, or an empty one, the run provisions and no preflight status is
recorded; an array with no `rootscript` in it is recorded as `Skipped` and the run provisions. Every script runs with `BOOTSTRAPMATE_BASELINE_EXIT_CODE=2` in its environment.

When the preflight chooses baseline, the throttle reads `/Library/Managed Bootstrap/baseline.json`.
If the last baseline was too recent, the run logs
`Baseline throttle: skipping this baseline: <reason>`, ends as `skip` and removes its daemon,
having downloaded no items. Otherwise a `running` baseline record is written before any item
runs. See [Baseline Mode](Baseline-Mode).

## 6. Setup Assistant stage

The SwiftDialog window opens only now, and only when the run is provisioning, the dialog is
enabled, and SwiftDialog is installed (inside `Managed Notifications Dialog.app`, or at
`/usr/local/bin/dialog`). Skip and baseline runs never show one.

**Setup Assistant** runs every item in `setupassistant`; in baseline mode, items carrying
`"baseline": false` are left out and logged as excluded. A failing item is recorded and the loop
continues — a bad package must not strand provisioning — but the run is marked unsuccessful.

## 7. Userland stage

Baseline runs skip this stage. Otherwise, when there are `userland` items, it first sets its
status to Starting, then polls every two seconds for a console user that is not `loginwindow`,
`_mbsetupuser`, `root` and does not begin with an underscore. The wait is bounded by
`userlandLoginTimeout` (default 3600 seconds; `0` waits forever). If it expires, the stage is
recorded as `Skipped`, every userland item is recorded as skipped, and the run is marked
unsuccessful. Once a user appears, the items run.

`userscript` items run as that user: `launchctl asuser <uid> /usr/bin/sudo -u <user> <file>`.
`rootscript` and `package` items in this stage still run as root.

## 8. Per-item work

For each item, in order: the `skipIf` architecture test can skip it outright. A `package` with
both `packageid` and `version` is skipped if `pkgutil` already reports that receipt at that
version or newer. In a baseline run, a package whose hash is already in the install ledger is
skipped too, unless its receipt shows an older version than the manifest names.

Otherwise the file is downloaded to the absolute path in `file`. A file already there is used
only if it is root-owned, writable by root alone and matches `hash`; any other file at that path
is discarded. Each download has a 120-second ceiling and is retried up to `retries` attempts in
total (default 3, at most 5) with `retrywait` seconds between attempts (default 5, at most 60),
rechecking the SHA-256 each time. A non-2xx response fails the attempt and logs the status and
URL. Downloads are read into memory and written straight to `file`, because the system temp
directory is read-only during Setup Assistant.

A `package` then has its signature checked with `pkgutil --check-signature` before `installer`
runs; it is refused if untrusted (unless `allowUnsigned`) or if its Team ID does not match
`expectedTeamID` (which nothing overrides). A successful install records the file's hash in the
ledger. Scripts get no signature check — only the hash. A script with `donotwait` is launched
and recorded as a success immediately.

There is **no retry** on an installer failure or a script failure; retries apply to downloads
only.

## 9. Status, dialog and reporting

Throughout the run, per-phase status (stage, start and completion time, exit code, last
error, run id) is written to `/Library/Managed Bootstrap/status.json` and to
`/Library/Preferences/com.github.bootstrapmate.plist`, and each item's state is pushed to the
on-screen list when the dialog is open.

At the end the dialog closes. A baseline run records its outcome in `baseline.json`
(`completed` or `partial_failure`); a provisioning run deletes that file. Then — only if a
reporting URL is configured — a single JSON run summary is POSTed, with a 15-second request
timeout. A reporting failure is logged and never fails the run. A successful run overwrites the
status plist with just `LastRunVersion`, `LastUpdated` and `Architecture` before the summary is
built, so a successful run reports an empty `phases` block. When `retainCache` is `false`, a
successful run empties `/Library/Managed Bootstrap/cache`.

## 10. Cleanup and exit

The session is closed — `completed`, `partial_failure` if any `ERROR` line was logged, or
`failed` if the preflight failed — and `last-run.json` is rewritten. If `--reboot` (or the
`reboot` preference, see [Preferences](Preferences)) is set, the run succeeded and it was not a
baseline, BootstrapMate then waits five seconds and runs `/sbin/shutdown -r now`, which does not wait
for apps in a logged-in session to quit. Releases up to pilot-v2026.12.23.2234 ask System Events to restart instead, which
does nothing with nobody logged in. Cleanup then deletes
`/Library/LaunchDaemons/com.github.bootstrapmate.plist` and runs
`launchctl bootout system/com.github.bootstrapmate`, falling back to `launchctl remove` if that
fails. This happens at the end of every run except a dry run — success, failure, preflight
skip or throttled baseline. Downloaded payloads stay where each item's `file` put them unless
`retainCache` is off.

The process exits 0 if every stage succeeded, or if the run was skipped; 1 if the manifest could
not be loaded, no manifest URL was configured, a stage failed, the userland login wait expired,
or SIGTERM was received.

## Dry runs

`--dry-run` follows the same path with three differences: the preflight script is downloaded and
hash-checked but not run, so a dry run always rehearses the provisioning path; packages are
downloaded, hash-checked and signature-checked but not installed, and scripts are not run; and
the run does not record to the ledger or baseline file, mark the Mac complete, report, reboot or
remove its LaunchDaemon. The session's run type is `dry-run`.

## What carries over between runs

There is no resume inside a run: every invocation starts from the top with a fresh run id. What
makes a repeat run cheaper is on disk — a payload already present with a matching hash is not
downloaded again, a satisfied `pkgutil` receipt skips a reinstall, and in a baseline run the
install ledger skips a package BootstrapMate already installed. Because the daemon deletes itself
during cleanup, a second unattended run happens only when something starts one: reinstalling the
package, or your MDM's own schedule.

## See also

* [Stages](Stages)
* [Baseline Mode](Baseline-Mode)
* [Item Types](Item-Types)
* [Retries and Timeouts](Retries-and-Timeouts)
* [Logging and Reporting](Logging-and-Reporting)
* [Troubleshooting and Gotchas](Troubleshooting-and-Gotchas)
