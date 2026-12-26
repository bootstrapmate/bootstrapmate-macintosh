# Conditions and Skipping

BootstrapMate has one conditional manifest key, `skipIf`, and it gates on processor
architecture and nothing else. This page covers what it accepts, the other ways an item or a
whole run is passed over, and how each is reported.

## What can be conditional

`skipIf` is the only per-item condition in the schema. There is no OS-version check, no model
check, no hostname or site check, no dependency between items, and no `required` flag. Items in
a stage always run in array order and each is attempted independently.

The other ways work is passed over are not conditions you write on an item:

* A `package` whose `packageid` and `version` show a new-enough receipt is skipped as
  already installed.
* In a baseline run, a `package` whose hash is in the install ledger is skipped, and a
  `setupassistant` item with `"baseline": false` is left out. See [Baseline Mode](Baseline-Mode).
* Any item whose payload already exists at `file`, root-owned and with a matching `hash`, skips
  only the *download*, then still installs or runs.
* A `preflight` script exiting 0 skips both remaining stages; exiting 2 skips `userland`. See
  [Stages](Stages).
* An expired `userlandLoginTimeout` skips every `userland` item.

## How `skipIf` is evaluated

The value is lowercased and matched by substring against two groups:

| Value contains | Item is skipped on |
|---|---|
| `arm` or `apple_silicon` | Apple silicon (`arm64`) |
| `x86_64` or `intel` | Intel (`x86_64`) |

BootstrapMate requires an Apple silicon Mac; the binary is arm64 only. On a current build
the `x86_64` and `intel` values therefore never match, so an item carrying one runs.

The key names the architecture to **skip on**, not the architecture to run on. So
`"skipIf": "arm64"` means "not on Apple silicon", and expressing "only on Apple silicon"
means excluding Intel:

```json
{
  "file": "/Library/Managed Bootstrap/cache/rosetta-setup.sh",
  "hash": "0000000000000000000000000000000000000000000000000000000000000000",
  "url": "https://example.com/bootstrap/scripts/rosetta-setup.sh",
  "name": "Apple Silicon Only",
  "type": "rootscript",
  "skipIf": "x86_64"
}
```

Matching is by substring, so `arm64`, `arm`, `apple_silicon` are equivalent, as are
`x86_64` and `intel`. A value matching neither group — `"universal"`, `"none"`, an empty
string, a typo — matches nothing and the item runs everywhere. There is no error for an
unrecognised value.

The same rule is applied by the stage loop and by the downloader, so a skipped item is never
downloaded, and an item on the architecture it is meant for is downloaded and run normally.
`skipIf` works in `preflight` too: a preflight script skipped by it is passed over and the next
one runs.

## How a skip is reported

A skipped item is neither a success nor a failure. The stage loop moves to the next item,
and the stage can still finish `Completed`.

In the log:

```
[SKIPPED] Munki Admin Tools (architecture: arm64)
```

In the SwiftDialog window the item's row shows "Not for this architecture". An
already-installed package shows "Already installed" instead. Skipped items still
count towards the dialog's total item count, so the progress bar reflects a total that
includes work that was never attempted.

Every skipped `setupassistant` or `userland` item is recorded with `"result": "skipped"` in
`/Library/Managed Bootstrap/last-run.json`, and counted in the `skipped=` field of
`managedbootstrapinstall --last-run`; a preflight script passed over by `skipIf` is logged but not
recorded there. The reporting POST is per phase, not per item. See
[Logging and Reporting](Logging-and-Reporting).

## See also

* [Manifest Reference](Manifest-Reference)
* [Item Types](Item-Types)
* [Stages](Stages)
* [Baseline Mode](Baseline-Mode)
* [Example Manifests](Example-Manifests)
