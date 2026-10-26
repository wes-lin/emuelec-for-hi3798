#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=env.sh
source "${SCRIPT_DIR}/env.sh" >/dev/null
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(git -C "${HISTB_EMUELEC_ROOT}" show -s --format=%ct HEAD)}"

mkdir -p "${HISTB_WORK_ROOT}/logs"
LOG_FILE="${HISTB_WORK_ROOT}/logs/histb-emuelec-build-all.log"
exec > >(tee "${LOG_FILE}") 2>&1

echo "[1/15] SDK integration and full-${HISTB_ROOTFS_PART} board configuration"
"${SCRIPT_DIR}/prepare-sdk-integration.sh"

echo "[2/15] Dropbear SSH (clean)"
"${SCRIPT_DIR}/build-dropbear.sh"

echo "[3/15] alsa-lib (only when the target vendor tree ships none)"
"${SCRIPT_DIR}/build-alsa.sh"

echo "[4/15] EGL/GLES2 smoke"
"${SCRIPT_DIR}/build-egl-smoke.sh"

echo "[5/15] EGL/GLES1 smoke"
"${SCRIPT_DIR}/build-egl-gles1-smoke.sh"

echo "[6/15] SDL2 Mali-fbdev (clean)"
"${SCRIPT_DIR}/build-sdl2.sh"

echo "[7/15] RetroArch (clean)"
"${SCRIPT_DIR}/build-retroarch.sh"

echo "[8/15] Current ten-core libretro set (clean)"
"${SCRIPT_DIR}/build-libretro-cores.sh"

echo "[9/15] EmulationStation and dependencies (clean)"
"${SCRIPT_DIR}/build-emulationstation.sh"

echo "[10/15] Runtime staging and configuration tests"
"${SCRIPT_DIR}/tests/test-runtime-exec.sh"
"${SCRIPT_DIR}/tests/test-es-systems-upgrade.sh"
"${SCRIPT_DIR}/tests/test-multicore-config.sh"
"${SCRIPT_DIR}/tests/test-fullflash-config.sh"
"${SCRIPT_DIR}/tests/test-tf-storage.sh"
"${SCRIPT_DIR}/tests/test-controller-db.sh"
"${SCRIPT_DIR}/stage-runtime.sh"
"${SCRIPT_DIR}/package-tf-card.sh"

echo "[11/15] BSP rootbox composition"
ROOTFS_OVERLAY_STAGE="${HISTB_WORK_ROOT}/build/rootfs-overlay"
[[ -d "${ROOTFS_OVERLAY_STAGE}" ]] || {
  echo "missing staged rootfs overlay: ${ROOTFS_OVERLAY_STAGE}" >&2
  exit 1
}
(
  cd "${HISTB_SDK_ROOT}"
  # shellcheck disable=SC1091
  source ./env.sh
  LC_ALL=C make SHELL=/bin/bash rootbox_compose \
    HISTB_EMUELEC_ROOTFS_OVERLAY="${ROOTFS_OVERLAY_STAGE}"
)
"${SCRIPT_DIR}/install-dropbear-rootbox.sh"
"${SCRIPT_DIR}/configure-root-account.sh"
"${SCRIPT_DIR}/normalize-rootbox-metadata.sh"

echo "[12/15] Sparse full-${HISTB_ROOTFS_PART} rootfs partition image"
(
  cd "${HISTB_SDK_ROOT}"
  # shellcheck disable=SC1091
  source ./env.sh
  LC_ALL=C make SHELL=/bin/bash extfs
)

echo "[13/15] Sparse rootfs normalization and filesystem gate"
"${SCRIPT_DIR}/normalize-rootfs-image.sh"

echo "[14/15] Dependency gate, versioned release, and image payload audit"
"${SCRIPT_DIR}/check-runtime-deps.sh"
"${SCRIPT_DIR}/package-release.sh"
"${SCRIPT_DIR}/package-flash-image.sh"

echo "[15/15] USB boot disk image (MV200)"
if [[ "${HISTB_TARGET}" = mv200 ]]; then
    "${SCRIPT_DIR}/package-usb-boot.sh"
else
    echo "    skipped: USB boot images are only generated for HISTB_TARGET=mv200"
fi

echo "Complete. Log: ${LOG_FILE}"
