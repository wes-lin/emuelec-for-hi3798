#!/usr/bin/env bash
#
# Re-assert the 6.12 /kmod tree after rootbox_compose.
#
# rootbox_compose runs `make -C $(HI_SCRIPTS_DIR) all`, and that makefile
# rewrites $(HI_MODULE_DIR)/load and $(HI_MODULE_DIR)/unload with the vendor
# 4.4 module list (hi_cipher, hi_gpio, hi_ir, usb/*, tntfs, fusion, ...).
# Because build-all passes HI_MODULE_DIR=${HISTB_KERNEL_612_KMOD}, those vendor
# files land in the staged tree and are copied into the rootfs as-is, so the
# shipped /kmod/load would name modules that do not exist in the image.
#
# Run this after rootbox_compose: it regenerates the matched load/unload lists,
# replaces rootbox/kmod with the staged tree, and verifies that every insmod
# target exists and every shipped module has the expected vermagic.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../env.sh
source "${SCRIPT_DIR}/../env.sh" >/dev/null

if [[ "${HISTB_KERNEL_612}" != 1 ]]; then
  echo "sync-rootbox-kmod: HISTB_KERNEL_SERIES is ${HISTB_KERNEL_SERIES}; nothing to sync"
  exit 0
fi

STAGED="${HISTB_KERNEL_612_KMOD}"
ROOTBOX_KMOD="${HISTB_OUT_ROOT}/rootbox/kmod"

[[ -d "${HISTB_OUT_ROOT}/rootbox" ]] || {
  echo "sync-rootbox-kmod: ${HISTB_OUT_ROOT}/rootbox is missing; run rootbox_compose first" >&2
  exit 1
}

# Re-run staging: regenerates load/unload/kernel-release.txt and re-checks every
# module's vermagic after the vendor makefile touched the tree.
"${SCRIPT_DIR}/stage-kmod.sh"

# The vendor kmod tree may contain modules and subdirectories (usb/, sata/) that
# this kernel does not ship, so replace instead of merging.
rm -rf "${ROOTBOX_KMOD}"
cp -a "${STAGED}" "${ROOTBOX_KMOD}"
# Firmware must be available before /kmod/load inserts the Wi-Fi driver.
CANDIDATE="${HISTB_PLATFORM_WORK:-${HISTB_KERNEL_612_SDK}/out/hi3798mv200_6.12/platform}/bookworm/kernel-candidate"
mkdir -p "${HISTB_OUT_ROOT}/rootbox/lib/firmware/rtlwifi"
cp "${CANDIDATE}/firmware/rtlwifi/rtl8188fufw.bin" "${HISTB_OUT_ROOT}/rootbox/lib/firmware/rtlwifi/"

grep -q '^insmod ' "${ROOTBOX_KMOD}/load" || {
  echo "sync-rootbox-kmod: regenerated /kmod/load has no insmod lines" >&2
  exit 1
}

# Every insmod in load must resolve to a module that is actually shipped.
while read -r _ module _; do
  [[ -n "${module}" ]] || continue
  [[ "${module}" = /* ]] || module="${ROOTBOX_KMOD}/${module}"
  [[ -f "${module}" ]] || {
    echo "sync-rootbox-kmod: /kmod/load references missing module: ${module}" >&2
    exit 1
  }
done < <(grep '^insmod ' "${ROOTBOX_KMOD}/load")

# S90modules refuses a vermagic mismatch at boot, so fail the build instead of
# shipping a rootfs that boots without /dev/fb0.
for module in "${ROOTBOX_KMOD}"/*.ko; do
  vermagic="$(grep -a -o -m1 'vermagic=[^ ]*' "${module}" 2>/dev/null || true)"
  if [[ "${vermagic#vermagic=}" != "${HISTB_KERNEL_612_RELEASE}" ]]; then
    echo "sync-rootbox-kmod: $(basename "${module}") vermagic '${vermagic#vermagic=}' does not match ${HISTB_KERNEL_612_RELEASE}" >&2
    exit 1
  fi
done

echo "PASS: rootbox /kmod synced for ${HISTB_KERNEL_612_RELEASE}: ${ROOTBOX_KMOD}"
echo "  modules: $(find "${ROOTBOX_KMOD}" -maxdepth 1 -name '*.ko' | wc -l)"
