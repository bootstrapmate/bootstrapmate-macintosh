# Building and Signing

How to build BootstrapMate from source, what each `make` target produces, and how signing and
notarization are configured. Read this if you are producing your own installer package, or if
you need to know which of the published packages to deploy.

## Prerequisites

* Swift 6.0 toolchain (`Package.swift` declares `swift-tools-version:6.0`).
* Xcode Command Line Tools, for `codesign`, `pkgbuild`, `productsign`, `xcrun actool`,
  `xcrun notarytool` and `xcrun stapler`.
* Apple Developer ID Application and Developer ID Installer certificates in a keychain, if you
  intend to sign.

The deployment floor is macOS 14, set in three places that must agree: `platforms:
[.macOS(.v14)]` in `Package.swift`, `LSMinimumSystemVersion` 14.0 in
`packaging/resources/Info.plist.template`, and `MINIMUM_MACOS=14` in `packaging/scripts/preinstall`,
which refuses the install on an older Mac. A unit test fails if the three disagree. The settings
app uses the Observation framework and SwiftUI APIs first shipped in macOS 14; nothing needs
macOS 15. The `actool` icon compile also targets 14.0.

The GitHub Actions runners build on `macos-26` and select the newest installed `Xcode_26*.app`,
so that is the combination the project is known to build under.

## Make targets

`make` with no target runs `all`, which is `build`. Every target below is defined in `Makefile`.

| Target | What it does and produces |
|---|---|
| `help` | Prints the target list and the required variables. |
| `check-signing-config` | Fails the build unless `SIGNING_IDENTITY_APP` and `SIGNING_IDENTITY_PKG` are set, and either `NOTARIZATION_PROFILE` or `NOTARIZATION_APPLE_ID` is set, and either `NOTARIZATION_TEAM_ID` or `NOTARIZATION_PROFILE` is set. |
| `swift-build` | Stamps `VERSION` into `Sources/core/Utilities/BuildVersion.swift`, runs `swift build -c release --arch arm64`, then restores the file so the working tree stays clean. Produces the arm64 binary `managedbootstrapinstall` in the directory that `swift build -c release --arch arm64 --show-bin-path` prints. |
| `copy-binary` | Stamps the SDK version into the binary with `vtool`, codesigns it with `--options runtime --timestamp` under the identifier `com.github.bootstrapmate`, copies it into the package root's `Contents/MacOS` as `managedbootstrapinstall` at mode `755`, and writes `private/etc/paths.d/bootstrapmate`. |
| `compile-icon` | `xcrun actool` over `resources/BootstrapMate.icon`, producing `Assets.car` and `BootstrapMate.icns` in `build/actool-out`. |
| `create-app-bundle` | Substitutes `{{MARKETING_VERSION}}` and `{{BUILD_NUMBER}}` into `Info.plist.template` to produce the bundle's `Contents/Info.plist`, and copies the two icon artifacts into `Contents/Resources`. |
| `create-launchdaemon` | Copies `com.github.bootstrapmate.plist` into the package root's `/Library/LaunchDaemons`, `com.github.bootstrapmate.helper.plist` and a copy of the bootstrap plist into the app bundle's `Contents/Library/LaunchDaemons`, and `packaging/scripts/preinstall` and `postinstall` into `build/scripts` with the executable bit set. |
| `sign-app` | `codesign --force --options runtime --timestamp --deep` over the assembled app bundle. |
| `build-pkg` | Runs `pkgbuild --analyze`, sets `BundleIsRelocatable` and `BundleIsVersionChecked` to `false` with PlistBuddy, then `pkgbuild` with identifier `com.github.bootstrapmate`, the version, and the scripts directory. Produces `build/BootstrapMate-<version>.pkg`. |
| `sign-pkg` | `productsign --sign "$(SIGNING_IDENTITY_PKG)" --timestamp`, replacing the package in place. |
| `notarize-pkg` | `xcrun notarytool submit --wait`, using the keychain profile if set and the Apple ID and password otherwise, then `xcrun stapler staple`. |
| `verify` | `pkgutil --check-signature`, `xcrun stapler validate`, and `spctl --assess --type install`. Each failure aborts. |
| `build` / `all` | The whole chain: `check-signing-config swift-build copy-binary create-app-bundle create-launchdaemon sign-app build-pkg sign-pkg notarize-pkg verify`. |
| `clean` | Removes `build`, makes `.build` writable, removes `.build`. |

The targets are chained by prerequisite, so `make build-pkg` also runs `sign-app`, which needs
`SIGNING_IDENTITY_APP`. `README.md` describes `make build-pkg` as building an unsigned package;
it does not. There is no make target that produces an unsigned package.

## Signing and notarization configuration

The Makefile does `-include .env` and `export`, so any variable set in a `.env` file at the
repository root becomes an environment variable for the build. `.env` is listed in
`.gitignore`. You can also pass the same variables on the `make` command line.

### `SIGNING_IDENTITY_APP`

The Developer ID Application certificate used for `codesign` on the binary and on the
app bundle. Use the full identity string as printed by:

```bash
security find-identity -v -p codesigning
```

### `SIGNING_IDENTITY_PKG`

The Developer ID Installer certificate used by `productsign`. It comes from the same
`security find-identity` listing.

### `NOTARIZATION_PROFILE`

The name of a `notarytool` keychain profile. Create one, which stores the credentials in your
keychain rather than in a file:

```bash
xcrun notarytool store-credentials
```

When this is set, `notarize-pkg` submits with `--keychain-profile` and neither the Apple ID nor
the team ID is needed.

### `NOTARIZATION_APPLE_ID` and `NOTARIZATION_PASSWORD`

The alternative to a keychain profile: the Apple ID of the account attached to your Developer
Program membership, and an app-specific password generated for it at `appleid.apple.com`. Both
must be set for this path to work.

