# Preferences

BootstrapMate reads its configuration from a single managed-preferences domain,
`com.github.bootstrapmate`, normally delivered as a configuration profile. This page lists
every key the tool reads, what it does, and the cases where the command line overrides a
profile value without being asked to. Use it when you are writing the profile that drives a
provisioning run, or when a profile setting appears to have been ignored.

## Precedence

Configuration is resolved in this order, highest first:

1. **Command-line flags** — see [Command Line Reference](Command-Line-Reference).
2. **Managed preferences** in the `com.github.bootstrapmate` domain.
3. **Built-in defaults** — the values in the Default column below.

String and integer options are overridden by the command line only when the flag was actually
supplied. So are `followRedirects` (from `--follow-redirects` / `--no-follow-redirects`),
`verifyPackageSignatures` (from `--no-verify-signature`) and `allowUnsigned` (from
`--allow-unsigned`).

`dryRun`, `reboot`, `silentMode`, `userscriptOnly` and `verboseMode` are overridden only when their
flag is given, in either form: `--dry-run` / `--no-dry-run`, `--reboot` / `--no-reboot`, `--silent`
/ `--no-silent`, `--userscript` / `--no-userscript`, `--verbose` / `--no-verbose`. Releases up to pilot-v2026.12.23.2234
override all five on every run, and have no `--no-` form of `--userscript` or `--verbose`.

A settings app run with nothing unsaved passes only `--verbose`. With unsaved edits it passes them
as flags after an administrator prompt.

Per-item manifest fields override the global configuration for `followRedirects`,
`expectedTeamID` and `allowUnsigned`. See [Manifest Reference](Manifest-Reference).

## Where preferences are read from

The domain is read with `CFPreferencesCopyAppValue`, which sees profile-delivered values and
anything written to `/Library/Preferences/com.github.bootstrapmate.plist`. That second file is
also where each run writes its status, replacing the whole file, so a value saved there does not
survive a run; use a profile. These plists are also
read directly as a fallback:

```
/Library/Managed Preferences/com.github.bootstrapmate.plist
/Library/Managed Preferences/<username>/com.github.bootstrapmate.plist
```

The direct-plist fallback reads only `url`/`jsonurl`/`JsonUrl`, `headers`/`Headers` and
`followRedirects`. Every other key below is read through the preferences domain.

There is no configuration file and no environment variable that BootstrapMate reads at
runtime.

To confirm what a Mac has actually received from a profile:

```
defaults read /Library/Managed\ Preferences/com.github.bootstrapmate
```

## Key summary

| Key | Type | Default | Summary |
|---|---|---|---|
| `url` | String | none | Manifest URL; required unless `--jsonurl` is passed |
| `headers` | String | none | `Authorization` header value sent to the manifest's host |
| `followRedirects` | Bool | `true` | Follow HTTP redirects |
| `networkTimeout` | Int | `120` | Seconds to wait for a network connection |
| `enableDialog` | Bool | `true` | Show the SwiftDialog window on a provisioning run |
| `dialogTitle` | String | `Setting up your Mac` | Dialog title |
| `dialogMessage` | String | `Please wait while we configure your device...` | Dialog message |
| `dialogIcon` | String | `SF=gearshape.2.fill` | Dialog icon |
| `blurScreen` | Bool | `false` | Blur the screen behind the dialog |
| `retainCache` | Bool | `true` | Keep downloaded payloads after a successful run |
| `userlandLoginTimeout` | Int | `3600` | Seconds to wait for a user before skipping userland |
| `baselineMinIntervalHours` | Int | `144` | Minimum hours between baseline runs |
| `forceRunFile` | String | `/Library/Managed Bootstrap/.bootstrapmate-force-run` | A file that exempts the next baseline from the throttle |
| `reportingUrl` | String | none | Endpoint to POST the run summary to |
| `reportingHeader` | String | none | `Authorization` header for the reporting POST |
| `verifyPackageSignatures` | Bool | `true` | Verify installer package signatures |
| `expectedTeamID` | String | none | Require packages signed by this Apple Team ID |
| `allowUnsigned` | Bool | `false` | Permit untrusted or unsigned packages |
| `reboot` | Bool | `false` | Overridden only when its flag is given; see Precedence |
| `dryRun` | Bool | `false` | Overridden only when its flag is given; see Precedence |
| `userscriptOnly` | Bool | `false` | Overridden only when its flag is given; see Precedence |
| `silentMode` | Bool | `false` | Overridden only when its flag is given; see Precedence |
| `verboseMode` | Bool | `false` | Overridden only when its flag is given; see Precedence |

