# Serving Manifests and Packages

BootstrapMate needs one manifest URL and one URL per payload, all reachable from a Mac that is
still inside Setup Assistant. This page covers what the host has to do, what BootstrapMate checks
about the response, and how to prove a host is serving correctly before you
point a fleet at it.

## URL requirements

The manifest URL comes from the `url` preference or `--jsonurl`; each payload URL comes from the
`url` field of its manifest item. Both are fetched with a plain HTTP GET.

The **file extension of the URL path decides how the manifest is parsed**. A path ending `.yaml`
or `.yml` is parsed as YAML, `.json` is parsed as JSON, and anything else is tried as JSON first
and YAML second. Query parameters do not interfere with that detection, so a signed URL such as
`https://example.com/bootstrap/manifest.json?token=…` still parses as JSON. The response's
`Content-Type` is never consulted, so a host that serves the manifest as
`application/octet-stream` still works.

Payload URLs have no extension requirement. Each item's `file` field decides where the bytes
land on disk, and the `hash` field decides whether they are accepted.

Any response outside 200–299 fails the request before anything is written. For a payload the log
shows `Download failed: HTTP <code> for <url>`, and a 401 or 403 adds that the origin is private
and the request carried no valid `Authorization` header. The attempt counts against the item's
`retries`. For the manifest, the run ends with exit 1.

## HTTPS

Serve everything over HTTPS. Nothing in the tool enforces it, and there is no certificate
pinning, but the manifest is neither signed nor hash-checked and its contents are executed as
root, so a manifest fetched in plaintext is an open invitation. See
[Security and Package Verification](Security-and-Package-Verification).

## Redirects

Redirects are followed by default, on the manifest and on payloads alike. Set the
`followRedirects` preference to `false`, or pass `--no-follow-redirects`, to refuse them: a
redirected request then fails with the 3xx status, and the log names the address the redirect
pointed to, instead of fetching from wherever it leads. An item's own `followRedirects` field
overrides the run-wide setting for that item, in either direction. See
[Preferences](Preferences).

Two things follow when redirects are followed. A host that redirects
`https://example.com/bootstrap/manifest` to `https://example.com/bootstrap/manifest.json`
works, but the parser sees the *requested* URL, not the final one, so the extension on the URL
you configure is the one that matters. And a redirect to a different origin is followed
silently. The `Authorization` header is stripped on a redirect to another host. Releases up to
v2026.12.09.1628 carry it along; on those, refuse redirects for any item whose host should not see
your credential.

## Authentication and custom headers

BootstrapMate supports exactly one credential for downloads: the complete value of an
`Authorization` header, supplied as `--headers` or the `headers` preference. Set it to the whole
header value, including the scheme:

```
Bearer YOUR_AUTH_TOKEN_HERE
```

```
Basic BASE64_OF_USER_COLON_PASSWORD
```

There is no way to send any other header and no way to send more than one credential.
It is sent over https to the manifest's host only; payloads on other hosts are fetched without it (use pre-signed URLs for those). A header from the preferences or the secrets file is used only when the
manifest URL is https on the administrator-configured host. Releases up to v2026.12.09.1628 send it to every download, whatever the host; the limit to the manifest's host arrives after that (pre-release pilot-v2026.12.23.2234 and main).

The header can also be kept in a root-only file instead of a profile; see
[Preferences](Preferences#headers).

Reporting uses its own credential, the `reportingHeader` preference, and is never sent to
download hosts. See [Preferences](Preferences).

## Private origins and CDNs

Both patterns work, with caveats.

Caching is disabled at the client: the URL cache is off and requests are made with
`reloadIgnoringLocalAndRemoteCacheData`, so BootstrapMate always asks the origin chain for
fresh bytes. This matters because the per-item SHA-256 is the only signal that a payload
changed. If your CDN serves a stale manifest anyway, Macs compare new payloads against old
hashes, decide the files they already have are still valid, and never re-download. Purge the
manifest on the CDN whenever you publish a new one, or serve the manifest from the origin and
only the payloads from the CDN.

If the origin is private and access is granted by a rewritten header or a signed URL at the
edge, remember that BootstrapMate sends only the one `Authorization` value and, unless told
otherwise, follows redirects. A CDN rule that swaps an inbound header for an origin credential is compatible with
that; a scheme that needs a second header, or a challenge-response, is not.

Two operational constraints are worth planning around. Each payload is downloaded into memory
in full before being written to disk, so very large payloads are resident in RAM during the
download. And each download has a 120-second ceiling, with the manifest fetch capped at 60
seconds, so a slow origin fails the item rather than stalling the run.

## Verifying a host

Run these from a machine on a network like the one your Macs enroll from, not from inside the
hosting environment.

Confirm the manifest returns 200 and see what the host claims it is. `Content-Type` is not used
by BootstrapMate, but a `text/html` type here usually means you are looking at an error page or
a login redirect.

```
curl -sS -D - -o /dev/null -L https://example.com/bootstrap/manifest.json
```

Confirm the body is the manifest and not an error page, and that it parses.

```
curl -sSL https://example.com/bootstrap/manifest.json | python3 -m json.tool | head -40
```

If the manifest is behind a credential, confirm it works with the exact header value you will
put in the profile.

```
curl -sS -o /dev/null -w '%{http_code}\n' -L -H "Authorization: Bearer YOUR_AUTH_TOKEN_HERE" https://example.com/bootstrap/manifest.json
```

Confirm every payload URL is reachable and returns 200, using the same credential.

```
curl -sS -o /dev/null -w '%{http_code} %{size_download} %{url_effective}\n' -L -H "Authorization: Bearer YOUR_AUTH_TOKEN_HERE" https://example.com/bootstrap/payloads/Example-1.0.pkg
```

Confirm a payload's digest matches the `hash` in the manifest. Any mismatch here is the same
mismatch a Mac will hit.

```
curl -sSL -H "Authorization: Bearer YOUR_AUTH_TOKEN_HERE" -o /tmp/Example-1.0.pkg https://example.com/bootstrap/payloads/Example-1.0.pkg && shasum -a 256 /tmp/Example-1.0.pkg
```

Then run the whole thing end to end without changing the Mac. A dry run downloads every
payload with the real configuration and checks every hash and package signature, and installs
nothing.

```
sudo managedbootstrapinstall --jsonurl https://example.com/bootstrap/manifest.json --verbose --dry-run --no-dialog
```

## Checklist

* Manifest URL path ends in `.json`, `.yaml` or `.yml`.
* Manifest and every payload return 200 over HTTPS with no interactive login in the way.
* Every payload's SHA-256 matches the `hash` in the manifest.
* The manifest is purged from any CDN cache whenever it is republished.
* Packages are signed by the Team ID you configured, or the exceptions are declared per item.
* If a credential is required, it is a single `Authorization` value that works for the manifest
  and for every payload host in the manifest.
* The URLs resolve on the network the Macs enroll from, including any split-DNS or filtering
  that applies before a user has logged in.

## See also

* [Manifests](Manifests)
* [Manifest Reference](Manifest-Reference)
* [Preferences](Preferences)
* [Security and Package Verification](Security-and-Package-Verification)
* [Troubleshooting and Gotchas](Troubleshooting-and-Gotchas)
