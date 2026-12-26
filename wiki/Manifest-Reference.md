# Manifest Reference

The complete manifest schema. Key names are the Swift property names verbatim — the
decoder defines no key mapping — so spelling and casing must match exactly, including the
camelCase keys `skipIf`, `followRedirects`, `expectedTeamID` and `allowUnsigned`. An
unrecognised key is ignored without a warning, which is what a typo looks like from the
outside.

The same schema applies to JSON and YAML. See [Manifests](Manifests) for how the format is
chosen and [Example Manifests](Example-Manifests) for working documents. The repository's
`examples/manifest.json` and `examples/manifest.yaml` show the common fields in use.

## Top-level keys

| Key | Type | Required | Default | Summary |
|---|---|---|---|---|
| `preflight` | Array of items | No | none | Root scripts whose exit codes choose skip, baseline or provision |
| `setupassistant` | Array of items | No | none | Items run as root before a user session exists |
| `userland` | Array of items | No | none | Items run after a console user logs in |

### `preflight`

* **Type**: Array of items
* **Default**: none
* **Required**: No

The first stage. Every item whose `type` is `rootscript` runs, in order; an item of any other
type is ignored with a warning naming it. Exit `0` from a script skips the rest of the run, exit
`2` chooses baseline mode, any other positive exit moves on to the next script and then to
provisioning, and a download or launch failure fails the run. An absent or empty array, or one
with no `rootscript`, means the run provisions. See [Stages](Stages) and
[Baseline Mode](Baseline-Mode).

### `setupassistant`

* **Type**: Array of items
* **Default**: none
* **Required**: No

Items run in array order, as root, without waiting for a user session. Every item is
attempted; a failure is recorded and marks the run unsuccessful, but does not abort the
stage or prevent `userland` from running. This is also the only stage a baseline run executes.

### `userland`

* **Type**: Array of items
* **Default**: none
* **Required**: No

Items run in array order, after BootstrapMate has waited for a console user to log in, for up
to `userlandLoginTimeout` seconds. Baseline runs skip this stage. It is also the only stage
`--userscript` looks at.

## Item keys

| Key | Type | Required | Default | Summary |
|---|---|---|---|---|
| `file` | String | Yes | — | Absolute destination path on disk |
| `hash` | String | Yes | — | Lowercase hex SHA-256 of the payload |
| `url` | String | Yes | — | Download source |
| `type` | String | Yes | — | `package`, `rootscript` or `userscript` |
| `name` | String | No | value of `file` | Display name in logs, the dialog and the run summary |
| `packageid` | String | No | none | pkgutil receipt id for the already-installed check |
| `version` | String | No | none | Minimum version for the already-installed check |
| `retries` | Int or String | No | `3` | Download attempts, at most 5 |
| `retrywait` | Int or String | No | `5` | Seconds between download attempts, at most 60 |
| `followRedirects` | Bool | No | the run-wide setting | Follow (`true`) or refuse (`false`) redirects for this item |
| `skipIf` | String | No | none | Architecture on which to skip this item |
| `donotwait` | Bool | No | `false` | Scripts only: launch and continue immediately |
| `baseline` | Bool | No | `true` | `false` leaves the item out of baseline runs |
| `expectedTeamID` | String | No | config value | Required signing Team ID for this package |
| `allowUnsigned` | Bool | No | config value | Permit an untrusted signature on this package |

### `file`

* **Type**: String
* **Default**: none
* **Required**: Yes

The absolute path the payload is written to, and the path BootstrapMate then acts on: for a
`package` it is passed to `/usr/sbin/installer -pkg`, and for a script it is the executable
that gets run. Nothing derives the path for you.

The directory must be one only root can write. BootstrapMate creates it if it is missing, and
refuses to download into a directory owned by another account or writable by group or others,
logging `Refusing to download <path>: <dir> is not a root-owned directory that only root can
write`. `/Library/Managed Bootstrap/cache` is the conventional location, and the only one
`retainCache = false` empties.

The path doubles as the download cache. If a file already exists at `file`, is owned by root,
is writable by root alone and its SHA-256 matches `hash`, the download is skipped with
`Already have valid file: <path>. Skipping re-download.` A file at that path that fails the
ownership check is discarded and downloaded again. Give each item a distinct path; two items
sharing one path will collide.

### `hash`

* **Type**: String
* **Default**: none
* **Required**: Yes

Lowercase hex SHA-256 digest of the payload, computed over the exact bytes served. It is
verified after every download attempt and a mismatch is a failure, so this is the field
that must be updated whenever the payload behind `url` changes. Produce it with
`shasum -a 256 <file>`. For a `package`, it is also the key the install ledger uses in baseline
runs.

For a `package` the hash proves the bytes match the manifest; it does not prove the package
is authentic. Signature verification does that — see
[Security and Package Verification](Security-and-Package-Verification).

### `url`

* **Type**: String
* **Default**: none
* **Required**: Yes

Where the payload is downloaded from. The configured `Authorization` header, if any, is sent
with the request only over https to the manifest's own host; use a pre-signed URL for a payload on
another host. Releases up to v2026.12.09.1628 send it to every download, whatever the host; the limit to the manifest's host arrives after that (pre-release pilot-v2026.12.23.2234 and main). A non-2xx response fails the attempt and is logged with its status and the
URL; a 401 or 403 is called out as a private origin without a valid `Authorization` header.

