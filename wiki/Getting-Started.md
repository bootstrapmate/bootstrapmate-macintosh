# Getting Started

This page walks one Mac through a complete first run: get the package, write a manifest
with a single item in it, host that manifest, install BootstrapMate, rehearse the run with
`--dry-run`, run it for real, and read the result. Do this on a test machine you can wipe.
Once it works by hand, [Deployment](Deployment) covers delivering the same thing through MDM.

## 1. Obtain the package

Tagged builds are published on this repository's Releases page as
`BootstrapMate-<version>.pkg`, where the version follows the `YYYY.MM.DD.HHMM` scheme.
From the next release, each release also carries `BootstrapMate-<version>-signed.pkg`, signed and notarized; deploy that one. Earlier releases are unsigned. An
unsigned package is fine for a hands-on test on a machine you control, but an MDM cannot deploy
it as-is — sign and notarize it first. See [Building and Signing](Building-and-Signing)
for the `make` targets that build, sign, notarize and staple.

BootstrapMate requires an Apple silicon Mac; the binary is arm64 only.
It also needs macOS 14 or later. The package's preinstall script refuses the install
on an older Mac.

Install it on the test Mac:

```
sudo installer -pkg BootstrapMate-2026.10.06.1846.pkg -target /
```

The package installs `/Applications/Utilities/Managed Bootstrap Install.app` and writes
`/etc/paths.d/bootstrapmate`, which puts the CLI inside it on `PATH` in a new Terminal window.
It creates no symlinks. The postinstall script also loads
`/Library/LaunchDaemons/com.github.bootstrapmate.plist`, which starts a run immediately,
passing only `--cli`, so no settings come from the command line. With no manifest URL configured yet that run waits up to 300 seconds for a
management profile, logs `Management configuration not received within 300s`, then exits 1 and
removes its daemon. That is expected here; the rest of this page runs the CLI directly. The
postinstall's own record is at `/tmp/bootstrapmate-postinstall.log`.

Confirm the installed build:

```
managedbootstrapinstall --version
```

## 2. Author a minimal manifest

A manifest is a JSON or YAML document with up to three top-level arrays — `preflight`,
`setupassistant` and `userland`. All three are optional. Start with one package in
`setupassistant`.

Every item needs `file` (the absolute path the download is written to), `url`, `hash` (a
lowercase hex SHA-256 of the file at that URL) and `type`. Compute the hash from the exact
file you are going to host:

```
shasum -a 256 munkitools-6.0.0.pkg
```

Save this as `bootstrap.json`, substituting your own URL and the digest you just computed:

```json
{
  "setupassistant": [
    {
      "name": "Munki Tools",
      "file": "/Library/Managed Bootstrap/cache/munkitools.pkg",
      "url": "https://example.com/bootstrap/packages/munkitools-6.0.0.pkg",
      "hash": "0000000000000000000000000000000000000000000000000000000000000000",
      "type": "package",
      "packageid": "com.googlecode.munki.core",
      "version": "6.0.0"
    }
  ]
}
```

`/Library/Managed Bootstrap/cache` is the default download location and is already root-owned.
Any other directory works as long as only root can write to it; BootstrapMate refuses to
download into a directory another account can write.

`packageid` and `version` are optional, but supplying both makes the run idempotent: if
`pkgutil` reports that receipt at that version or newer, the item is skipped instead of
reinstalled. Item keys are matched against the Swift property names exactly, so the
camelCase spellings (`skipIf`, `followRedirects`, `expectedTeamID`) are the only ones
that decode. The full list is in the [Manifest Reference](Manifest-Reference).

## 3. Host the manifest and the package

Put `bootstrap.json` and the `.pkg` on any HTTPS host the Mac can reach — a web server, a
bucket, a CDN. The format is chosen by the URL's path extension: `.yaml` or `.yml` is
parsed as YAML, `.json` as JSON, and anything else is tried as JSON then as YAML. Query
parameters do not interfere with that detection.

If the host needs authentication, pass a complete header value with `--headers` (for
example `Basic ...`). It is sent over https to the manifest's host only; payloads on other hosts are fetched without it (use pre-signed URLs for those).
Releases up to v2026.12.09.1628 send it to every download, whatever the host; the limit to the manifest's host arrives after that (pre-release pilot-v2026.12.23.2234 and main). A non-2xx
response fails the download and the log names the status and the URL. See
[Serving Manifests and Packages](Serving-Manifests-and-Packages).

