# SelvaraOS

SelvaraOS is a desktop operating system built on Debian stable (trixie). It
pairs a desktop of its own (taskbar or dock, Search, Control Center,
notifications, widgets, clipboard history) with KWin on
Wayland, sends nothing over the network unless you ask it to, and is tuned
to stay smooth on old PCs with 4 GB of memory.

> **SelvaraOS Canopy Beta 2 is a beta.** It is for trying SelvaraOS and
> reporting what breaks; keep a backup of anything important on a computer
> you install it on.

## Download and install

Get the ISO from <https://selvaraos.org/download.html>. It is for 64-bit PCs
(amd64), with UEFI (Secure Boot on or off) or legacy BIOS. The page shows how
to check the file before writing it to a USB stick.

Updates of our own components come from the APT repository at
<https://updates.selvaraos.org>, suite `canopy-beta`, which the
installed system already knows.

## How it is made

SelvaraOS is made by one person, who decides what goes in, how it looks and
how it behaves, and works with AI coding tools: much of the code is written
with their help. Every release is installed, started, upgraded and checked
for network traffic in virtual machines before it goes out, with the tests in
[`tests/`](tests). If something looks careless or wrong, please open an issue.

## Reporting bugs

Open an issue with the "Bug report" template on
[GitHub Issues](https://github.com/selvara-os/selvara/issues), or post in
`#bug-reports` on [Discord](https://discord.gg/3zVqjyQsq6). Nothing is ever
sent from SelvaraOS on its own: you decide what goes in a report.

## Building

Everything is built on a Linux host with rootless podman, inside a Debian
trixie container. The name, identifier, version and colours come from one
file, [`branding.env`](branding.env).

Host requirements: podman, QEMU with KVM, `qemu-img`, OVMF firmware,
`curl`, `openssl`, `ssh`, `python3`.

```bash
make container        # Debian trixie build image
make repo             # build the packages and publish the signed local repository
make iso ARCH=amd64   # build the live and install ISO into out/iso/
make test-boot        # boot the ISO in QEMU (UEFI and BIOS)
make help             # every other target
```

Build outputs, caches and test VMs live in `out/`, which is not tracked.
Development keys and passwords are generated on first use under
`~/.local/share/selvara-dev/` and never enter the repository.

## Layout

```
branding.env           distribution identity
build/                 build container, scripts, live-build configuration, dev VM
packages/              one Debian source package per directory
tests/                 smoke, privacy, performance and VM tests
docs/                  user guide and release notes
```

This repository starts with Canopy Beta 1. Comments that name an ADR or a file
of `docs/` that is not here refer to the project's internal notes.

## License

Original code is licensed under the GNU General Public License, version 3
or (at your option) any later version (GPL-3.0-or-later), see
[`LICENSE`](LICENSE). Wallpapers are CC-BY-SA-4.0. Third-party components
keep their own licenses, listed in
[`THIRD-PARTY-NOTICES.md`](THIRD-PARTY-NOTICES.md) and in each package's
`debian/copyright`.