Many keys accept more than one spelling. The alternatives are listed under each key; the first
spelling found wins, in the order given.

### `url`

* **Type**: String
* **Default**: none
* **Required**: Yes, unless `--jsonurl` is passed
* **Also accepted**: `jsonurl`, `JsonUrl`, `ConfigURL`, `ManifestURL`

The URL of the manifest BootstrapMate downloads and executes. When the tool starts from its
LaunchDaemon it is passed only `--cli`, so no settings come from the command line, and in a normal
enrollment this key is the only way the manifest is located. If neither this key nor `--jsonurl` supplies a URL, BootstrapMate
waits up to 300 seconds for the profile to arrive, then logs
`No manifest URL configured. Use --jsonurl or configure via management profile.` and exits 1.

### `headers`

* **Type**: String
* **Default**: none
* **Also accepted**: `Headers`, `AuthorizationHeader`

The complete value of an `Authorization` header, for example `Basic …` or `Bearer …`.
It is sent over https to the manifest's host only; payloads on other hosts are fetched without it (use pre-signed URLs for those). A header from preferences is used only when the
manifest URL is https on the administrator-configured host: the URL a profile forces, or
otherwise the `url` preference. Releases up to v2026.12.09.1628 send it to every download, whatever the host; the limit to the manifest's host arrives after that (pre-release pilot-v2026.12.23.2234 and main).

A profile's preferences are readable by every user. To avoid that, put the complete header value
in `/Library/Managed Bootstrap/Secrets/AuthorizationHeader`, with the directory owned by root at
mode `0700` and the file owned by root at mode `0600` or `0400`. `--headers` comes first, then this
preference, then the file. The file is used only when a configuration profile forces `url` and the
manifest URL is https on that host. The file is supported after v2026.12.09.1628 (pre-release
pilot-v2026.12.23.2234 and main). See
[Serving Manifests and Packages](Serving-Manifests-and-Packages).

### `followRedirects`

* **Type**: Bool
* **Default**: `true`
* **Also accepted**: `FollowRedirects`

Whether HTTP redirects are followed for the manifest and for every item. Set `false` to refuse
them: a redirected download then fails with the 3xx status and the address it pointed to,
instead of fetching from wherever the redirect leads. An item's own `followRedirects` field
overrides this for that item, and `--follow-redirects` / `--no-follow-redirects` override it for
the run.

### `networkTimeout`

* **Type**: Int
* **Default**: `120`

Seconds to wait for a satisfied network path before the run starts. On timeout BootstrapMate
does one DNS lookup as a last check and continues regardless. `--network-timeout` overrides it.

### `enableDialog`

* **Type**: Bool
* **Default**: `true`

Shows the SwiftDialog progress window during a provisioning run, when SwiftDialog is installed
at `/Applications/Utilities/Managed Notifications Dialog.app/Contents/MacOS/managednotificationsdialog`
or at `/usr/local/bin/dialog`. `--no-dialog` and `--silent` turn the window off whatever this key
says. Skip and baseline runs never show a window.

### `dialogTitle`

* **Type**: String
* **Default**: `Setting up your Mac`
* **Also accepted**: `DialogTitle`

The window's title. `--dialog-title` overrides it.

### `dialogMessage`

* **Type**: String
* **Default**: `Please wait while we configure your device...`
* **Also accepted**: `DialogMessage`

The message under the title. `--dialog-message` overrides it.

### `dialogIcon`

* **Type**: String
* **Default**: `SF=gearshape.2.fill`

