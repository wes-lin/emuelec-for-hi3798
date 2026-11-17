#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../env.sh
source "${SCRIPT_DIR}/env.sh" >/dev/null

# wpa_supplicant is the userspace half of the WiFi stack.  The kernel only
# supplies cfg80211/mac80211 and the rtl8xxxu USB driver, so without these two
# binaries the frontend's WiFi page has nothing to talk to and EmulationStation
# hides the entry (ApiSystem::isScriptingSupported looks for the backend, but
# the backend itself refuses to run without wpa_cli).
WPA_VERSION=2.10
BUILD_ROOT="${HISTB_WORK_ROOT}/build/wpa-supplicant-${WPA_VERSION}-histb-${HISTB_TARGET}"
OUTPUT_ROOT="${BUILD_ROOT}/output"
REPORT="${HISTB_WORK_ROOT}/artifacts/wpa-supplicant-build-info.txt"

for program in wpa_supplicant wpa_cli; do
  [[ -x "${OUTPUT_ROOT}/${program}" ]] || {
    echo "built wpa_supplicant payload is missing: ${OUTPUT_ROOT}/${program}" >&2
    echo "  run components/build-wpa-supplicant.sh first" >&2
    exit 1
  }
done
[[ -f "${REPORT}" ]] || {
  echo "wpa_supplicant build report is missing: ${REPORT}" >&2
  exit 1
}

# Verify the staged binaries are the ones the report describes.  The report is
# written by the component build and the audit compares the same checksums, so
# a hand-edited or partially rebuilt payload cannot reach the image.
for program in wpa_supplicant wpa_cli; do
  expected_sha="$(awk -F= -v key="${program}_sha256" '$1 == key { print $2; exit }' "${REPORT}")"
  actual_sha="$(sha256sum "${OUTPUT_ROOT}/${program}" | awk '{print $1}')"
  [[ -n "${expected_sha}" && "${actual_sha}" = "${expected_sha}" ]] || {
    echo "${program} checksum mismatch: ${actual_sha}" >&2
    exit 1
  }
done

case "${HISTB_TARGET_ROOT}" in "${HISTB_OUT_ROOT}/rootbox") ;; *)
  echo "unsafe rootbox path: ${HISTB_TARGET_ROOT}" >&2
  exit 1
  ;;
esac

# Install after rootbox_compose's CFG_HI_ROOTFS_STRIP pass, exactly like
# Dropbear: the vendor strip rewrites ELF section headers of everything below
# /usr, which would make the shipped bytes differ from the staged ones and break
# the checksum gate in check-rootfs-image.sh.
for program in wpa_supplicant wpa_cli; do
  install -D -m 0755 "${OUTPUT_ROOT}/${program}" \
    "${HISTB_TARGET_ROOT}/usr/sbin/${program}"
  cmp "${OUTPUT_ROOT}/${program}" "${HISTB_TARGET_ROOT}/usr/sbin/${program}"
  "${SCRIPT_DIR}/checks/check-elf-abi.sh" "${HISTB_TARGET_ROOT}/usr/sbin/${program}"
  # libnl is linked statically on purpose: its SONAME matches the vendor
  # libnl-3.so.200, and shipping a second copy would shadow the SDK one.
  ! "${READELF}" -d "${HISTB_TARGET_ROOT}/usr/sbin/${program}" |
    grep -Fq 'Shared library: [libnl'
done

# wpa_supplicant opens its control socket below this directory, and the backend
# script creates it at runtime; keep the path owned by root so a stale 0777
# directory from an older image cannot let another user drive the supplicant.
mkdir -p "${HISTB_TARGET_ROOT}/var/run"
chmod 0755 "${HISTB_TARGET_ROOT}/var/run"

echo "Installed wpa_supplicant ${WPA_VERSION} into BSP rootbox: $(sha256sum "${OUTPUT_ROOT}/wpa_supplicant" | awk '{print $1}')"
