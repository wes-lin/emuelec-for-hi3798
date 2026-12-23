#!/usr/bin/env bash
#
# Static gate for the Linux 6.12 kernel profile.
#
# The 4.4 tree and the ported 6.12 tree ship different module releases, bootargs
# and kernel images.  These checks run before any expensive build so a profile
# mistake (wrong SDK, wrong bootargs file, module tree from another kernel) is
# caught here instead of producing a rootfs that boots without /dev/fb0.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HISTB_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

for script in \
  "${HISTB_DIR}/env.sh" \
  "${HISTB_DIR}/build-all.sh" \
  "${HISTB_DIR}/prepare-sdk-integration.sh" \
  "${HISTB_DIR}/stage-runtime.sh" \
  "${HISTB_DIR}/packaging/package-release.sh" \
  "${HISTB_DIR}/packaging/package-usb-boot.sh" \
  "${HISTB_DIR}/checks/check-rootfs-image.sh" \
  "${HISTB_DIR}/kernel-612/stage-kernel.sh" \
  "${HISTB_DIR}/kernel-612/stage-kmod.sh" \
  "${HISTB_DIR}/kernel-612/sync-rootbox-kmod.sh"; do
  bash -n "${script}"
done

PROFILE="${HISTB_DIR}/env.sh"
BUILD_ALL="${HISTB_DIR}/build-all.sh"
BUILD_KERNEL="${HISTB_DIR}/kernel-612/stage-kernel.sh"
STAGE_KMOD="${HISTB_DIR}/kernel-612/stage-kmod.sh"
SYNC_KMOD="${HISTB_DIR}/kernel-612/sync-rootbox-kmod.sh"

# ---------------------------------------------------------------- profile -----
# 4.4 stays the default so existing builds do not silently switch kernels.
grep -Fq 'export HISTB_KERNEL_SERIES="${HISTB_KERNEL_SERIES:-4.4}"' "${PROFILE}"
grep -Fq '6.12)' "${PROFILE}"
grep -Fq 'requires HISTB_TARGET=mv200' "${PROFILE}"
grep -Fq 'HISTB_KERNEL_612_RELEASE="$(cat "${common_package}/kernel-release.txt")"' "${PROFILE}"
# /kmod must be built by the same kernel that boots.
grep -Fq 'HISTB_KMOD_EXPECTED_KERNEL="${HISTB_KERNEL_612_RELEASE}"' "${PROFILE}"
# 6.12 artifacts live outside the vendor 4.4 output tree.
grep -Fq 'build/kernel-612' "${PROFILE}"
grep -Fq 'export HISTB_KERNEL_612_IMAGE=' "${PROFILE}"
grep -Fq 'export HISTB_KERNEL_612_KMOD=' "${PROFILE}"
grep -Fq 'export HISTB_KERNEL_IMAGE="${HISTB_KERNEL_612_IMAGE}"' "${PROFILE}"
grep -Fq 'export HISTB_KMOD_DIR="${HISTB_KERNEL_612_KMOD}"' "${PROFILE}"

# ---------------------------------------------------------------- bootargs ----
# Use the same SDK as the active 6.12 profile. A standalone gate (also run by
# the 4.4 build) may find a 6.12 checkout alongside the app, but must never
# validate a 4.4 SDK's bootargs as if they were 6.12.
SDK_612="${HISTB_KERNEL_612_SDK:-}"
SDK_NAME=HiSTBLinuxV100R005C00SPC060-6.12
if [[ -z "${SDK_612}" && "${HISTB_KERNEL_SERIES:-}" = 6.12 ]]; then
  if [[ -f "${HISTB_DIR}/../WORKSPACE.lock" ]]; then
    DEFAULT_WORK_ROOT="${HISTB_DIR}/.."
  else
    DEFAULT_WORK_ROOT="${HISTB_DIR}/../../.."
  fi
  SDK_612="${HISTB_SDK_ROOT:-${HISTB_WORK_ROOT:-${DEFAULT_WORK_ROOT}}/sdk}"
elif [[ -z "${SDK_612}" ]]; then
  for sdk_candidate in \
      "${HISTB_SDK_ROOT:-}" \
      "${HISTB_WORK_ROOT:-${HISTB_DIR}/..}/sdk" \
      "${HISTB_WORK_ROOT:-${HISTB_DIR}/..}/${SDK_NAME}" \
      "${HISTB_DIR}/../../${SDK_NAME}" \
      "${HISTB_DIR}/../${SDK_NAME}"; do
    if [[ -n "${sdk_candidate}" && -d "${sdk_candidate}/scripts/kernel612/build" ]]; then
      SDK_612="${sdk_candidate}"
      break
    fi
  done
