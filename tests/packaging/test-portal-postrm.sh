#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The portal entry's diversion in the postrm of <id>-desktop: removing or
# aborting gives the original back only when the diversion is this package's,
# and never deletes a file that is not ours. The postrm's block is run
# against a temporary tree and a temporary dpkg-divert database.
# Usage: tests/packaging/test-portal-postrm.sh
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
id=selvara
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
fails=0 checks=0
check() { local what="$1"; shift; checks=$((checks + 1)); if "$@"; then echo "  ok    ${what}"; else fails=$((fails + 1)); echo "  FAIL  ${what}"; fi; }

mkdir -p "${T}/admin" "${T}/bin" "${T}/apps"
: > "${T}/admin/diversions"; : > "${T}/admin/status"
cat > "${T}/bin/dpkg-divert" <<EOS
#!/usr/bin/env bash
exec /usr/bin/dpkg-divert --admindir "${T}/admin" "\$@"
EOS
chmod +x "${T}/bin/dpkg-divert"
portal="${T}/apps/org.freedesktop.impl.portal.desktop.kde.desktop"

sed "s/@DISTRO_ID@/${id}/g" "${root}/packages/distro-base/debian/@DISTRO_ID@-desktop.postrm" \
    | sed -n '/portal-begin/,/portal-end/p' \
    | sed "1i portal=${portal}" | sed 's|^    portal=/usr/share.*$|    :|' > "${T}/block.sh"
grep -q "portal=${portal}" "${T}/block.sh" || { echo "block not found"; exit 1; }
run() { PATH="${T}/bin:${PATH}" bash -e "${T}/block.sh" >/dev/null 2>&1; }
reset() { rm -f "${portal}" "${portal}.kde"; : > "${T}/admin/diversions"; }

echo "our diversion: ours goes, the original comes back"
reset
printf 'original\n' > "${portal}"
PATH="${T}/bin:${PATH}" dpkg-divert --package ${id}-desktop --add --rename --divert "${portal}.kde" "${portal}" >/dev/null
printf 'ours\n' > "${portal}"
run
check "the original is back" test "$(cat "${portal}")" = original
check "the diversion is gone" test -z "$(PATH="${T}/bin:${PATH}" dpkg-divert --listpackage "${portal}")"

echo "no diversion: the file is not touched"
reset
printf 'original\n' > "${portal}"
run
check "the file is still there" test "$(cat "${portal}")" = original

echo "somebody else's diversion: nothing is touched"
reset
printf 'theirs\n' > "${portal}"
PATH="${T}/bin:${PATH}" dpkg-divert --package other-package --add --rename --divert "${portal}.kde" "${portal}" >/dev/null
printf 'x\n' > "${portal}"
run
check "the file is still there" test "$(cat "${portal}")" = x
check "the diversion is still theirs" test "$(PATH="${T}/bin:${PATH}" dpkg-divert --listpackage "${portal}")" = other-package

echo "our diversion, but the original is not where it was put"
reset
printf 'original\n' > "${portal}"
PATH="${T}/bin:${PATH}" dpkg-divert --package ${id}-desktop --add --rename --divert "${portal}.kde" "${portal}" >/dev/null
rm -f "${portal}.kde"
printf 'ours\n' > "${portal}"
run
check "our entry stays rather than leave no file" test "$(cat "${portal}")" = ours
check "the diversion is gone" test -z "$(PATH="${T}/bin:${PATH}" dpkg-divert --listpackage "${portal}")"

echo
echo "${checks} checks, ${fails} failed"
(( fails == 0 ))
