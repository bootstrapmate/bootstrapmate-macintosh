# Manifests

A manifest is the document BootstrapMate downloads and executes. It lists every package
and script a freshly enrolled Mac should receive, grouped into three stages. This page
covers what a manifest is, the two file formats, how BootstrapMate fetches one, and how to
check a manifest before you point a fleet at it.

Note the vocabulary collision: this is *not* a Munki manifest. BootstrapMate's manifest is
the bootstrap document in the InstallApplications sense — see [Glossary](Glossary).

## Structure

A manifest is a single document with three optional top-level arrays: `preflight`,
`setupassistant` and `userland`. Each array holds items, and each item is one package or
one script. The stages always run in that order. Every field is documented in
[Manifest Reference](Manifest-Reference); the stages themselves in [Stages](Stages).

There is no include, import or nesting mechanism. One URL yields one document, and that
document is the whole run. The same document can serve both new and already-provisioned Macs:
the preflight decides which, and items opt out of baseline runs with `"baseline": false`. See
[Baseline Mode](Baseline-Mode).

## JSON and YAML

BootstrapMate accepts both, and picks the parser from the **path extension of the manifest
URL**, not from the content:

* `.yaml` or `.yml` — parsed as YAML.
* `.json` — parsed as JSON.
* Any other extension, or none — parsed as JSON first, then retried as YAML if that fails.

Query parameters after the path do not affect detection. The two formats express exactly
the same schema, so `bootstrap.json` and `bootstrap.yaml` are interchangeable as long as
the key names match. A URL ending in `.json` is parsed only as JSON, so a YAML document served
from it fails to decode — name the file for its format.

Key names are the Swift property names verbatim, so they are camelCase: `skipIf`,
`followRedirects`, `expectedTeamID`, `allowUnsigned`. Snake-case spellings such as
`skip_if` are not recognised and are silently ignored by both decoders.

## Hosting and fetching

Point BootstrapMate at the manifest with `--jsonurl`, or set `url` (aliases `jsonurl`,
`JsonUrl`, `ConfigURL`, `ManifestURL`) in the `com.github.bootstrapmate` managed-preference
domain. The LaunchDaemon installed by the package passes only `--cli`, so no settings come from the
command line and on an MDM-driven run the URL must come from the profile. See [Preferences](Preferences) and [Deployment](Deployment).

The manifest is fetched with all caching disabled, so a changed manifest is always seen, and the
fetch has a 60-second ceiling. A non-2xx response, a redirect refused by `followRedirects`, a
timeout or a document that will not decode ends the run: the log shows
`Failed to load manifest from <url>`, preceded by the network error or
`Failed to decode BootstrapManifest: …`, and the CLI exits 1. Nothing is retried at this level;
manifest retry settings apply to item payloads, not to the manifest itself.

Serve manifests over HTTPS. If the origin needs authentication, supply a complete header
value with `--headers` or the `headers` preference (aliases `Headers`, `AuthorizationHeader`);
it is sent as the `Authorization` header. It is sent over https to the manifest's host only; payloads on other hosts are fetched without it (use pre-signed URLs for those).
Releases up to v2026.12.09.1628 send it to every download, whatever the host; the limit to the manifest's host arrives after that (pre-release pilot-v2026.12.23.2234 and main).
There is no separate username/password option and no per-item header. Details in
[Serving Manifests and Packages](Serving-Manifests-and-Packages).

## Checking a manifest before you deploy it

Confirm the document parses and the hashes are right before an enrolled Mac depends on it.
Parse it locally first:

```
python3 -c 'import json,sys; json.load(open("bootstrap.json"))'
```

Compute each item's `hash` from the exact bytes you are serving:

```
shasum -a 256 munkitools.pkg
```

Then rehearse it on a test Mac with output on the console:

```
sudo managedbootstrapinstall --jsonurl https://example.com/bootstrap.json --verbose --no-dialog --dry-run
```

A dry run downloads every item and checks its hash, and checks every package's signature, but
installs nothing and runs no script. A wrong URL, a stale hash or an unsigned package fails the
rehearsal exactly as it would fail a real run. The preflight is not run, so the rehearsal always
follows the provisioning path, and the run does not remove its LaunchDaemon, report or reboot.

A real end-to-end test needs a machine you can re-run: the bootstrap LaunchDaemon removes
itself after any completed run, so re-testing means re-installing the package or invoking
the CLI by hand.

## See also

* [Manifest Reference](Manifest-Reference)
* [Example Manifests](Example-Manifests)
* [Stages](Stages)
* [Baseline Mode](Baseline-Mode)
* [Serving Manifests and Packages](Serving-Manifests-and-Packages)
