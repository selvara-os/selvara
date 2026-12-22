#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Settings > Users: the two helpers, without root. The password helper is run
# against a fake `passwd` that behaves like the real one on a terminal; the
# users helper is run with uses it must refuse.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
fail=0

check() {
    local name="$1" want="$2" got="$3"
    if [[ "${want}" == "${got}" ]]; then
        printf 'ok   %s\n' "${name}"
    else
        printf 'FAIL %s: wanted %s, got %s\n' "${name}" "${want}" "${got}"
        fail=1
    fi
}

# A fake passwd: current password "right", the new one must be at least 8
# letters; it asks the way the real one does.
cat >"${work}/passwd" <<'PY'
#!/usr/bin/env python3
import getpass, sys
print("Changing password for tester.")
current = getpass.getpass("Current password: ")
if current != "right":
    print("passwd: Authentication failure")
    sys.exit(10)
new = getpass.getpass("New password: ")
if len(new) < 8:
    print("BAD PASSWORD: The password is shorter than 8 characters")
    sys.exit(11)
again = getpass.getpass("Retype new password: ")
sys.exit(0 if again == new else 12)
PY
chmod +x "${work}/passwd"
export SELVARA_PASSWD="${work}/passwd"

helper="${root}/packages/distro-base/users/password-helper"
run_password() {
    local code=0
    printf '%s\n%s\n' "$1" "$2" | python3 -I "${helper}" 2>"${work}/err" || code=$?
    printf '%s' "${code}"
}
check "password changed" 0 "$(run_password right longenough)"
check "wrong current password" 2 "$(run_password wrong longenough)"
check "new password refused" 3 "$(run_password right short)"
reason=1
grep -q "shorter than 8" "${work}/err" && reason=0
check "refusal reason on stderr" 0 "${reason}"
check "empty password" 1 "$(run_password '' x)"

users="${root}/packages/distro-base/users/users-helper"
check "no arguments" 2 "$(bash "${users}" >/dev/null 2>&1 || echo $?)"
check "unknown action" 2 "$(PKEXEC_UID=1000 bash "${users}" shell on >/dev/null 2>&1 || echo $?)"
check "no pkexec user" 2 "$(env -u PKEXEC_UID bash "${users}" autologin on >/dev/null 2>&1 || echo $?)"
check "root refused" 2 "$(PKEXEC_UID=0 bash "${users}" autologin on >/dev/null 2>&1 || echo $?)"
check "system account refused" 2 "$(PKEXEC_UID=100 bash "${users}" autologin on >/dev/null 2>&1 || echo $?)"
check "bad mode" 2 "$(PKEXEC_UID=1000 bash "${users}" autologin maybe >/dev/null 2>&1 || echo $?)"
exit "${fail}"