fi

if [[ -n "${SDK_612}" ]]; then
  # platform-package.py packs these SDK-owned bootargs into bootargs.bin.
  BOOTARGS="${SDK_612}/configs/hi3798mv200/prebuilts/emmc_bootargs.txt"
  [[ -f "${BOOTARGS}" ]] || {
    echo "canonical 6.12 SDK bootargs are missing: ${BOOTARGS}" >&2
    exit 1
  }
  python3 - "${BOOTARGS}" <<'PYCODE'
import re
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
entries = dict(line.split('=', 1) for line in text.splitlines() if '=' in line)
if 'mmz=' in text:
    sys.exit(f'{path}: 6.12 bootargs still carry the 4.4 mmz= argument')
for key, device in (
    ('bootargs', 'mmcblk0p8'), ('bootargs_emmc', 'mmcblk0p8'),
    ('bootargs_usb', 'sda2'), ('bootargs_tf', 'mmcblk1p2'),
):
    roots = [arg for arg in entries.get(key, '').split() if arg.startswith('root=')]
    if roots != [f'root=/dev/{device}']:
        sys.exit(f'{path}: {key} must select /dev/{device}')
for key in ('bootargs', 'bootargs_emmc', 'bootargs_usb', 'bootargs_tf'):
    parts = [arg for arg in entries.get(key, '').split()
             if arg.startswith('blkdevparts=')]
    if len(parts) != 1 or ',4M(deviceinfo),' not in parts[0] or '-(rootfs)' not in parts[0]:
        sys.exit(f'{path}: {key} must carry deviceinfo before the rootfs')
xml = path.with_name('emmc_partitions.xml').read_text()
if 'PartitionName="deviceinfo"' not in xml or 'Start="46M" Length="4M"' not in xml:
    sys.exit(f'{path.with_name("emmc_partitions.xml")}: missing p7 deviceinfo')
if 'PartitionName="rootfs"' not in xml or 'Start="50M" Length="768M"' not in xml:
    sys.exit(f'{path.with_name("emmc_partitions.xml")}: rootfs must start at 50M')
cmd = entries.get('bootcmd', '')
if not re.search(r'usb start.*fatload usb \d+:\d+.*HIKERNEL\.BIN.*'
                 r'fatload mmc \d+:\d+.*HIKERNEL\.BIN.*mmc read ', cmd):
    sys.exit(f'{path}: bootcmd must probe USB, then TF, then fall back to eMMC')
PYCODE
else
  echo 'SKIP: canonical bootargs check (6.12 SDK checkout not found)'
fi

# --------------------------------------------------------------- build-all ----
grep -Fq '"${SCRIPT_DIR}/kernel-612/stage-kernel.sh"' "${BUILD_ALL}"
grep -Fq '"${SCRIPT_DIR}/kernel-612/stage-kmod.sh"' "${BUILD_ALL}"
grep -Fq '"${SCRIPT_DIR}/tests/test-kernel-612-config.sh"' "${BUILD_ALL}"
grep -Fq 'rootbox_vars+=(HI_MODULE_DIR="${HISTB_KMOD_DIR}")' "${BUILD_ALL}"
# The application consumes canonical boot artifacts and never rebuilds the SDK.
grep -Fq 'using bootargs.bin and fastboot.bin from the common SDK package' "${BUILD_ALL}"
if grep -Fq 'make SHELL=/bin/bash prebuilts' "${BUILD_ALL}" ||
   grep -Eq 'scripts/kernel612/build/(platform\.sh|platform-package\.py)|make -C ' "${BUILD_KERNEL}"; then
  echo 'application build must not rebuild the canonical 6.12 SDK package' >&2
  exit 1
fi

grep -Fq 'common-profile.py' "${BUILD_KERNEL}"
grep -Fq 'common-profile.py' "${STAGE_KMOD}"
grep -Fq 'cmp "${HISTB_KERNEL_612_IMAGE}"' "${STAGE_KMOD}"

