# @DISTRO_BRAND@ Files: moving to a new Dolphin release

@DISTRO_BRAND@ Files is Dolphin, KDE's file manager, built from the upstream
release tarball with a quilt patch series (docs/brief.md 5.11). Nothing of
upstream is kept in the repository: `debian/upstream-tarball.conf` names the
tarball and its SHA256, and `build/scripts/build-packages.sh dolphin`
downloads it into `out/cache/upstream/`, unpacks it into `upstream/` of the
rendered tree and builds the package `@DISTRO_ID@-files`.

Today: Dolphin 25.04.3, the release Debian 13 ships as dolphin
4:25.04.3-1+deb13u1.

## What is where

- `debian/patches/series`: Debian's patches of that dolphin version first,
  unchanged (upstream fixes and the CVE-2026-41525 fix), then ours,
  `distro-NNNN-*.patch`, each with a DEP-3 header saying what it does.
- `po/<lang>/@DISTRO_ID@-files.po`: the translations of every string our
  patches add (their catalogue is `@DISTRO_ID@-files`, so upstream's
  `dolphin.po` stays untouched). `debian/rules` copies them into
  `upstream/po/<lang>/`, where upstream's `ki18n_install(po)` installs them.
- `debian/control`: `@DISTRO_ID@-files` conflicts with, replaces and
  provides `dolphin` (versioned, so `dolphin-plugins` and the other packages
  that depend on dolphin are satisfied) and replaces `dolphin-data`. The
  version control plugin library `libdolphinvcs6` stays Debian's package
  of the same upstream release.
- Patches and the po files go through the branding render like every
  package: `@DISTRO_ID@`, `@DISTRO_BRAND@` and the other tokens are replaced
  before quilt applies them.

## The look (distro-0029-restyle.patch)

Almost all drawing is in the new files under `src/distro/`: a proxy style
(`distrostyle.cpp`), the animation-level rules (`distromotion.h`), colours,
the empty state and the accent-tinted sidebar pictures. The style finds what
to draw by class and object names (`KItemListContainerViewport`,
`PlacesPanel`, `DolphinTabBar`, `mainToolBar`, the `view_mode` action):
check them after a move. The rest are short hooks in upstream files.

`distro-0030-temporary.patch` adds `src/distro/distrotemporary.*` (what
Files shows of the Temporary folder) and hooks in the views, the sidebar, the
context menu, Quick Look and the main window.

## Steps for a new release

1. Find the release Debian ships (inside the build container):
   `apt-cache policy dolphin` and `apt-get source --download-only dolphin`
   (add a `deb-src` line for the suite first). Unpack its
   `debian.tar.xz`.
2. Put the release URL and SHA256 in `debian/upstream-tarball.conf`. The
   SHA256 must equal the one of Debian's `.orig.tar.xz` in the `.dsc`.
3. Replace Debian's patches in `debian/patches/` and their lines in
   `series` with the ones of the new Debian version. Keep our
   `distro-*.patch` lines last.
4. Compare Debian's new `debian/control` Build-Depends and `.install`
   files with ours and carry the changes over (ours leave out
   `libkf6doctools-dev`, `libkf6userfeedback-dev`, the handbook, the icons
   `org.kde.dolphin.*` and the files of `libdolphinvcs6`/`libdolphinvcs-dev`;
   see `debian/not-installed`). Update the versions in `Provides` and in the
   `libdolphinvcs6` dependencies (Build-Depends and Depends).
5. Refresh our patches against the new release:

       mkdir /tmp/files && cd /tmp/files
       tar -xf dolphin-X.Y.Z.tar.xz --strip-components=1
       cp -r <repo>/forks/dolphin/debian/patches patches
       export QUILT_PATCHES=patches
       quilt push -a          # stops at the first patch that does not apply
       # fix the rejects by hand, then:
       quilt refresh
       quilt push -a          # until every patch applies

   The patches contain `@DISTRO_..@` tokens; they apply unrendered because
   the context lines are upstream code. Copy the refreshed patches back.
6. Look again for new user-visible strings that name Dolphin or KDE
   (`grep -rn '"[^"]*Dolphin' src --include='*.cpp'`) and for new settings
   pages or network features: the User Feedback page stays out (the build
   disables KUserFeedback), nothing may reach the network unless the user
   asks.
7. Add a `debian/changelog` entry, build with
   `build/scripts/build-packages.sh dolphin`, run
   `build/scripts/build-packages.sh lint dolphin` (no errors) and
   `make lint-strings`.
8. Check the window, About, the settings dialog and the sidebar with
   `tests/gpu/grab-windows.cpp` in both themes.

## Menu and selection (distro-0034-grouped-menu.patch, distro-0035-picture-frame.patch)

`distro-0034` moves the rarer entries of the right-click menu into Organize and
More; it touches only `src/dolphincontextmenu.cpp`. `distro-0035` draws the
ground of a selected picture around the picture itself, in
`src/kitemviews/kstandarditemlistwidget.cpp`. After a rebase, open the menu on a
file, on several files and on an empty place, and select a wide picture.
