#!/usr/bin/env bash
# shellcheck disable=SC2034
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The undoing of a failed nvidia-595 change (ADR-0949): save_595 and undo_595
# of driver-install, taken out of the script and run against stand-ins for
# dpkg, apt and the rings helper in a temporary directory. A failed change
# never schedules a going back; it is undone completely (exit 10) or, when
# that cannot be shown, the ring is offered (exit 11) and nothing else is
# touched: no unrelated package is purged, nothing is purged that apt says
# would take other packages along, files and versions that were there before
# come back as they were, and success is claimed only when all of it was
# compared.
# Usage: tests/drivers/test-undo-595.sh
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
id=selvara
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
fails=0 checks=0
check() { local what="$1"; shift; checks=$((checks + 1)); if "$@"; then echo "  ok    ${what}"; else fails=$((fails + 1)); echo "  FAIL  ${what}"; fi; }

mkdir -p "${T}/bin" "${T}/libexec" "${T}/etc"
sed "s/@DISTRO_ID@/${id}/g" "${root}/packages/distro-base/drivers/driver-install" \
    | awk '/^(installed_packages|installed_versions|save_595|undo_595)\(\) \{/,/^}/ { print }' > "${T}/functions.sh"
grep -q '^undo_595()' "${T}/functions.sh" || { echo "undo_595 not found"; exit 1; }
grep -q '^save_595()' "${T}/functions.sh" || { echo "save_595 not found"; exit 1; }

cat > "${T}/bin/dpkg-query" <<EOS
#!/usr/bin/env bash
while read -r name version; do echo "ii \${name} \${version}"; done < "${T}/installed"
EOS
cat > "${T}/bin/apt-mark" <<EOS
#!/usr/bin/env bash
cat "${T}/holds"
EOS
cat > "${T}/bin/dpkg" <<EOS
#!/usr/bin/env bash
case "\$1" in
    --audit) cat "${T}/audit" 2>/dev/null || true ;;
esac
exit 0
EOS
cat > "${T}/bin/apt-get" <<EOS
#!/usr/bin/env bash
args=("\$@")
names() { for p in "\${args[@]}"; do case "\${p}" in -*|purge|install) ;; *) echo "\${p}" ;; esac; done; }
case " \${args[*]} " in
    *" check "*) exit "\${FAKE_CHECK_RC:-0}" ;;
    *" -s purge "*) for p in \$(names); do echo "Remv \${p} [1]"; done; for p in \${FAKE_SIM_EXTRA:-}; do echo "Remv \${p} [1]"; done ;;
    *" purge "*) [[ -z "\${FAKE_NO_PURGE:-}" ]] || exit 1
        for p in \$(names); do grep -v "^\${p} " "${T}/installed" > "${T}/installed.new" || true; mv "${T}/installed.new" "${T}/installed"; done ;;
    *" install "*) [[ -z "\${FAKE_NO_INSTALL:-}" ]] || exit 1
        for p in \$(names); do n="\${p%%=*}"; v="\${p#*=}"
            grep -v "^\${n} " "${T}/installed" > "${T}/installed.new" || true; mv "${T}/installed.new" "${T}/installed"; echo "\${n} \${v}" >> "${T}/installed" ; done ;;
esac
exit 0
EOS
cat > "${T}/libexec/rings" <<EOS
#!/usr/bin/env bash
echo "rings \$* (PKEXEC_UID=\${PKEXEC_UID:-unset})" >> "${T}/calls"
[[ -z "\${FAKE_OFFER_FAILS:-}" ]]
EOS
cat > "${T}/libexec/kernel-policy" <<EOS
#!/usr/bin/env bash
echo "kernel-policy \$*" >> "${T}/calls"
EOS
chmod +x "${T}/bin/"* "${T}/libexec/"*

