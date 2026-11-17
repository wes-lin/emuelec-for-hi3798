#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=env.sh
source "${SCRIPT_DIR}/env.sh" >/dev/null
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(git -C "${HISTB_EMUELEC_ROOT}" show -s --format=%ct HEAD)}"

mkdir -p "${HISTB_WORK_ROOT}/logs"
LOG_FILE="${HISTB_WORK_ROOT}/logs/histb-emuelec-build-all.log"
exec > >(tee "${LOG_FILE}") 2>&1

echo "[1/18] SDK integration and full-${HISTB_ROOTFS_PART} board configuration"
"${SCRIPT_DIR}/prepare-sdk-integration.sh"

echo "[2/18] Linux ${HISTB_KERNEL_SERIES} kernel image (MV200 6.12)"
if [[ "${HISTB_KERNEL_612}" = 1 ]]; then
  "${SCRIPT_DIR}/kernel-612/build-kernel.sh"
else
  echo "    skipped: HISTB_KERNEL_SERIES=${HISTB_KERNEL_SERIES}"
fi

echo "[3/18] Bootloader environment image"
if [[ "${HISTB_KERNEL_612}" = 1 ]]; then
  # The 6.12 DTB reserves the MMZ window itself, so bootargs.bin must be
  # regenerated from the installed emmc_bootargs-6.12.txt (no mmz=ddr,...).
  # make prebuilts only repacks the prebuilt files; it does not rebuild the
  # bootloader.
  (
    cd "${HISTB_SDK_ROOT}"
    # shellcheck disable=SC1091
    source ./env.sh
    LC_ALL=C make SHELL=/bin/bash prebuilts
  )
  EMMC_IMAGE_DIR="${HISTB_OUT_ROOT}/image/emmc_image"
  [[ -f "${EMMC_IMAGE_DIR}/fastboot.bin" ]] || {
    echo "missing ${EMMC_IMAGE_DIR}/fastboot.bin" >&2
    echo "  build the SDK bootloader once (make hiboot), then rerun" >&2
    exit 1
  }
  ! grep -aq 'mmz=' "${EMMC_IMAGE_DIR}/bootargs.bin" || {
    echo "regenerated bootargs.bin still carries the 4.4 mmz= argument" >&2
    exit 1
  }
else
  echo "    skipped: 4.4 bootargs are already part of the pinned SDK output"
fi

echo "[4/18] Linux ${HISTB_KERNEL_SERIES} kernel modules (/kmod)"
if [[ "${HISTB_KERNEL_612}" = 1 ]]; then
  "${SCRIPT_DIR}/kernel-612/stage-kmod.sh"
else
  echo "    skipped: HISTB_KERNEL_SERIES=${HISTB_KERNEL_SERIES}"
fi

echo "[5/18] Dropbear SSH (clean)"
"${SCRIPT_DIR}/components/build-dropbear.sh"

echo "[6/19] wpa_supplicant/wpa_cli (clean, static libnl)"
"${SCRIPT_DIR}/components/build-wpa-supplicant.sh"

echo "[7/19] alsa-lib (only when the target vendor tree ships none)"
"${SCRIPT_DIR}/components/build-alsa.sh"

echo "[8/19] EGL/GLES2 smoke"
"${SCRIPT_DIR}/components/build-egl-smoke.sh" gles2

echo "[9/19] EGL/GLES1 smoke"
"${SCRIPT_DIR}/components/build-egl-smoke.sh" gles1

echo "[10/19] SDL2 Mali-fbdev (clean)"
"${SCRIPT_DIR}/components/build-sdl2.sh"

echo "[11/19] RetroArch (clean)"
"${SCRIPT_DIR}/components/build-retroarch.sh"

echo "[12/19] Current eleven-core libretro set (clean)"
"${SCRIPT_DIR}/components/build-libretro-cores.sh"

echo "[13/19] EmulationStation and dependencies (clean)"
"${SCRIPT_DIR}/components/build-emulationstation.sh"

echo "[14/19] Runtime staging and configuration tests"
"${SCRIPT_DIR}/tests/test-runtime-exec.sh"
"${SCRIPT_DIR}/tests/test-es-systems-upgrade.sh"
"${SCRIPT_DIR}/tests/test-multicore-config.sh"
"${SCRIPT_DIR}/tests/test-fullflash-config.sh"
"${SCRIPT_DIR}/tests/test-tf-storage.sh"
"${SCRIPT_DIR}/tests/test-controller-db.sh"
"${SCRIPT_DIR}/tests/test-kernel-612-config.sh"
"${SCRIPT_DIR}/tests/test-wifi-backend.sh"
"${SCRIPT_DIR}/stage-runtime.sh"
"${SCRIPT_DIR}/packaging/package-tf-card.sh"

echo "[15/19] BSP rootbox composition"
ROOTFS_OVERLAY_STAGE="${HISTB_WORK_ROOT}/build/rootfs-overlay"
[[ -d "${ROOTFS_OVERLAY_STAGE}" ]] || {
  echo "missing staged rootfs overlay: ${ROOTFS_OVERLAY_STAGE}" >&2
  exit 1
}
(
  cd "${HISTB_SDK_ROOT}"
  # shellcheck disable=SC1091
  source ./env.sh
  rootbox_vars=(HISTB_EMUELEC_ROOTFS_OVERLAY="${ROOTFS_OVERLAY_STAGE}")
  # rootbox.mak copies $(HI_MODULE_DIR) into /kmod.  For 6.12 that must be the
  # staged tree whose vermagic matches the new Image, not the vendor 4.4 tree.
  if [[ "${HISTB_KERNEL_612}" = 1 ]]; then
    rootbox_vars+=(HI_MODULE_DIR="${HISTB_KMOD_DIR}")
  fi
  LC_ALL=C make SHELL=/bin/bash rootbox_compose "${rootbox_vars[@]}"
)
if [[ "${HISTB_KERNEL_612}" = 1 ]]; then
  # rootbox_compose's `make -C scripts all` rewrites $(HI_MODULE_DIR)/load and
  # /unload with the vendor 4.4 module list, so the staged tree is dirty again
  # by the time it is copied.  Re-assert the matched 6.12 tree before rootfs.
  "${SCRIPT_DIR}/kernel-612/sync-rootbox-kmod.sh"
fi
"${SCRIPT_DIR}/integration/install-dropbear-rootbox.sh"
"${SCRIPT_DIR}/integration/install-wifi-rootbox.sh"
"${SCRIPT_DIR}/integration/configure-root-account.sh"
"${SCRIPT_DIR}/integration/normalize-rootbox-metadata.sh"

echo "[16/19] Sparse full-${HISTB_ROOTFS_PART} rootfs partition image"
(
  cd "${HISTB_SDK_ROOT}"
  # shellcheck disable=SC1091
  source ./env.sh
  LC_ALL=C make SHELL=/bin/bash extfs
)

echo "[17/19] Sparse rootfs normalization and filesystem gate"
"${SCRIPT_DIR}/images/normalize-rootfs-image.sh"

echo "[18/19] Dependency gate, versioned release, and image payload audit"
"${SCRIPT_DIR}/checks/check-runtime-deps.sh"
"${SCRIPT_DIR}/packaging/package-release.sh"
"${SCRIPT_DIR}/packaging/package-flash-image.sh"

echo "[19/19] USB boot disk image (MV200)"
if [[ "${HISTB_TARGET}" = mv200 ]]; then
    "${SCRIPT_DIR}/packaging/package-usb-boot.sh"
else
    echo "    skipped: USB boot images are only generated for HISTB_TARGET=mv200"
fi

echo "Complete. Log: ${LOG_FILE}"