# ---------------------------------------------------------------- stage-kmod --
grep -Fq 'vermagic=[^ ]*' "${STAGE_KMOD}"
grep -Fq 'does not match ${HISTB_KERNEL_612_RELEASE}' "${STAGE_KMOD}"
grep -Fq 'kernel-release.txt' "${STAGE_KMOD}"
grep -Fq '"${KMOD}/load"' "${STAGE_KMOD}"
grep -Fq '"${KMOD}/unload"' "${STAGE_KMOD}"

# ------------------------------------------------------------------- wifi -----
# The 6.12 profile is the only one that can offer WiFi: cfg80211/mac80211 and the
# RTL8188FU driver come from this kernel, and rtl8xxxu.ko is staged into /kmod so
# S90modules creates wlan0 before EmulationStation starts.  wpa_supplicant is
# built with the nl80211 backend only, so CONFIG_CFG80211_WEXT must stay unset
# and CONFIG_CFG80211 must be built in (the WEXT ioctl path would be dead code).
grep -Fq 'in-tree/drivers/net/wireless/realtek/rtl8xxxu/rtl8xxxu.ko' "${STAGE_KMOD}"
# stage-kmod.sh derives one `insmod <name>` line per MODULES entry, so the
# generated tree (not the script text) is what must carry the driver.
STAGED_KMOD_LOAD="${HISTB_KERNEL_612_WORK:-${HISTB_WORK_ROOT:-${HISTB_DIR}/..}/build/kernel-612}/kmod/load"
if [[ -f "${STAGED_KMOD_LOAD}" ]]; then
  grep -Fq 'insmod rtl8xxxu.ko' "${STAGED_KMOD_LOAD}" || {
    echo "staged /kmod/load does not insert rtl8xxxu.ko: ${STAGED_KMOD_LOAD}" >&2
    exit 1
  }
fi
# If built, inspect the package from the same SDK selected for bootargs.
CANDIDATE_CONFIG="${HISTB_PLATFORM_WORK:-${SDK_612}/out/hi3798mv200_6.12/platform}/bookworm/kernel-candidate/kernel.config"
if [[ -n "${SDK_612}" && -f "${CANDIDATE_CONFIG}" ]]; then
  for symbol in 'CONFIG_CFG80211=y' 'CONFIG_MAC80211=y' 'CONFIG_RTL8XXXU=m'; do
    grep -qx "${symbol}" "${CANDIDATE_CONFIG}" || {
      echo "6.12 kernel package lacks ${symbol}: ${CANDIDATE_CONFIG}" >&2
      exit 1
    }
  done
  if grep -qx 'CONFIG_CFG80211_WEXT=y' "${CANDIDATE_CONFIG}"; then
    echo "6.12 kernel enables CONFIG_CFG80211_WEXT, but wpa_supplicant only has nl80211" >&2
    exit 1
  fi
fi

# rootbox_compose's `make -C scripts all` rewrites $(HI_MODULE_DIR)/load|unload
# with the vendor 4.4 list, so the matched tree must be restored afterwards.
grep -Fq '"${SCRIPT_DIR}/kernel-612/sync-rootbox-kmod.sh"' "${BUILD_ALL}"
awk '
  /rootbox_compose/ { seen = 1 }
  /sync-rootbox-kmod\.sh/ { if (seen) ok = 1 }
  END { exit ok ? 0 : 1 }
' "${BUILD_ALL}" || {
  echo "build-all.sh does not sync /kmod after rootbox_compose" >&2
  exit 1
}
grep -Fq 'references missing module' "${SYNC_KMOD}"
grep -Fq 'references missing module' "${HISTB_DIR}/checks/check-rootfs-image.sh"

# ------------------------------------------------------------- packaging ------
grep -Fq 'KERNEL_IMAGE="${HISTB_KERNEL_IMAGE:-${IMAGE_DIR}/hi_kernel.bin}"' \
  "${HISTB_DIR}/packaging/package-usb-boot.sh"
grep -Fq 'kernel_series=${HISTB_KERNEL_SERIES}' "${HISTB_DIR}/packaging/package-release.sh"
grep -Fq 'kernel_release=%s' "${HISTB_DIR}/packaging/package-release.sh"
grep -Fq 'kernel_release=${HISTB_KERNEL_612_RELEASE}' \
  "${HISTB_DIR}/checks/check-rootfs-image.sh"
grep -Fq 'kernel-release.txt' "${HISTB_DIR}/checks/check-rootfs-image.sh"
grep -Fq 'kernel_series=%s' "${HISTB_DIR}/stage-runtime.sh"

echo "PASS: kernel 6.12 profile is consistent"
