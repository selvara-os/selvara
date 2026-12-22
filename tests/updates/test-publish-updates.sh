#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# build/scripts/publish-updates.sh (ADR-0420, ADR-0441), without a VM. Each
# line is a check; the refusals are shown on a deliberately broken case:
#   good          the three suites of this test site (UPDATES_STATE_DIR) are
#                 signed with the test key (ADR-0723), verify with it, carry
#                 no Valid-Until, and the pack matches its SHA-256
#   wrong-key     any key in RELEASE_GNUPGHOME for a test site is refused, the
#                 release key first of all, and nothing is written
#   dev-key       the development key directory is refused
#   site-size     a site over the size limit fails
#   file-size     a file over the file limit fails
#   nightly-older a nightly package older than the Beta's fails
#   old-builds    builds past the retention rule are removed
# BROKEN=wrong-key shows the wrong-key check failing on a broken case.
# The release key is never read; the wrong key lives in a throwaway
# directory under out/test/updates/.
# Usage: tests/updates/test-publish-updates.sh
# shellcheck disable=SC2317
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

ROOT="${OUT_DIR}/test/updates"
PUBLISH="${REPO_ROOT}/build/scripts/publish-updates.sh"
DEBS="${OUT_DIR}/test/nightly-channel/debs"
# Every site of this test is a test site: the test key signs it.
"${REPO_ROOT}/build/scripts/test-key.sh" ensure >/dev/null
SHIPPED="$("${REPO_ROOT}/build/scripts/test-key.sh" public)"
# Made-up packages, not a release: the publish-time check is skipped (logged).
export PUBCHECK_SKIP="tests/updates/test-publish-updates.sh: synthetic test packages"
failures=0

rm -rf "${ROOT}"
install -d "${ROOT}"
if [[ ! -d "${DEBS}/nightly1" ]]; then
    "${REPO_ROOT}/build/scripts/container.sh" run tests/vm/nightly/make-debs.sh
fi

pass() { printf 'PASS %s\n' "$1"; }
fail() { printf 'FAIL %s\n' "$1"; failures=$((failures + 1)); }

# expect_refusal NAME PATTERN COMMAND...: the command must fail and its
# output must name the reason.
expect_refusal() {
    local name="$1" pattern="$2" out
    shift 2
    if out="$("$@" 2>&1)"; then
        printf '%s\n' "${out}" | tail -n 5
        fail "${name}: succeeded, but must be refused"
    elif grep -Eq "${pattern}" <<<"${out}"; then
        pass "${name}: refused (${pattern})"
    else
        printf '%s\n' "${out}" | tail -n 5
        fail "${name}: failed for another reason"
    fi
}

new_state() {
    local state="${ROOT}/state-$1"
    rm -rf "${state}"
    UPDATES_STATE_DIR="${state}" "${PUBLISH}" add beta "${DEBS}/beta1" 2>/dev/null
    UPDATES_STATE_DIR="${state}" UPDATES_STAMP=20261115T000001Z "${PUBLISH}" add nightly "${DEBS}/nightly1" 2>/dev/null
    printf '%s\n' "${state}"
}

# good
state="$(new_state good)"
UPDATES_STATE_DIR="${state}" "${PUBLISH}" build 2>/dev/null
site="${ROOT}/site-good"
install -d "${site}"
if (cd "${state}/release" && sha256sum --check --strict --quiet site.tar.gz.sha256); then pass "good: the pack matches its SHA-256"; else fail "good: SHA-256"; fi
tar -xzf "${state}/release/site.tar.gz" -C "${site}"
for suite in stable "${DISTRO_RELEASE_CODENAME}-beta" "${DISTRO_RELEASE_CODENAME}-nightly"; do
    if gpgv --keyring "${SHIPPED}" "${site}/dists/${suite}/InRelease" >/dev/null 2>&1 \
        && gpgv --keyring "${SHIPPED}" "${site}/dists/${suite}/Release.gpg" "${site}/dists/${suite}/Release" >/dev/null 2>&1 \
        && ! grep -q '^Valid-Until:' "${site}/dists/${suite}/Release"; then
        pass "good: ${suite} verifies with the test key, no Valid-Until"
    else
        fail "good: ${suite}"
    fi