### `type`

* **Type**: String
* **Default**: none
* **Required**: Yes

One of `package`, `rootscript`, `userscript`. Any other value logs
`Unknown item type: <type>` and fails the item. The values are case-sensitive. Behaviour
per type is on [Item Types](Item-Types).

### `name`

* **Type**: String
* **Default**: the value of `file`
* **Required**: No

Human-readable label used in log lines, as the row title in the SwiftDialog progress window,
and as the item name in `last-run.json`. Set it — the fallback is a full filesystem path, which
reads badly in all three places.

### `packageid`

* **Type**: String
* **Default**: none
* **Required**: No

A pkgutil receipt identifier, for example `com.googlecode.munki.core`. Used only for the
already-installed check on `package` items, and only when `version` is also set. On its own
it does nothing.

### `version`

* **Type**: String
* **Default**: none
* **Required**: No

The minimum acceptable installed version, paired with `packageid`. When both are present
BootstrapMate runs `pkgutil --pkg-info-plist <packageid>` and compares the receipt's
`pkg-version` against this value; if the installed version is greater than or equal, the
item is skipped as already installed and recorded as skipped.

The comparison splits both strings on `.` and compares the components as integers, padding
the shorter side with zeros. Non-numeric components are dropped by that parse, so version
strings that are not purely numeric dotted forms will not compare the way they read.

### `retries`

* **Type**: Int, or a String containing an integer
* **Default**: `3`
* **Required**: No

Total number of download attempts for this item's payload, not extra attempts after the first.
The value is kept within 1 to 5, so a larger number still means five attempts. The hash is
re-verified after each. Both `3` and `"3"` decode. Applies to downloads only — a failed
installer or a failing script is never retried. See [Retries and Timeouts](Retries-and-Timeouts).

### `retrywait`

* **Type**: Int, or a String containing an integer
* **Default**: `5`
* **Required**: No

Seconds to sleep between download attempts, kept within 0 to 60. There is no sleep after the
final attempt.

### `followRedirects`

* **Type**: Bool
* **Default**: the run-wide setting (the `followRedirects` preference or flag, on unless set off)
* **Required**: No

`false` refuses HTTP redirects for this item's download: a redirected request fails with the 3xx
status and the address it pointed to. `true` follows them even when the run-wide setting refuses
them.

### `skipIf`

* **Type**: String
* **Default**: none
* **Required**: No

Names the architecture on which this item should be skipped. The value is lowercased and
matched by substring: a value containing `arm` or `apple_silicon` skips the item on Apple
silicon, and a value containing `x86_64` or `intel` skips it on Intel. BootstrapMate is
arm64 only, so the `x86_64` and `intel` values never match on a current build. A skipped item is not
downloaded. There is no other kind of condition — no OS version, model, hostname or MDM check.
See [Conditions and Skipping](Conditions-and-Skipping).

### `donotwait`

* **Type**: Bool
* **Default**: `false`
* **Required**: No

Scripts only. When true the script is launched and BootstrapMate moves on immediately
without waiting for it to finish; the item is recorded as a success as soon as the process
launches, and the script's own exit code is never seen. Output is not captured for these
items. Has no effect on `package` items.

Because the bootstrap daemon plist sets `AbandonProcessGroup`, a `donotwait` child survives
BootstrapMate's own teardown — which is what makes it usable for handing off to Munki.

### `baseline`

* **Type**: Bool
* **Default**: `true`
* **Required**: No

Set `false` to leave a `setupassistant` item out of baseline runs; it is logged as
`(excluded from baseline)` and recorded as skipped. It has no effect on a provisioning run, and
none in `userland`, which baseline runs skip entirely. See [Baseline Mode](Baseline-Mode).

### `expectedTeamID`

* **Type**: String
* **Default**: the `expectedTeamID` value from configuration
* **Required**: No

A ten-character Apple Team ID that this package's installer signature must carry. A
mismatch always refuses the install, logging
`Refusing to install <pkg>: Team ID mismatch — found X, expected Y`; `allowUnsigned` does
not override it. Applies to `package` items only — scripts get no signature check.

### `allowUnsigned`

* **Type**: Bool
* **Default**: the `allowUnsigned` value from configuration
* **Required**: No

When true, a package whose signature is untrusted or missing is installed anyway, with the
warning `Package signature not trusted (<reason>) — proceeding because allowUnsigned is
set`. It does not bypass an `expectedTeamID` mismatch. Applies to `package` items only.

## Keys that are not part of this schema

`options`, and its `enabled` / `followRedirects` / `authorizationHeader` members, belong to
a separate legacy configuration shape that the runtime manifest loader never decodes.
Adding an `options` block to a manifest has no effect. Global authentication and redirect
settings come from the CLI flags and the preference domain instead — see
[Preferences](Preferences).

## See also

* [Manifests](Manifests)
* [Item Types](Item-Types)
* [Baseline Mode](Baseline-Mode)
* [Conditions and Skipping](Conditions-and-Skipping)
* [Retries and Timeouts](Retries-and-Timeouts)
* [Example Manifests](Example-Manifests)