## 4. Rehearse with a dry run

`--dry-run` downloads every item and checks its hash, and checks every package's signature,
but installs nothing, runs no script and leaves the Mac unchanged. A broken URL, a stale hash
or an untrusted package fails the rehearsal just as it would fail a real run. `--no-dialog`
keeps the run headless, and `--verbose` adds the effective configuration and the debug lines
to the console.

```
sudo managedbootstrapinstall --jsonurl https://example.com/bootstrap/bootstrap.json --verbose --no-dialog --dry-run
```

Items are logged as `[Dry Run] Would install` or `[Dry Run] Would run`. A dry run never runs
the preflight, so it always rehearses the full provisioning path.

## 5. Run it for real

```
sudo managedbootstrapinstall --jsonurl https://example.com/bootstrap/bootstrap.json --verbose --no-dialog
```

The CLI must run as root: it writes to `/Library`, calls `/usr/sbin/installer` and manages
its own LaunchDaemon. Packages are signature-checked with `pkgutil --check-signature`
before `installer` runs; an untrusted or unsigned package is refused unless you set
`allowUnsigned`. See
[Security and Package Verification](Security-and-Package-Verification).

## 6. Confirm the result

The quickest answer is the last-run summary, one line:

```
managedbootstrapinstall --last-run
```

It prints something like this, and `no run recorded` when there has been no run:

```
2026-10-04T19:15Z provisioning completed v2026.10.06.1846 installed=1 skipped=0 failed=0
```

For detail, each run gets its own session directory under `/Library/Managed Bootstrap/logs/`,
named `YYYY-MM-DD/HHMMSS/` for the time it started. Inside it, `bootstrap.log` is the human
log and `events.jsonl` and `session.json` are the same run in machine-readable form. Find the
newest one:

```
ls -d /Library/Managed\ Bootstrap/logs/*/*/ | sort | tail -1
```

Open `bootstrap.log` in it. A run opens with `=== BootstrapMate Session Started ===` and a
header block (version, PID, user, machine, OS, architecture, command line), then
`BootstrapMate v<version> started`, then the per-stage and per-item lines, and closes with
`=== BootstrapMate Session Ended === (Duration: N.Ns)`. Lines are stamped and levelled:

```
[2026-10-04 12:15:14] INFO  Network is available
[2026-10-04 12:15:20] ERROR Failed to download Munki Tools
```

To see just the failures:

```
grep -E '\] ERROR ' "/Library/Managed Bootstrap/logs/2026-10-04/121514/bootstrap.log"
```

Or ask the run itself how it ended:

```
/usr/bin/plutil -extract status raw -- "/Library/Managed Bootstrap/logs/2026-10-04/121514/session.json"
```

`completed` means the run logged no errors; `partial_failure` means it logged at least one;
`failed` means the manifest could not be loaded or the preflight failed.

The same run is also visible in the unified log:

```
log show --predicate 'subsystem == "com.github.bootstrapmate"' --last 1h
```

[Logging and Reporting](Logging-and-Reporting) has the full picture, including the per-phase
`status.json`.

## 7. Run it again

At the end of every run except a dry run — success, failure, or a preflight that decided to
skip — BootstrapMate deletes `/Library/LaunchDaemons/com.github.bootstrapmate.plist` and boots
the job out. The daemon is one-shot. An absent plist is normal after a completed run, not a
fault. To trigger another daemon-driven run, reinstall the package. Running the CLI by hand, as
above, is unaffected.

## Next steps

Once the single item works, add a `preflight` rootscript that decides between skip, baseline
and provision (see [Baseline Mode](Baseline-Mode)), add the rest of your `setupassistant`
items, and configure the manifest URL by profile so the LaunchDaemon can run unattended — the
daemon passes only `--cli`, so no settings come from the command line and everything it needs must come from the
`com.github.bootstrapmate` [Preferences](Preferences) domain.

## See also

* [How It Works](How-It-Works)
* [Manifest Reference](Manifest-Reference)
* [Deployment](Deployment)
* [Troubleshooting and Gotchas](Troubleshooting-and-Gotchas)
* [Example Manifests](Example-Manifests)
