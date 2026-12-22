# Calamares partition plugin headers

Unchanged copies of the headers of Calamares' `partition` module
(`src/modules/partition/` in the release tarball `calamares-3.3.14.tar.gz`,
the source of Debian trixie's `calamares 3.3.14-1`), GPL-3.0-or-later with
the copyright notices in each file.

The Disk page (ADR-0410) links the partition plugin that the `calamares`
package installs (`libcalamares_viewmodule_partition.so`, built as a shared
library with every class exported) and calls its classes through these
headers. They must come from the same release as the installed plugin:
`disk/CMakeLists.txt` stops the build when the installed Calamares has
another version, and the package depends on `calamares (>= 3.3.14),
calamares (<< 3.3.15~)`.

When Debian moves to another Calamares release: copy the same files from
the new release (`Config.h`, `core/{BootLoaderModel,DeviceModel,
DirFSRestrictLayout,KPMHelpers,OsproberEntry,PartUtils,PartitionActions,
PartitionCoreModule,PartitionInfo,PartitionLayout,PartitionModel}.h`,
`jobs/PartitionJob.h`, `gui/PartitionPage.h`), compare the functions of
`gui/ChoicePage.cpp` that `DiskChoice::apply()` follows, and update the
version in `disk/CMakeLists.txt` and `debian/control`.