done

# wrong-key
wrong="${ROOT}/wrong-gnupg"
install -d -m 0700 "${wrong}"
gpg --homedir "${wrong}" --batch --passphrase '' --quick-gen-key "throwaway@example.invalid" ed25519 sign never >/dev/null 2>&1
state="$(new_state wrong)"
# BROKEN=wrong-key hands no key at all, so the check must then fail.
[[ "${BROKEN:-}" == wrong-key ]] && wrong=""
expect_refusal wrong-key 'signed only with the test key' env RELEASE_GNUPGHOME="${wrong}" UPDATES_STATE_DIR="${state}" "${PUBLISH}" build
expect_refusal release-key 'signed only with the test key' env RELEASE_GNUPGHOME="${DEV_STATE_DIR}/release-gnupg" UPDATES_STATE_DIR="${state}" "${PUBLISH}" build
if [[ ! -e "${state}/release/site.tar.gz" ]]; then pass "wrong-key: nothing was packed"; else fail "wrong-key: a pack exists"; fi
gpgconf --homedir "${ROOT}/wrong-gnupg" --kill gpg-agent 2>/dev/null || true

# dev-key
if [[ -d "${DEV_STATE_DIR}/gnupg" ]]; then
    expect_refusal dev-key 'signed only with the test key' env RELEASE_GNUPGHOME="${DEV_STATE_DIR}/gnupg" UPDATES_STATE_DIR="${state}" "${PUBLISH}" build
fi

# site-size and file-size
state="$(new_state size)"
expect_refusal site-size 'over the limit of 1000' env UPDATES_MAX_SITE_BYTES=1000 UPDATES_STATE_DIR="${state}" "${PUBLISH}" build
expect_refusal file-size 'files over 1000 bytes' env UPDATES_MAX_FILE_BYTES=1000 UPDATES_STATE_DIR="${state}" "${PUBLISH}" build

# nightly-older: the nightly suite holds the Beta's own older packages
state="${ROOT}/state-older"
rm -rf "${state}"
UPDATES_STATE_DIR="${state}" "${PUBLISH}" add beta "${DEBS}/beta2" 2>/dev/null
UPDATES_STATE_DIR="${state}" UPDATES_STAMP=20261115T000001Z "${PUBLISH}" add nightly "${DEBS}/beta1" 2>/dev/null
expect_refusal nightly-older 'is older than the beta' env UPDATES_STATE_DIR="${state}" "${PUBLISH}" build

# old-builds: stable and beta keep two builds, nightly five days
state="${ROOT}/state-old"
rm -rf "${state}"
for n in 1 2 3; do
    UPDATES_STATE_DIR="${state}" UPDATES_NOW="2026-11-0${n} 12:00:00 UTC" "${PUBLISH}" add beta "${DEBS}/beta1" 2>/dev/null
done
for n in 1 2 3 4 5 6 7 8; do
    UPDATES_STATE_DIR="${state}" UPDATES_NOW="2026-11-0${n} 12:00:00 UTC" "${PUBLISH}" add nightly "${DEBS}/nightly1" 2>/dev/null
done
beta_builds="$(find "${state}/builds/beta" -mindepth 1 -maxdepth 1 | wc -l)"
nightly_builds="$(find "${state}/builds/nightly" -mindepth 1 -maxdepth 1 | sort | sed 's#.*/##' | tr '\n' ' ')"
if [[ "${beta_builds}" == 2 ]]; then pass "old-builds: beta keeps 2 builds"; else fail "old-builds: beta has ${beta_builds}"; fi
if [[ "${nightly_builds}" == "20261103T120000Z 20261104T120000Z 20261105T120000Z 20261106T120000Z 20261107T120000Z 20261108T120000Z " ]]; then
    pass "old-builds: nightly keeps the last 5 days"
else
    fail "old-builds: nightly has ${nightly_builds}"
fi

(( failures == 0 )) || { printf '%s checks failed\n' "${failures}"; exit 1; }
printf 'all checks passed\n'
