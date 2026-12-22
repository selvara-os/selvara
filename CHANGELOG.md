# Changelog

## SelvaraOS Canopy Beta 1 (0.1.0~beta1), unreleased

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
