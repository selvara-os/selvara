# sddm: following a new Debian version

This is Debian's sddm, rebuilt with two more patches:

- `debian/patches/distro-0001-release-vt-before-exec.patch` (ADR-0433) gives
  the Wayland session's VT back to the kernel's automatic switching before
  sddm-helper runs the session, so the kernel's acquire signal
  (SIGRTMAX - 1) cannot end the session as it starts.
- `debian/patches/distro-0003-bound-vt-wait.patch` (ADR-0862) waits for the switch to the session's VT
  for 2 s at most instead of as long as the kernel takes.
- `debian/patches/distro-0002-wayland-greeter-fallback.patch` (ADR-0520)
  uses the X11 greeter when the remembered session is an X11 session and
  when the Wayland greeter fails, instead of a black screen or a loop.

Nothing of upstream is kept in the
repository: `debian/upstream-tarball.conf` names Debian's orig tarball and
its SHA256, and `build/scripts/build-packages.sh sddm` downloads it into
`out/cache/upstream/` and unpacks it into `upstream/` of the rendered tree.

Today: Debian 13's sddm 0.21.0+git20250502.4fe234b-2.

The binary packages keep Debian's names (`sddm`, `sddm-theme-*`): live-config
configures the live autologin only when the package `sddm` is installed,
and kde-config-sddm and @DISTRO_ID@-base depend on it. The version,
`0.21.0+git20250502.4fe234b+@DISTRO_ID@1`, sorts above every Debian revision
of the same snapshot (`-2`, `-2+deb13u1`, ...), so a Debian update of sddm
does not replace this package by itself: when Debian publishes one (check
`apt-cache policy sddm` in the build container, and the Debian security
tracker), rebase on it at once.

## Steps for a new Debian version

1. Inside the build container (add `deb-src` to the suite first):
   `apt-cache policy sddm` and `apt-get source --download-only sddm`.
   Unpack its `debian.tar.xz`.
2. Put the orig tarball's URL in the Debian pool and its SHA256 from the
   `.dsc` in `debian/upstream-tarball.conf`.
3. Replace everything in `debian/` with Debian's new `debian/`, except
   `changelog` (add Debian's new entries under ours and a new entry of ours
   on top, with the new upstream version and `+@DISTRO_ID@1`),
   `control` (carry over Debian's changes; keep our header comment,
   `Maintainer`, `quilt` in Build-Depends, no `Vcs-*`), `rules` (keep the
   `--sourcedirectory=upstream` and quilt lines), `source/format`
   (`3.0 (native)`), `upstream-tarball.conf`, `README.source` and our patches,
   whose lines stay last in `debian/patches/series`. Leave out `watch`,
   `salsa-ci.yml`, `upstream/` and `TODO`.
4. Refresh our patches against the new version:

       mkdir /tmp/sddm && cd /tmp/sddm
       tar -xf sddm_<version>.orig.tar.gz --strip-components=1
       cp -r <repo>/forks/sddm/debian/patches patches
       export QUILT_PATCHES=patches
       quilt push -a          # stops at the first patch that does not apply
       # fix the rejects by hand, then:
       quilt refresh

   If upstream has fixed the race itself (the child no longer leaves the
   VT in VT_PROCESS mode when it runs exec()), drop distro-0001; if it
   also falls back from a failed Wayland greeter to a working one, drop
   distro-0002. Without patches, drop this fork: install Debian's package
   again.
5. `DEB_BUILD_OPTIONS=parallel=4 build/scripts/build-packages.sh build sddm`,
   `build/scripts/build-packages.sh lint sddm`, then the live boot loop
   (`tests/vm/test-live-loop.sh`, ADR-0433) on a new ISO, and on an
   installed system the Wayland login screen, a login and logout, and the
   fallback (a `CompositorCommand=/bin/false` drop-in in /etc/sddm.conf.d
   gives the X11 login screen).

Only the `sddm` binary package is built. Debian's theme packages
(sddm-theme-*) are removed from debian/control and their files are listed
in debian/not-installed: we ship our own theme (it provides sddm-theme),
and building Debian's themes from our repository in a higher version made
APT choose sddm-theme-debian-maui and its desktop-base dependency, which
selvara-base conflicts with. Keep them out at every rebase.
