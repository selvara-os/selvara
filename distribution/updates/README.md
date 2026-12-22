# SelvaraOS updates

This repository publishes the update site of SelvaraOS at
<https://updates.selvaraos.org>. Installed systems read it to find new
versions of the parts of SelvaraOS that Debian does not provide.

## What is here

Almost nothing, on purpose:

- `.github/workflows/pages.yml`: the workflow that publishes the site.
- `CNAME`: the address of the site.
- this file.

The site itself (the update lists, the files they point to, and the public
signing key) is never stored in this repository. It is built and signed on
the maintainer's computer, uploaded to a release of this repository as
`site.tar.gz` with its checksum `site.tar.gz.sha256`, and the workflow
checks the checksum and publishes it. No source code, no private key and no
update file ever enters the history of this repository.

## Channels

| Channel | Suite | For |
|---|---|---|
| Stable | `stable` | everyone, once SelvaraOS has a stable release |
| Beta | `canopy-beta` | the default of the Beta releases |
| Nightly | `canopy-nightly` | testers: a new build every night, tested less |

A system switches to Nightly with `selvara-nightly enable` and back with
`selvara-nightly disable`. Leaving Nightly never installs an older
version: what is newer than the Beta stays until the Beta catches up.

## Checking the signatures

Every suite is signed with one key. Its public key is at
<https://updates.selvaraos.org/selvara-archive-keyring.asc> and ships with
every SelvaraOS system. APT refuses a suite whose signature does not match.
