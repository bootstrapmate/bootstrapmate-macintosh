# Stages

A manifest is divided into three stages — `preflight`, `setupassistant` and `userland` —
and BootstrapMate always runs them in that order within a single process. This page
explains what each stage is for, what it can assume about the machine, and what happens
when one is missing.

The stage names come from InstallApplications and mean the same things here.

## The order is fixed

One run, one process, three stages, in the order the schema lists them. There is no way to
reorder them, run one on its own from the manifest, or interleave items across them. Within
a stage, items run sequentially in array order.

There is no resume inside a run. Every invocation starts from the top with a new run id. What
carries over between runs is on disk: a payload already present at its `file` path with a
matching hash is not re-downloaded, a package whose receipt already satisfies `packageid` plus
`version` is not reinstalled, and in a baseline run a package already in the install ledger is
skipped.

## preflight

Runs first, as root, before anything is installed. Its job is to answer one question: what
does this machine need — nothing, a baseline refresh, or full provisioning?

Every item with `type: rootscript` runs, in array order. Any other item in `preflight` is
ignored with a warning: `Ignoring preflight item <name>: preflight supports rootscript only`.
Each script's exit code drives the run:

* **Exit 0** — skip. The machine needs nothing. BootstrapMate skips both remaining stages,
  marks preflight `Completed`, records the run type as `skip`, tears down its LaunchDaemon and
  exits 0. No dialog is shown.
* **Exit 2** — baseline. The machine is already provisioned and in use. If the baseline
  throttle allows it, `setupassistant` items run with no dialog, `userland` is skipped and there
  is no reboot. See [Baseline Mode](Baseline-Mode).
* **Any other positive exit** — continue. Logged as
  `Preflight script exited N - continuing with bootstrap`; the next preflight script runs, and
  after the last one the full bootstrap follows.
* **Execution failure** — the script could not be downloaded or launched (a negative code). The
  stage is marked `Failed`, **`setupassistant` and `userland` are both skipped**, and the run
  ends as `failed` with exit 1.

Note the inversion against normal shell convention: 0 means "stop", non-zero means "go on".
A preflight script that ends with a successful command it did not intend as a verdict will
silently cancel every provisioning run on the fleet.

If `preflight` is absent or empty, the run provisions and no preflight status is recorded. If it
contains no `rootscript`, the stage is recorded as `Skipped` and the run provisions. That is the normal case for a simple manifest.

Every root script runs with `BOOTSTRAPMATE_BASELINE_EXIT_CODE=2` in its environment. A preflight
that may be run by a build without baseline mode checks for that variable before returning 2,
because such a build treats 2 as provision.

Keep the script small and self-contained: it runs before your management tooling exists.
The example script shipped in the repo, `examples/preflight.sh`, reads
`/Library/Preferences/com.github.bootstrapmate.plist` and Munki's `ClientIdentifier`, honours
and removes the force-run file `/Library/Managed Bootstrap/.bootstrapmate-force-run`, logs to
`/var/log/bootstrapmate/preflight.log`, and exits 0 for a Mac on a production manifest or 1
otherwise. It documents exit 2 but never returns it; add that branch yourself to use baseline
mode.

## setupassistant

Runs as root, in the LaunchDaemon context, with no user session and often with Setup
Assistant still on screen. This is where the bulk of provisioning belongs: management
agents, security tooling, configuration scripts — anything that must be in place before the
first user reaches the desktop.

Every item in the array is attempted. An item failure is recorded and makes the overall run
unsuccessful, but it does not abort the stage and it does not prevent `userland` from
running: one failed package must not be able to strand provisioning.

In a baseline run, this is the only stage that runs, and items with `"baseline": false` are left
out.

What this stage cannot assume: no console user, no user defaults to write into, no
`~/Library`, no Finder or Dock to talk to. The data volume may still be settling — the CLI
waits up to 30 seconds for `/Library` to become writable before it starts. Anything needing
a logged-in user goes in `userland`.

If `setupassistant` is absent or empty it is not run, and no status is recorded for it.

## userland

Runs after `setupassistant` on a provisioning run, and only once a real console user is logged
in. BootstrapMate polls every two seconds for a console user that is not `loginwindow`,
`_mbsetupuser`, `root`, and does not begin with `_`.

The wait is bounded by the `userlandLoginTimeout` preference, 3600 seconds by default. A Mac
nobody logs into — a spare, a lab machine imaged ahead of term — gives up after that: the stage
is recorded as `Skipped`, each userland item is recorded as skipped, and the run ends
unsuccessful but still reports and removes its LaunchDaemon. Set `userlandLoginTimeout` to `0`
to wait forever.

Items then run in array order, each recorded as success or failure. As in `setupassistant`, a
failure does not stop the remaining items.

`userscript` items run **as the logged-in user**, through
`launchctl asuser <uid> /usr/bin/sudo -u <user> <file>`, so they get the user's home, defaults
domain and GUI session. `rootscript` and `package` items in this stage still run as root. See
[Item Types](Item-Types).

Use `userland` for per-user configuration and for the handoff: a `donotwait` script that starts
the ongoing config-management run survives BootstrapMate's teardown. See
[Handoff to Munki](Handoff-to-Munki).

## Mapping to Windows

The macOS and Windows tools use the same three stage names in the same order, so a manifest
reads the same on either side. Where they differ is the platform mechanics behind
`setupassistant`: on macOS that stage runs from a root LaunchDaemon while Setup Assistant
is up, and on Windows the equivalent moment is the Autopilot Enrollment Status Page (ESP)
device phase, which runs before the user's Out-Of-Box Experience (OOBE) completes.
`userland` corresponds to the ESP user phase. `preflight` means the same thing on both.

For the Windows detail, see
https://github.com/bootstrapmate/bootstrapmate-windows/wiki/Stages.

## See also

* [Manifest Reference](Manifest-Reference)
* [Baseline Mode](Baseline-Mode)
* [Item Types](Item-Types)
* [How It Works](How-It-Works)
* [Setup Assistant and MDM Bootstrap](Setup-Assistant-and-MDM-Bootstrap)
* [Handoff to Munki](Handoff-to-Munki)
