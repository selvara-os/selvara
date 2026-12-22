#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The corner check (make lint-corners, Nightly 3 Block 1 item 6): every
# Settings page and every panel of the corner gallery (each control of the
# design system on the window, on a card and on glass as in the shell's
# popups) is drawn in the dark and the light theme; each rounded control is
# put in its normal, hover and pressed state, and the anti-aliased pixels of
# its corners are compared with what lies behind it (corner-probe.cpp).
# Fails on any corner pixel that is not a blend of the background and the
# control's own colours.
#
# Usage: check.sh            (or make lint-corners)
# Environment:
#   CORNER_THEMES="dark light"   themes
#   CORNER_PAGES=all             Settings pages (module ids without the
#                                kcm_<id>_ prefix), "all" or "none"
#   CORNER_PANELS="window card glass desktop"   panels of the corner gallery
#   CORNER_STATES=normal,hover,pressed
#   CORNER_RENDER="opengl software"     Qt Quick renderers: OpenGL (Mesa,
#                                drawn by the processor) and Qt's software
#                                renderer; "gpu" adds this computer's NVIDIA
#                                card (its windows open briefly on the
#                                desktop, so it is not in the default)
#   CORNER_SCALES="1 1.25"      screen scale factors (QT_SCALE_FACTOR): the
#                                whole and a fractional one, where the
#                                pieces of a widget-style frame meet between
#                                pixels
#   CORNER_DEBS=DIR              the packages to test (default: the newest
#                                of out/packages for design, settings,
#                                artwork and fonts)
#   CORNER_OUT=DIR               report and crops (default out/corners)
# Runs in its own image (Containerfile here), built on first use; no screen,
# no virtual machine.
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../../build/scripts/lib.sh"
load_config

HERE="${REPO_ROOT}/tests/design/corners"
IMAGE="localhost/${DISTRO_ID}-corners:${DEBIAN_SUITE}"
OUT="${CORNER_OUT:-${OUT_DIR}/corners}"
themes="${CORNER_THEMES:-dark light}"
pages="${CORNER_PAGES:-all}"
panels="${CORNER_PANELS:-window card glass desktop}"
states="${CORNER_STATES:-normal,hover,pressed}"
renders="${CORNER_RENDER:-opengl software}"
scales="${CORNER_SCALES:-1 1.25}"

# The image is rebuilt when its Containerfile changes.
recipe="$(sha256sum "${HERE}/Containerfile" | cut -c1-16)"
if [[ "$(podman image inspect --format '{{index .Labels "corners.recipe"}}' "${IMAGE}" 2>/dev/null || true)" != "${recipe}" ]]; then
    log "building ${IMAGE}"
    mkdir -p "${OUT_DIR}/logs"
    podman build --label "corners.recipe=${recipe}" -t "${IMAGE}" -f "${HERE}/Containerfile" "${HERE}" >"${OUT_DIR}/logs/corners-image.log" 2>&1 \
        || die "the image of the corner check did not build: ${OUT_DIR}/logs/corners-image.log"
fi

debs="${CORNER_DEBS:-}"
if [[ -z "${debs}" ]]; then
    debs="${OUT_DIR}/corners-debs"
    rm -rf "${debs}"
    mkdir -p "${debs}"
    for package in design settings artwork fonts; do
        newest=""
        for deb in "${OUT_DIR}/packages/distro-${package}/${DISTRO_ID}-${package}"_*.deb; do
            if [[ -e "${deb}" && ( -z "${newest}" || "${deb}" -nt "${newest}" ) ]]; then
                newest="${deb}"
            fi
        done
        [[ -n "${newest}" ]] || die "no ${DISTRO_ID}-${package} package in out/packages: build distro-${package} first"
        cp "${newest}" "${debs}/"
    done
fi

rm -rf "${OUT}"
status=0
for render in ${renders}; do
  for scale in ${scales}; do
    run="${render}"
    [[ "${scale}" == 1 ]] || run="${render}-x${scale}"
    mkdir -p "${OUT}/${run}"
    page_list="${pages}"
    [[ "${pages}" == none ]] && page_list=""
    gpu=()
    if [[ "${render}" == gpu ]]; then
        gpu=(--device /dev/nvidia0 --device /dev/nvidiactl --device /dev/nvidia-modeset --device /dev/nvidia-uvm --device /dev/dri
             --volume "${XDG_RUNTIME_DIR}/${WAYLAND_DISPLAY:-wayland-0}:/run/host-wayland"
             --volume /usr/lib/gbm/nvidia-drm_gbm.so:/opt/nvidia/lib/gbm/nvidia-drm_gbm.so:ro
             --volume /usr/share/glvnd/egl_vendor.d/10_nvidia.json:/opt/nvidia/egl_vendor.d/10_nvidia.json:ro)
        version="$(cat /sys/module/nvidia/version)"
        for library in libEGL_nvidia.so.0 libGLESv2_nvidia.so.2 libGLX_nvidia.so.0 libnvidia-allocator.so.1 libnvidia-egl-gbm.so.1 \
            libnvidia-egl-wayland.so.1 libnvidia-egl-wayland2.so.1 "libnvidia-eglcore.so.${version}" "libnvidia-glcore.so.${version}" \
            "libnvidia-glsi.so.${version}" "libnvidia-glvkspirv.so.${version}" "libnvidia-gpucomp.so.${version}" "libnvidia-tls.so.${version}"; do
            [[ -e "/usr/lib/${library}" ]] && gpu+=(--volume "$(readlink -f "/usr/lib/${library}"):/opt/nvidia/lib/${library}:ro")
        done
        for platform in /usr/share/egl/egl_external_platform.d/*nvidia_{wayland,wayland2,gbm}.json; do
            [[ -e "${platform}" ]] && gpu+=(--volume "${platform}:/opt/nvidia/egl_external_platform.d/${platform##*/}:ro")
        done
    fi
    podman run --rm --network none --security-opt label=disable "${gpu[@]}" \
        --volume "${debs}:/debs:ro" --volume "${HERE}:/tests:ro" --volume "${OUT}:/out" \
        --env "DISTRO_ID=${DISTRO_ID}" --env "DISTRO_NAME=${DISTRO_NAME}" --env "THEMES=${themes}" \
        --env "PAGES=${page_list}" --env "GALLERY_PANELS=${panels}" --env "STATES=${states}" --env "RENDER=${render}" \
        --env "RUN=${run}" --env "QT_SCALE_FACTOR=${scale}" \
        "${IMAGE}" bash /tests/inner.sh || status=1
  done
done

python3 -I "${HERE}/summary.py" "${OUT}" || status=1
exit "${status}"
