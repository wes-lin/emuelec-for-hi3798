#!/usr/bin/env bash
# Common MV200 6.12 outputs: partitions/ and emuelec-mv200.img (USB/TF).
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "${SCRIPT_DIR}/env.sh" >/dev/null
[[ ${HISTB_KERNEL_612} = 1 && ${HISTB_TARGET} = mv200 ]] || {
  echo 'Common image packaging requires the MV200 6.12 profile' >&2; exit 1;
}
# Retain the existing system payload gate before the SDK packages it.
info="${HISTB_WORK_ROOT}/artifacts/rootfs-image-info.txt"
audit="${HISTB_WORK_ROOT}/artifacts/rootfs-image-audit.txt"
[[ -s $info && -s $audit ]] || { echo 'Run the rootfs normalization and payload audit first' >&2; exit 1; }
expected=$(awk -F= '$1 == "sha256" { print $2; count++ } END { if (count != 1) exit 1 }' "$info")
[[ $(sha256sum "${HISTB_ROOTFS_IMAGE}" | cut -d' ' -f1) = "$expected" ]] || {
  echo 'rootfs changed after its system payload audit' >&2; exit 1;
}
[[ $(awk -F= '$1 == "rootfs_sparse_sha256" { print $2; count++ } END { if (count != 1) exit 1 }' "$audit") = "$expected" ]] || {
  echo 'rootfs payload audit belongs to a different image; run package-release.sh' >&2; exit 1;
}
# ROMs are injected into the USB/TF disk image only.  The shared packager
# rejects --roms-tar without the disk output, and the eMMC partition package it
# produces in the same run is built from the untouched rootfs.
roms_args=()
if [[ -n "${HISTB_ROMS_TAR:-}" && "${HISTB_ROMS_TAR}" != none ]]; then
  [[ -f "${HISTB_ROMS_TAR}" ]] || { echo "ROM archive missing: ${HISTB_ROMS_TAR}" >&2; exit 1; }
  roms_args+=(--roms-tar "${HISTB_ROMS_TAR}")
fi

python3 "${HISTB_KERNEL_612_SDK}/scripts/images/package.py" \
  --system emuelec --rootfs "${HISTB_ROOTFS_IMAGE}" \
  --platform "${HISTB_PLATFORM_WORK:-${HISTB_KERNEL_612_SDK}/out/hi3798mv200_6.12/platform}/bookworm/kernel-candidate" \
  --board-images "${HISTB_OUT_ROOT}/image/emmc_image" \
  --output "${HISTB_IMAGES_OUT:-${HISTB_WORK_ROOT}/artifacts/images/emuelec}" \
  "${roms_args[@]}" "$@"
