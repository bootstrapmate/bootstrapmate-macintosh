# BootstrapMate for macOS

BootstrapMate is a bootstrapping tool for Mac device provisioning that downloads and
installs packages during Remote Management enrollment in Setup Assistant or after user
login. It reads one document — the manifest — from an HTTPS URL, and runs the items in
that manifest in three fixed stages: `preflight`, `setupassistant`, `userland`. Its main
job is to get the first layer of software onto a new Mac and then hand the machine over to
Munki. A second mode, baseline, lets the same manifest bring the tooling on an
already-provisioned Mac back to the published versions without provisioning it again.

The package installs as `/Applications/Utilities/Managed Bootstrap Install.app`. The
command-line tool inside it is `managedbootstrapinstall`, linked onto `PATH` at
`/usr/local/bin/managedbootstrapinstall`. The project, the LaunchDaemon label
`com.github.bootstrapmate`, the preference domain and the package identifier all keep the
BootstrapMate name.

## Who this is for

Mac administrators who enroll devices through Automated Device Enrollment (ADE/DEP) and
need software on the machine before, or immediately after, the first user logs in. You
should already be comfortable with MDM configuration profiles, `installer`, `pkgutil`
and shell scripting. BootstrapMate assumes you have somewhere to host a manifest and
some packages over HTTPS, and an MDM that can install a package and deliver a profile.

## Start here

Read these in order the first time:

* [Getting Started](Getting-Started) — obtain the package, author a one-item manifest,
  install BootstrapMate and watch a real run in the log.
* [How It Works](How-It-Works) — the exact execution order of a run, and the security
  context of each step.
* [Manifest Reference](Manifest-Reference) — every manifest key, its type, and its
  default.
* [Baseline Mode](Baseline-Mode) — how one manifest serves both new and in-use Macs.
* [Troubleshooting and Gotchas](Troubleshooting-and-Gotchas) — read this before you
  deploy to a fleet, not after. A few documented-looking settings are overridden in ways
  that are easy to miss, and the reasons are all in there.

If you are arriving from Munki or from InstallApplications, start at the
[Glossary](Glossary) instead: BootstrapMate's "manifest" and "preflight" do not mean
what those words mean in Munki.

## The Windows sibling

A separate implementation of the same idea exists for Windows, with a similar page layout
in its wiki, at
https://github.com/bootstrapmate/bootstrapmate-windows/wiki. Behaviour differs where the
platforms differ — Setup Assistant versus the Enrollment Status Page (ESP), Munki versus
Cimian as the handoff target — so check the macOS page before assuming the two are
identical.

## Related projects

The ReportMate macOS client, documented at
https://github.com/reportmate/reportmate-client-mac/wiki, surveys
`/Library/Managed Bootstrap/logs` and reads the `com.github.bootstrapmate` package receipt in its
management module, so a fleet running both shows each Mac's BootstrapMate version, latest session
and log tails in ReportMate. BootstrapMate's own run-summary POST is vendor-neutral and needs no
particular collector; see [Logging and Reporting](Logging-and-Reporting).

## Getting help

Bug reports, questions and feature requests go to GitHub Issues on this repository. When
you file one, include the output of `managedbootstrapinstall --last-run`, the run's session
directory from `/Library/Managed Bootstrap/logs/` — `bootstrap.log` at minimum, and
`session.json` if you have it — and the contents of `/Library/Managed Bootstrap/status.json`.
Almost every question about a run is answered by those files.

## See also

* [Overview](Overview)
* [Getting Started](Getting-Started)
* [FAQ](FAQ)
* [Deployment](Deployment)