The window's icon: a file path, or a SwiftDialog `SF=` symbol name.

### `blurScreen`

* **Type**: Bool
* **Default**: `false`

Blurs the screen behind the window (SwiftDialog's `--blurscreen`).

### `retainCache`

* **Type**: Bool
* **Default**: `true`
* **Also accepted**: `RetainCache`

Keeps downloaded payloads in `/Library/Managed Bootstrap/cache` after a successful run, so a later
run finds an unchanged file already present and does not download it again. Set `false` and a
successful run empties that directory. Payloads whose `file` points somewhere else are never
removed. A failed run leaves the cache alone either way.

### `userlandLoginTimeout`

* **Type**: Int
* **Default**: `3600`
* **Also accepted**: `UserlandLoginTimeout`

Seconds the `userland` stage waits for a real console user to log in. When it expires the stage
is recorded as skipped, every userland item is recorded as skipped, and the run ends unsuccessful
but still reports and cleans up. `0` or a negative value waits forever.

### `baselineMinIntervalHours`

* **Type**: Int
* **Default**: `144` (six days)

The minimum gap between baseline runs. The throttle applies only after the preflight has chosen
baseline mode; a provisioning run is never throttled. `0` or a negative value turns the throttle
off. See [Baseline Mode](Baseline-Mode).

### `forceRunFile`

* **Type**: String
* **Default**: `/Library/Managed Bootstrap/.bootstrapmate-force-run`

A file whose presence exempts the next baseline from the throttle. Point it at the file your
preflight script checks for a forced run. It counts only when it is owned by root and sits in a
directory only root can write; any other file at that path is ignored and logged. BootstrapMate
only checks for the file — your preflight is what removes it.

### `reportingUrl`

* **Type**: String
* **Default**: none
* **Also accepted**: `ReportingUrl`, `ReportURL`, `reportingURL`

When set, BootstrapMate POSTs a JSON run summary to this URL once, at the end of every run that
loaded its manifest and was neither skipped, throttled nor a dry run. A reporting failure is logged and never fails the run. See
[Logging and Reporting](Logging-and-Reporting) for the payload.

### `reportingHeader`

* **Type**: String
* **Default**: none
* **Also accepted**: `ReportingHeader`, `ReportingAuthorizationHeader`

The complete value of the `Authorization` header sent with the reporting POST. It is separate
from `headers`, which is used for downloads.

### `verifyPackageSignatures`

* **Type**: Bool
* **Default**: `true`
* **Also accepted**: `VerifyPackageSignatures`, `verifySignatures`

Controls whether installer packages are checked with `pkgutil --check-signature` before
`installer` runs. See [Security and Package Verification](Security-and-Package-Verification).

### `expectedTeamID`

* **Type**: String
* **Default**: none, meaning any signature macOS trusts is accepted
* **Also accepted**: `ExpectedTeamID`, `teamID`, `TeamID`

A ten-character Apple Team ID. When set, a package whose signing chain reports a different Team
ID is refused, and that refusal cannot be overridden by `allowUnsigned`. The value is trimmed
and upper-cased before comparison. A manifest item may set its own `expectedTeamID`, which
takes precedence over this key for that item.

### `allowUnsigned`

* **Type**: Bool
* **Default**: `false`
* **Also accepted**: `AllowUnsigned`

Permits a package with no signature, or a signature macOS does not trust, to install anyway. It
does not permit a Team ID mismatch. A manifest item may set its own `allowUnsigned`, which
takes precedence over this key for that item.

### `reboot`, `dryRun`, `userscriptOnly`, `silentMode`, `verboseMode`

* **Type**: Bool
* **Default**: `false`
* **Also accepted**: `Reboot`; `SilentMode`, `silent`; `VerboseMode`, `verbose`

These mirror `--reboot`, `--dry-run`, `--userscript`, `--silent` and `--verbose`, and apply unless
the matching flag or its `--no-` form is given. Releases up to pilot-v2026.12.23.2234 overwrite all five on every run, so a
profile value does not reach the run there.

## Keys BootstrapMate does not support

`installPath` (`InstallPath`, `iapath`), `daemonIdentifier` (`ldidentifier`) and
`agentIdentifier` (`laidentifier`) are not read. The install location and the LaunchDaemon label
are fixed by the package, so no preference can move them, and BootstrapMate registers no
LaunchAgent. A run that finds one of these keys set logs
`Ignoring managed preference <key> in com.github.bootstrapmate: BootstrapMate does not support it`
once.

## Worked profile

The payload is a `com.apple.configuration.plist` payload with `PreferenceDomain` set to
`com.github.bootstrapmate`, inside a `System`-scoped configuration profile. Replace the two
`PayloadUUID` values with UUIDs of your own, the identifiers with your own reverse-DNS
identifiers, and the Team ID with the Team ID that signs your packages. The repository's
`examples/config.mobileconfig` sets most keys.

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>PayloadContent</key>
	<array>
		<dict>
			<key>PayloadContent</key>
			<dict>
				<key>url</key>
				<string>https://example.com/bootstrap/manifest.json</string>
				<key>headers</key>
				<string>Bearer YOUR_AUTH_TOKEN_HERE</string>
				<key>networkTimeout</key>
				<integer>120</integer>
				<key>dialogTitle</key>
				<string>Setting up your Mac</string>
				<key>userlandLoginTimeout</key>
				<integer>3600</integer>
				<key>baselineMinIntervalHours</key>
				<integer>144</integer>
				<key>reportingUrl</key>
				<string>https://example.com/bootstrap/report</string>
				<key>reportingHeader</key>
				<string>Bearer YOUR_REPORTING_TOKEN_HERE</string>
				<key>verifyPackageSignatures</key>
				<true/>
				<key>expectedTeamID</key>
				<string>AB12CD34EF</string>
				<key>allowUnsigned</key>
				<false/>
			</dict>
			<key>PayloadDescription</key>
			<string>Configures BootstrapMate.</string>
			<key>PayloadDisplayName</key>
			<string>BootstrapMate Configuration</string>
			<key>PayloadIdentifier</key>
			<string>com.example.bootstrap.config.prefs</string>
			<key>PayloadOrganization</key>
			<string>Contoso</string>
			<key>PayloadType</key>
			<string>com.apple.configuration.plist</string>
			<key>PayloadUUID</key>
			<string>00000000-0000-0000-0000-000000000001</string>
			<key>PayloadVersion</key>
			<integer>1</integer>
			<key>PreferenceDomain</key>
			<string>com.github.bootstrapmate</string>
		</dict>
	</array>
	<key>PayloadDescription</key>
	<string>Configures BootstrapMate to fetch its deployment manifest.</string>
	<key>PayloadDisplayName</key>
	<string>BootstrapMate Configuration</string>
	<key>PayloadIdentifier</key>
	<string>com.example.bootstrap.config</string>
	<key>PayloadOrganization</key>
	<string>Contoso</string>
	<key>PayloadScope</key>
	<string>System</string>
	<key>PayloadType</key>
	<string>Configuration</string>
	<key>PayloadUUID</key>
	<string>00000000-0000-0000-0000-000000000002</string>
	<key>PayloadVersion</key>
	<integer>1</integer>
</dict>
</plist>
```

Deliver the profile during the Remote Management step of Setup Assistant, before or alongside
the BootstrapMate package. See
[Setup Assistant and MDM Bootstrap](Setup-Assistant-and-MDM-Bootstrap).

Forced settings are greyed out in the settings app, with one banner explaining that a profile
configures them, and the
privileged helper refuses to overwrite it. See
[Managed Bootstrap Install App](Managed-Bootstrap-Install-App).

## See also

* [Command Line Reference](Command-Line-Reference)
* [Baseline Mode](Baseline-Mode)
* [Security and Package Verification](Security-and-Package-Verification)
* [Serving Manifests and Packages](Serving-Manifests-and-Packages)
* [Troubleshooting and Gotchas](Troubleshooting-and-Gotchas)
