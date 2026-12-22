# live-build configuration

Template of the live ISO (docs/brief.md section 7, ADR-0141). `build-iso.sh`
copies it to `out/iso-build/<arch>/`, renders the `@NAME@` branding tokens,
adds the built packages and the dpkg exclusions, runs `lb config` with the
options of the architecture and builds inside the privileged container.

- `config/package-lists/`: what the live system installs.
- `config/includes.chroot_before_packages/`: files in place before any
  package is unpacked (the dpkg path exclusions of `<id>-base`, copied in by
  the build so they apply from the first unpack).
- `config/includes.chroot/`: files of the live image.
- `config/hooks/normal/`: commands run in the image after the packages.
- `config/packages.chroot/`: filled by the build with our `.deb` files.
- `nvidia-470-pool.list` and `config/package-lists/nvidia-470.list.binary`:
  NVIDIA's 470 driver for Kepler cards and the Debian packages it needs,
  on the amd64 medium only (not in the live system), for the installer
  (ADR-0310); `config/hooks/normal/0160-<id>-driver-pool.hook.binary`
  indexes the medium's pool again once the 470 packages are in it.
- `config/hooks/normal/0170-<id>-kernel-fallback.hook.chroot`: the packages of
  Debian's 6.12 kernel and its headers, kept in the image (not installed) for
  the installer, which installs them next to the image's newer kernel
  (ADR-0940). `build-iso.sh` puts the kernel preference of `<id>-base` in
  `config/archives/` so that the kernel meta packages resolve to
  trixie-backports while the image is built.
- `config/package-lists/broadcom-sta.list.binary`: Broadcom's Wi-Fi driver and
  `dkms` on the medium only, for the installer to install on a computer with
  an adapter that needs it (ADR-0940).
