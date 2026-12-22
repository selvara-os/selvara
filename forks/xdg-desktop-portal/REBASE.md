# xdg-desktop-portal: following a new Debian version

This is Debian's xdg-desktop-portal, rebuilt with one more patch:

- `debian/patches/distro-0001-reject-invalid-handle-token.patch` is upstream
  commit 10e712e (PR #1748, "utils: Add xdp_is_valid_token function",
  released in 1.21.0): a method that exports a Request object checks the
  caller's `handle_token` and answers `org.freedesktop.portal.Error.InvalidArgument`
  when it is empty or not valid in a D-Bus object path. 1.20.3 exported the
  request with that path anyway, failed the GLib assertion
  `g_variant_is_object_path (object_path)` and crashed with SIGSEGV, losing
  every pending request of every app (docs/research/portal-flatpak-crashes.md).
  No 1.20.x release has it (1.20.4 only adds the trash fix of CVE-2026-40354).

Upstream PR #1720 (app-info: check that `g_initable_new` succeeds, issue
#1718) is already in 1.20.3 (commit 26315a7, released in 1.20.2): nothing
to carry for it.

Nothing of upstream is kept in the repository: `debian/upstream-tarball.conf`
names Debian's orig tarball and its SHA256, and
`build/scripts/build-packages.sh xdg-desktop-portal` downloads it into
`out/cache/upstream/` and unpacks it into `upstream/` of the rendered tree.

Today: Debian 13's xdg-desktop-portal 1.20.3+ds-1.

The binary package keeps Debian's name (`xdg-desktop-portal`): Flatpak,
xdg-desktop-portal-kde, xdg-desktop-portal-gtk and plasma-workspace depend
on it. Only that binary package is built: `xdg-desktop-portal-dev` and
`xdg-desktop-portal-tests` (interfaces, pkg-config file, installed tests)
stay Debian's; their dependencies on `xdg-desktop-portal` are unversioned,
so they install beside ours. The version, `1.20.3+ds+@DISTRO_ID@1`, sorts
above every Debian revision of the same release (`-1`, `-1+deb13u1`, `-2`)
and below the next upstream release.

## The held stack

`xdg-desktop-portal` is a held source (ADR-0711). The held pin must name our
version, not Debian's, or the 990 pin keeps Debian's 1.20.3+ds-1:
`build/scripts/held-stack.py` pins the version from our own archive when it
is newer than the installed one, and the pin in
`packages/distro-base/apt/@DISTRO_ID@-held-stack.pref` reads
`1.20.3+ds+@DISTRO_ID@1`. APT reads the preferences once, before a
transaction: on a system that still has the older file, the update that
brings the new `@DISTRO_ID@-base` installs the new pin, and the next update
check offers this package (two updates; see the ADR-0711 correction).

## Steps for a new Debian version

1. Inside the build container (add `deb-src` to the suite first):
   `apt-cache policy xdg-desktop-portal` (trixie, trixie-security,
   trixie-backports) and `apt-get source --download-only xdg-desktop-portal`.
   Unpack its `debian.tar.xz`.
2. Put the orig tarball's URL in the Debian pool and its SHA256 from the
   `.dsc` in `debian/upstream-tarball.conf`.
3. Replace everything in `debian/` with Debian's new `debian/`, except
   `changelog` (add Debian's new entries under ours and a new entry of ours
   on top, with the new Debian upstream version and `+@DISTRO_ID@1`),
   `control` (carry over Debian's changes; keep our header comment,
   `Maintainer`, `quilt` in Build-Depends, only the `xdg-desktop-portal`
   binary package, no `Build-Depends-Indep`, no `Vcs-*`), `rules` (keep the
   `--sourcedirectory=upstream`, quilt and `--destdir=debian/tmp` lines),
   `not-installed` (keep the -dev files), `xdg-desktop-portal.docs`
   (`upstream/NEWS.md`), `source/format` (`3.0 (native)`),
   `upstream-tarball.conf`, `README.source` and our patch, whose line stays
   last in `debian/patches/series`. Leave out `watch`, `gbp.conf`,
   `salsa-ci.yml`, `upstream/`, `tests/` and the -dev and -tests files.
4. Refresh our patch against the new version:

       mkdir /tmp/xdp && cd /tmp/xdp
       tar -xf xdg-desktop-portal_<version>.orig.tar.xz --strip-components=1
       cp -r <repo>/forks/xdg-desktop-portal/debian/patches patches
       export QUILT_PATCHES=patches
       quilt push -a          # stops at the first patch that does not apply
       quilt refresh

   From 1.21.0 on upstream has the fix: drop distro-0001, and without
   patches drop this fork and install Debian's package again (remove the
   held pin's version from the pref at the same time).
5. `build/scripts/build-packages.sh build xdg-desktop-portal` (the build
   runs upstream's test suite, including the invalid token tests),
   `build/scripts/build-packages.sh lint xdg-desktop-portal`, then on an
   installed system: the invalid token call answers an error and the
   portal stays up

       gdbus call --session --dest org.freedesktop.portal.Desktop \
         --object-path /org/freedesktop/portal/desktop \
         --method org.freedesktop.portal.OpenURI.OpenURI "" \
         "https://example.org" "{'handle_token': <'tok-en'>}"

   and the file chooser, OpenURI, screen sharing and the application
   chooser still work from a Flatpak app (`tests/vm/portal-check.sh`).
6. Regenerate the held stack's pref on the tested system
   (`build/scripts/held-stack.py`).