# run: a change that failed after it added nvidia-open and the pin, and
# removed Debian's kernel module. EXTRA: shell code that changes the state
# further, as a transaction or somebody else could have.
run() {
    local extra="${1:-:}"
    printf 'bash 5\nlibc6 2\nnvidia-kernel-dkms 550\n' > "${T}/installed"
    : > "${T}/holds"; : > "${T}/calls"; rm -f "${T}/audit"
    printf 'old modprobe\n' > "${T}/etc/modprobe.conf"
    rm -f "${T}/etc/udev.rules"
    (
        export PATH="${T}/bin:${PATH}"
        export PKEXEC_UID=1000
        libexec="${T}/libexec"
        RINGS_TAKEN=ring-20261213-120000
        config_595="${T}/etc/prefs ${T}/etc/modprobe.conf ${T}/etc/udev.rules"
        note() { echo "$*" >> "${T}/calls"; }
        # shellcheck disable=SC1091
        . "${T}/functions.sh"
        config_595="${T}/etc/prefs ${T}/etc/modprobe.conf ${T}/etc/udev.rules"
        save_dir_made="$(mktemp -d)"
        save_595 "${save_dir_made}"
        trap undo_595 EXIT
        # The change: its own packages (the plan's), the keyring, files.
        # shellcheck disable=SC2154
        printf 'nvidia-open\n' >> "${save_dir}/ours"
        printf 'bash 5\nlibc6 2\nnvidia-open 595\nnvidia-driver-pinning-595 595-1\n' > "${T}/installed"
        printf 'new modprobe\n' > "${T}/etc/modprobe.conf"
        printf 'rules\n' > "${T}/etc/udev.rules"
        printf 'prefs\n' > "${T}/etc/prefs"
        eval "${extra}"
        (exit 1)
    ) >/dev/null 2>&1
}
installed() { sort "${T}/installed" | tr '\n' ',' ; }
called() { grep -q "$1" "${T}/calls"; }
not_called() { ! grep -q "$1" "${T}/calls"; }

echo "a failed change that can be undone"
rc=0; run || rc=$?
check "exit status 10" test "${rc}" = 10
check "its packages are gone, Debian's kernel module is back" test "$(installed)" = "bash 5,libc6 2,nvidia-kernel-dkms 550,"
check "a configuration file that was there before is as it was" test "$(cat "${T}/etc/modprobe.conf")" = "old modprobe"
check "files that were not there are gone" test ! -e "${T}/etc/udev.rules" -a ! -e "${T}/etc/prefs"
check "nothing is scheduled and nothing is offered" not_called "rings schedule\|rings offer"
check "the kernel hold is released" called "kernel-policy release"

echo "a package the change did not add is left alone"
rc=0; run 'echo "unrelated 1" >> "${T}/installed"' || rc=$?
check "exit status 11" test "${rc}" = 11
check "the unrelated package is still there" grep -q '^unrelated 1' "${T}/installed"
check "the ring is offered, with the pkexec environment cleared for it" called "rings offer ring-20261213-120000 (PKEXEC_UID=unset)"
check "nothing is scheduled" not_called "rings schedule"

echo "purging would take other packages along"
rc=0; FAKE_SIM_EXTRA="gnome-something" run || rc=$?
check "exit status 11" test "${rc}" = 11
check "the change's packages were not purged" grep -q '^nvidia-open 595' "${T}/installed"
check "the ring is offered" called "rings offer"

echo "the purge fails"
rc=0; FAKE_NO_PURGE=1 run || rc=$?
check "exit status 11" test "${rc}" = 11

echo "a package comes back at its old version"
rc=0; run 'sed -i "s/^libc6 2/libc6 3/" "${T}/installed"' || rc=$?
check "exit status 10" test "${rc}" = 10
check "libc6 is at the old version again" grep -q '^libc6 2$' "${T}/installed"
rc=0; FAKE_NO_INSTALL=1 run 'sed -i "s/^libc6 2/libc6 3/" "${T}/installed"' || rc=$?
check "when it cannot be put back: exit status 11" test "${rc}" = 11

echo "a hold that was not there"
rc=0; run 'echo nvidia-open > "${T}/holds"' || rc=$?
check "exit status 11" test "${rc}" = 11

echo "dpkg or apt complain after the undoing"
rc=0; run 'echo half > "${T}/audit"' || rc=$?
check "dpkg audit: exit status 11" test "${rc}" = 11
rc=0; FAKE_CHECK_RC=100 run || rc=$?
check "apt check: exit status 11" test "${rc}" = 11

echo "the way back cannot be offered"
rc=0; FAKE_OFFER_FAILS=1 FAKE_NO_PURGE=1 run || rc=$?
check "still exit status 11, and it says so" test "${rc}" = 11 && called "could not be offered"

echo "a successful run"
rc=0; (
    export PATH="${T}/bin:${PATH}"; libexec="${T}/libexec"; RINGS_TAKEN=x
    note() { :; }
    # shellcheck disable=SC1091
    . "${T}/functions.sh"
    trap undo_595 EXIT
    true
) >/dev/null 2>&1 || rc=$?
check "the trap leaves a success alone" test "${rc}" = 0

echo
echo "${checks} checks, ${fails} failed"
(( fails == 0 ))
