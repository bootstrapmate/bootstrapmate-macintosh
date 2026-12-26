# Example Manifests

Three complete manifests to copy and adapt: the smallest thing that works, a realistic
provisioning run using all three stages, and that same run written in YAML.

Every hash below is a placeholder — the SHA-256 of an empty file, repeated. Replace each
one with the real digest of the payload you are serving, from `shasum -a 256 <file>`, or
the item will fail every download attempt. Replace `example.com` with your own host.

Every key used here exists in the schema; see [Manifest Reference](Manifest-Reference).

## Minimum viable manifest

One stage, one item. `file`, `hash`, `url` and `type` are the only required keys — `name`
is added here because without it the logs and the progress window show the full path
instead. This installs one package as root during Setup Assistant and does nothing else.

```json
{
  "setupassistant": [
    {
      "file": "/Library/Application Support/BootstrapMate/munkitools.pkg",
      "hash": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
      "url": "https://example.com/bootstrap/packages/munkitools-6.6.0.pkg",
      "name": "Munki Tools",
      "type": "package"
    }
  ]
}
```

`preflight` and `userland` are absent, which is legal: the run provisions with no preflight
status recorded, and it never waits for a user to log in.

## A realistic provisioning manifest

This one uses all three stages. `preflight` decides what the machine needs: exit 0 if it is
already configured, cancelling the whole run; exit 2 to refresh its tooling in baseline mode;
exit 1 to provision it. `setupassistant` installs the
management agent as root and configures it before anyone logs in, using `packageid` and
`version` so a machine that already has a new-enough Munki does not reinstall it, and
`expectedTeamID` so an in-house package must be signed by the expected team. The configure
script carries `"baseline": false`, so a baseline run on a Mac in use refreshes the packages but
leaves Munki's configuration alone. `userland` waits for a user session and then fires the first
management run with `donotwait`, so the child process outlives BootstrapMate's own teardown.

```json
{
  "preflight": [
    {
      "file": "/Library/Application Support/BootstrapMate/preflight.sh",
      "hash": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
      "url": "https://example.com/bootstrap/scripts/preflight.sh",
      "name": "Preflight Check",
      "type": "rootscript",
      "retries": 3,
      "retrywait": 5
    }
  ],
  "setupassistant": [
    {
      "file": "/Library/Application Support/BootstrapMate/munkitools.pkg",
      "hash": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
      "url": "https://example.com/bootstrap/packages/munkitools-6.6.0.pkg",
      "name": "Munki Tools",
      "type": "package",
      "packageid": "com.googlecode.munki.core",
      "version": "6.6.0",
      "retries": 5,
      "retrywait": 10
    },
    {
      "file": "/Library/Application Support/BootstrapMate/site-config.pkg",
      "hash": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
      "url": "https://example.com/bootstrap/packages/site-config-1.4.0.pkg",
      "name": "Site Configuration",
      "type": "package",
      "packageid": "com.example.siteconfig",
      "version": "1.4.0",
      "expectedTeamID": "AB12CD34EF"
    },
    {
      "file": "/Library/Application Support/BootstrapMate/configure-munki.sh",
      "hash": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
      "url": "https://example.com/bootstrap/scripts/configure-munki.sh",
      "name": "Configure Munki",
      "type": "rootscript",
      "retries": 2,
      "retrywait": 5,
      "baseline": false
    }
  ],
  "userland": [
    {
      "file": "/Library/Application Support/BootstrapMate/start-munki-run.sh",
      "hash": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
      "url": "https://example.com/bootstrap/scripts/start-munki-run.sh",
      "name": "Start Managed Software Update",
      "type": "rootscript",
      "donotwait": true
    }
  ]
}
```

Two things about the last item are worth stating plainly. It is a `rootscript`, not a
`userscript`, because starting a Munki run needs root and a `userscript` runs as the logged-in
user — see [Item Types](Item-Types). And because `donotwait` is set, its exit code is never read
and its output is never logged, so it reports success the moment it launches.

## The same manifest in YAML

Identical content and identical key names. BootstrapMate chooses the parser from the
manifest URL's path extension, so serve this as `bootstrap.yaml` or `bootstrap.yml`. Quote
version numbers so YAML does not read `6.6.0` as something other than a string.

```yaml
preflight:
  - file: /Library/Application Support/BootstrapMate/preflight.sh
    hash: e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
    url: https://example.com/bootstrap/scripts/preflight.sh
    name: Preflight Check
    type: rootscript
    retries: 3
    retrywait: 5

setupassistant:
  - file: /Library/Application Support/BootstrapMate/munkitools.pkg
    hash: e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
    url: https://example.com/bootstrap/packages/munkitools-6.6.0.pkg
    name: Munki Tools
    type: package
    packageid: com.googlecode.munki.core
    version: "6.6.0"
    retries: 5
    retrywait: 10

  - file: /Library/Application Support/BootstrapMate/site-config.pkg
    hash: e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
    url: https://example.com/bootstrap/packages/site-config-1.4.0.pkg
    name: Site Configuration
    type: package
    packageid: com.example.siteconfig
    version: "1.4.0"
    expectedTeamID: AB12CD34EF

  - file: /Library/Application Support/BootstrapMate/configure-munki.sh
    hash: e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
    url: https://example.com/bootstrap/scripts/configure-munki.sh
    name: Configure Munki
    type: rootscript
    retries: 2
    retrywait: 5
    baseline: false

userland:
  - file: /Library/Application Support/BootstrapMate/start-munki-run.sh
    hash: e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
    url: https://example.com/bootstrap/scripts/start-munki-run.sh
    name: Start Managed Software Update
    type: rootscript
    donotwait: true
```

## Before you deploy one

Rehearse the document on a test Mac with the console output on:

```
sudo managedbootstrapinstall --jsonurl https://example.com/bootstrap.json --verbose --no-dialog --dry-run
```

A dry run downloads every item, checks every hash and every package signature, and installs and
runs nothing, so a wrong URL or a stale hash shows up before a real Mac depends on it. It does not
run the preflight, so it always follows the provisioning path — see [Manifests](Manifests).

## See also

* [Manifests](Manifests)
* [Manifest Reference](Manifest-Reference)
* [Stages](Stages)
* [Item Types](Item-Types)
* [Getting Started](Getting-Started)
