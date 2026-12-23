# Changelog

## SelvaraOS Canopy Beta 2 (0.1.0~beta2), 23 December 2026

- A look of its own: new icons, a warm palette with a forest green, Source
  Sans 3 as the interface typeface, a quieter Settings app.
- Files: the menu of the right click in short groups, more actions, a larger
  Quick Look.
- An on-screen keyboard, an emoji panel (Super and the full stop), a clipboard
  that shows text, pictures and files apart.
- The first setup offers to bring files, browser data, networks and apps from
  another Linux on the computer.
- The installer copies the system faster, asks for a password and always names
  the disk in the summary.
- A new Activity Monitor, short start-up sounds, a warning for a worn battery,
  downloads of browsers in the Activity Pill.

## SelvaraOS Canopy Beta 1 (0.1.0~beta1), 22 December 2026

The first public release; it replaces the planned development betas
(docs/beta1-spec.md). Release notes in English and Italian are prepared with
the release candidate.

## SelvaraOS Canopy Dev Beta 1 (0.1.0~devbeta1), never published

First internal development beta, built and tested as an ISO (UEFI with
Secure Boot, BIOS), not published.

- Own desktop shell on KWin: top bar with a transparent look and the
  active application's menus, dock with magnification, recent
  applications and full settings, full-screen launcher, Spotlight,
  Control Center, notifications, Activity Island, clipboard history, and a
  Wi-Fi and Ethernet menu.
- Selvara Settings, the Welcome app, the installer on Calamares (offline
  installation, Btrfs, optional disk encryption).
- Look: SelvaraOS Dark and Light, one accent colour, Inter and JetBrains
  Mono with macOS-like rendering, rounded window corners, our boot menu,
  splash, login and lock screens.
- Privacy and security: no telemetry, no connection without the user, a
  firewall that refuses incoming connections, AppArmor.
- Performance on 4 GB: zram, systemd-oomd, measured budgets for every
  animation, start-up and memory.

Decisions are recorded in `docs/decisions.md`.