### `NOTARIZATION_TEAM_ID`

Your ten-character Apple Developer Team ID, required when notarizing with an Apple ID rather
than a keychain profile. It appears in your Apple Developer account and in the parenthesised
suffix of the certificate names printed by `security find-identity`.

### `VERSION`

Optional. Overrides the timestamp version described below.

`examples/.env.example` is the template: copy it to `.env` at the repository root and fill in
the four variables.

```bash
cp examples/.env.example .env
```

Two other files look like credential templates and are not quite that.
`examples/setup-credentials.sh` exports the same variables plus `BUNDLE_ID`, and mentions a
`SIGNING_KEYCHAIN` variable and a `./build.sh` script; the Makefile reads none of those three,
and there is no `build.sh`, so treat it as a shape reference for the four real variables only.
`resources/setup-notarization.sh` pulls credentials from one organisation's secret store and is
not usable elsewhere as written.

Never commit a `.env`, a certificate, an app-specific password or a Team ID to the repository.

## Unsigned development builds

Nothing about signing is needed to compile, test or run the code:

```bash
swift build
```

```bash
swift test
```

```bash
swift build -c release --arch arm64
```

The release build produces one binary, `managedbootstrapinstall`, in the directory printed by
`swift build -c release --arch arm64 --show-bin-path`. Its CLI can be run straight from there against a test
manifest; see [Command Line Reference](Command-Line-Reference) for the flags and
[Getting Started](Getting-Started) for a dry run.

If you want an unsigned installer package rather than a bare binary, download the unsigned
package asset from a release.

## Where build output lands

| Path | Contents |
|---|---|
| The `--show-bin-path` directory under `.build` | The compiled arm64 binary. |
| `build/pkg-root` | The staged package payload, including `Applications/Utilities/Managed Bootstrap Install.app`, `Library/LaunchDaemons` and `private/etc/paths.d/bootstrapmate`. |
| `build/scripts` | The `preinstall` and `postinstall` scripts handed to `pkgbuild --scripts`. |
| `build/actool-out` | `Assets.car`, `BootstrapMate.icns` and the partial Info.plist from `actool`. |
| `build/component.plist` | The analyzed component plist, with relocation and version checking disabled. |
| `build/BootstrapMate-<version>.pkg` | The finished package. |

Both `build/` and `.build/` are ignored by git and removed by `make clean`.

## Versioning

Versions are `YYYY.MM.DD.HHMM`. If `VERSION` is not set, the Makefile evaluates
`date '+%Y.%m.%d.%H%M'` once at parse time. The Makefile then splits it: everything before the
last dot becomes `MARKETING_VERSION`, and the final component becomes `BUILD_NUMBER`.

A worked example. Building with `VERSION=2026.06.10.1430` gives:

| Value | Result |
|---|---|
| `MARKETING_VERSION` | `2026.06.10`, written to `CFBundleShortVersionString` |
| `BUILD_NUMBER` | `1430`, written to `CFBundleVersion` |
| `pkgbuild --version` | `2026.06.10.1430` |
| Package file | `build/BootstrapMate-2026.06.10.1430.pkg` |
| Release tag | `v2026.06.10.1430` |

The split exists so that macOS shows "2026.06.10 (1430)" in the About box rather than repeating
the full string. Because the marketing version has three components and older packages had
four, `BundleIsVersionChecked` is disabled so the installer does not refuse the upgrade on a
version comparison.

At runtime the CLI reads its version back from the bundle that contains it:
`CFBundleShortVersionString` and `CFBundleVersion` from `Info.plist`, joined into the full
`YYYY.MM.DD.HHMM` again. `--version`, the log header, `tool_version` in `session.json` and
`last-run.json`, and the report all give that value. A binary run outside a bundle falls back to
the version the Makefile or release workflow stamped into `BuildVersion.swift`, or `dev` for a
plain `swift build`.

```bash
managedbootstrapinstall --version
```

## What CI and the release workflow do

`.github/workflows/ci.yml` runs on pushes and pull requests to `main`. It resolves
dependencies, builds debug, runs `swift test`, builds the arm64 release binary, and then
in a second job assembles a package root and runs `pkgbuild` unsigned as a smoke test. It
publishes no artifacts, and the package it builds is discarded.

`.github/workflows/release.yml` runs on `workflow_dispatch` and on any pushed tag matching
`v*` or `pilot-v*`; a `pilot-v*` tag publishes a pre-release. It takes the version from the tag
(or the current timestamp for a manual run), stamps it into `BuildVersion.swift`, builds the
arm64 binary, compiles the icon, assembles the same app bundle, LaunchDaemon layout and
preinstall and postinstall scripts the Makefile produces, and runs `pkgbuild` with relocation and
version checking disabled.

The workflow publishes an unsigned pkg and a signed, notarized `-signed.pkg`. Install the signed
one; the unsigned one is for pipelines that re-sign. The signed package is signed with a Developer
ID taken from repository secrets, notarized and stapled. Both are uploaded as a workflow artifact
named `BootstrapMate-<version>-pkg`, and on a tag they are attached to a GitHub release. The
signed package starts with the next release; earlier releases are unsigned. The Makefile is the
local signed-build tool and is not used by CI.

If you deploy an unsigned package, you must sign it yourself before it will install under a
Gatekeeper policy that requires it. Sign the app bundle too: the privileged helper accepts
connections only from a client signed by its own Team ID, so the settings app cannot reach the
helper in an unsigned bundle. See [Deployment](Deployment).

## See also

* [Deployment](Deployment)
* [Release Notes](Release-Notes)
* [Contributing](Contributing)
* [Security and Package Verification](Security-and-Package-Verification)
* [Command Line Reference](Command-Line-Reference)
