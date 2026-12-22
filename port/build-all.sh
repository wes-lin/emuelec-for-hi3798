#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=env.sh
source "${SCRIPT_DIR}/env.sh" >/dev/null

if [[ "${HISTB_KERNEL_612}" = 1 && "${HISTB_BUILD_COMPONENT:-0}" != 1 ]]; then
  exec bash "${HISTB_KERNEL_612_SDK}/build.sh" emuelec "$@"
fi
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(git -C "${HISTB_EMUELEC_ROOT}" show -s --format=%ct HEAD)}"

mkdir -p "${HISTB_WORK_ROOT}/logs"
LOG_FILE="${HISTB_WORK_ROOT}/logs/histb-emuelec-build-all.log"
exec > >(tee "${LOG_FILE}") 2>&1

echo "[1/19] SDK integration and full-${HISTB_ROOTFS_PART} board configuration"
"${SCRIPT_DIR}/prepare-sdk-integration.sh"

echo "[2/19] Linux ${HISTB_KERNEL_SERIES} kernel image (MV200 6.12)"
if [[ "${HISTB_KERNEL_612}" = 1 ]]; then
  "${SCRIPT_DIR}/kernel-612/stage-kernel.sh"
else
  echo "    skipped: HISTB_KERNEL_SERIES=${HISTB_KERNEL_SERIES}"
fi

echo "[3/19] Bootloader environment image"
if [[ "${HISTB_KERNEL_612}" = 1 ]]; then
  # Canonical bootloader and bootargs are already part of the SDK package.
  # Do not regenerate a second bootargs.bin in an application build.
  echo "    using bootargs.bin and fastboot.bin from the common SDK package"
else
  echo "    skipped: 4.4 bootargs are already part of the pinned SDK output"
fi

echo "[4/19] Linux ${HISTB_KERNEL_SERIES} kernel modules (/kmod)"
if [[ "${HISTB_KERNEL_612}" = 1 ]]; then
  "${SCRIPT_DIR}/kernel-612/stage-kmod.sh"
else
  echo "    skipped: HISTB_KERNEL_SERIES=${HISTB_KERNEL_SERIES}"
fi

if [[ "${HISTB_REUSE_APPLICATIONS:-0}" != 1 ]]; then
echo "[5/19] Dropbear SSH (clean)"
"${SCRIPT_DIR}/components/build-dropbear.sh"

echo "[6/19] wpa_supplicant/wpa_cli (clean, static libnl)"
"${SCRIPT_DIR}/components/build-wpa-supplicant.sh"

echo "Samba SMB2/SMB3 file-sharing server"
"${SCRIPT_DIR}/components/build-samba.sh"

echo "[7/19] alsa-lib (only when the target vendor tree ships none)"
if [[ "${HISTB_SKIP_ALSA:-0}" = 1 ]]; then
  echo "    skipped: HISTB_SKIP_ALSA=1"
else
  "${SCRIPT_DIR}/components/build-alsa.sh"
fi

echo "[8/19] EGL/GLES2 smoke"
"${SCRIPT_DIR}/components/build-egl-smoke.sh" gles2

echo "[9/19] EGL/GLES1 smoke"
"${SCRIPT_DIR}/components/build-egl-smoke.sh" gles1

echo "[10/19] SDL2 Mali-fbdev (clean)"
"${SCRIPT_DIR}/components/build-sdl2.sh"

echo "[11/19] RetroArch (clean)"
"${SCRIPT_DIR}/components/build-retroarch.sh"

if [[ "${HISTB_TARGET}" == mv200 ]]; then
  echo "Standalone PPSSPP (GLES2, pinned FFmpeg)"
  "${SCRIPT_DIR}/components/build-ppsspp.sh"
fi

if [[ "${HISTB_TARGET}" == mv200 ]]; then
  echo "Standalone SDLPAL (native Pal engine)"
  "${SCRIPT_DIR}/components/build-sdlpal.sh"
fi

if [[ "${HISTB_TARGET}" == mv200 ]]; then
  echo "Standalone reVC (GTA: Vice City, GLES2)"
  "${SCRIPT_DIR}/components/build-revc.sh"
fi

if [[ "${HISTB_TARGET}" == mv200 ]]; then
  echo "Standalone NFS3 (Need for Speed III: Hot Pursuit, GLES2)"
  "${SCRIPT_DIR}/components/build-nfs3.sh"
fi

echo "[12/19] Target libretro core set (clean)"
"${SCRIPT_DIR}/components/build-libretro-cores.sh"

echo "[13/19] EmulationStation and dependencies (clean)"
"${SCRIPT_DIR}/components/build-emulationstation.sh"

else
  echo "Reusing built EmuELEC applications; rootfs is still assembled and audited"
fi

echo "[14/19] Runtime staging and configuration tests"
python3 "${SCRIPT_DIR}/tests/test-runtime-retired-components.py"
python3 "${SCRIPT_DIR}/tests/test-ppsspp-launcher.py"
"${SCRIPT_DIR}/tests/test-runtime-exec.sh"
"${SCRIPT_DIR}/tests/test-es-systems-upgrade.sh"
"${SCRIPT_DIR}/tests/test-multicore-config.sh"
"${SCRIPT_DIR}/tests/test-fullflash-config.sh"
"${SCRIPT_DIR}/tests/test-tf-storage.sh"
"${SCRIPT_DIR}/tests/test-controller-db.sh"
"${SCRIPT_DIR}/tests/test-kernel-612-config.sh"
if [[ "${HISTB_KERNEL_612}" = 1 ]]; then
  bash "${SCRIPT_DIR}/tests/test-external-rootfs-size.sh"
fi
"${SCRIPT_DIR}/tests/test-wifi-backend.sh"
"${SCRIPT_DIR}/tests/test-ssh-backend.sh"
python3 "${SCRIPT_DIR}/tests/test-samba-backend.py"
python3 "${SCRIPT_DIR}/tests/test-es-languages.py"
python3 "${SCRIPT_DIR}/tests/test-es-restart.py"
"${SCRIPT_DIR}/tests/test-display-mode.sh"
"${SCRIPT_DIR}/tests/test-retroarch-settings.sh"
python3 "${SCRIPT_DIR}/tests/test-naomi-audio-selection.py"
"${SCRIPT_DIR}/stage-runtime.sh"
if [[ "${HISTB_TF_PACKAGE:-1}" = 1 ]]; then
  "${SCRIPT_DIR}/packaging/package-tf-card.sh"
else
  echo "    skipped TF card package: HISTB_TF_PACKAGE=0"
fi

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
  rootbox_vars=(HISTB_EMUELEC_ROOTFS_OVERLAY="${ROOTFS_OVERLAY_STAGE}"
    HISTB_EMUELEC_APP_OVERLAY="${HISTB_WORK_ROOT}/artifacts/overlay")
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
# Runs after the root password is decided so SMB inherits exactly that
# credential instead of demanding a second interactive setup on first boot.
"${SCRIPT_DIR}/integration/seed-samba-account.sh"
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
if [[ "${HISTB_KERNEL_612}" = 1 ]]; then
    echo "[19/19] Common partition package and interchangeable boot image"
    "${SCRIPT_DIR}/packaging/package-images.sh"
else
    "${SCRIPT_DIR}/packaging/package-flash-image.sh"
    echo "[19/19] Legacy external boot image (MV200)"
    if [[ "${HISTB_TARGET}" = mv200 ]]; then
        "${SCRIPT_DIR}/packaging/package-usb-boot.sh"
    fi
fi

echo "Complete. Log: ${LOG_FILE}"
