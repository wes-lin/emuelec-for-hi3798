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

bash -n \
  "${HISTB_DIR}/env.sh" \
  "${HISTB_DIR}/build-all.sh" \
  "${HISTB_DIR}/prepare-sdk-integration.sh" \
  "${HISTB_DIR}/stage-runtime.sh" \
  "${HISTB_DIR}/packaging/package-release.sh" \
  "${HISTB_DIR}/packaging/package-usb-boot.sh" \
  "${HISTB_DIR}/checks/check-rootfs-image.sh" \
  "${HISTB_DIR}/kernel-612/stage-kernel.sh" \
  "${HISTB_DIR}/kernel-612/stage-kmod.sh" \
  "${HISTB_DIR}/kernel-612/sync-rootbox-kmod.sh"

PROFILE="${HISTB_DIR}/env.sh"
BUILD_ALL="${HISTB_DIR}/build-all.sh"
BUILD_KERNEL="${HISTB_DIR}/kernel-612/stage-kernel.sh"
STAGE_KMOD="${HISTB_DIR}/kernel-612/stage-kmod.sh"
SYNC_KMOD="${HISTB_DIR}/kernel-612/sync-rootbox-kmod.sh"
BOOTARGS="${HISTB_DIR}/sdk-configs/hi3798mv200/emmc_bootargs-6.12.txt"

# ---------------------------------------------------------------- profile -----
# 4.4 stays the default so existing builds do not silently switch kernels.
grep -Fq 'export HISTB_KERNEL_SERIES="${HISTB_KERNEL_SERIES:-4.4}"' "${PROFILE}"
grep -Fq '6.12)' "${PROFILE}"
grep -Fq 'requires HISTB_TARGET=mv200' "${PROFILE}"
grep -Fq 'HISTB_KERNEL_612_RELEASE="$(cat "${common_package}/kernel-release.txt")"' "${PROFILE}"
grep -Fq 'HISTB_KERNEL_612_LOCALVERSION="${HISTB_KERNEL_612_RELEASE#6.12.0}"' "${PROFILE}"
# /kmod must be built by the same kernel that boots.
grep -Fq 'HISTB_KMOD_EXPECTED_KERNEL="${HISTB_KERNEL_612_RELEASE}"' "${PROFILE}"
# 6.12 artifacts live outside the vendor 4.4 output tree.
grep -Fq 'build/kernel-612' "${PROFILE}"
grep -Fq 'export HISTB_KERNEL_612_IMAGE=' "${PROFILE}"
grep -Fq 'export HISTB_KERNEL_612_KMOD=' "${PROFILE}"
grep -Fq 'export HISTB_KERNEL_IMAGE="${HISTB_KERNEL_612_IMAGE}"' "${PROFILE}"
grep -Fq 'export HISTB_KMOD_DIR="${HISTB_KERNEL_612_KMOD}"' "${PROFILE}"
# Each series installs its own bootargs; 6.12 must not inherit mmz=.
grep -Fq 'HISTB_SDK_EMMC_BOOTARGS_REL=sdk-configs/hi3798mv200/emmc_bootargs-6.12.txt' "${PROFILE}"

EXPECTED_BOOTARGS_SHA="$(sha256sum "${BOOTARGS}" | awk '{print $1}')"
grep -Fq "HISTB_SDK_EMMC_BOOTARGS_SHA256=${EXPECTED_BOOTARGS_SHA}" "${PROFILE}" || {
  echo "env.sh bootargs checksum does not match ${BOOTARGS}" >&2
  exit 1
}

# ---------------------------------------------------------------- bootargs ----
! grep -q 'mmz=' "${BOOTARGS}" || {
  echo "6.12 bootargs still carry the 4.4 mmz= argument" >&2
  exit 1
}
grep -q 'root=/dev/mmcblk0p7' "${BOOTARGS}"
grep -q 'bootargs_usb=.*root=/dev/sda2 ' "${BOOTARGS}"
grep -q '^bootcmd=.*usb start.*fatload usb [0-9]:[0-9].*HIKERNEL.BIN.*mmc read ' \
  "${BOOTARGS}"

# --------------------------------------------------------------- build-all ----
grep -Fq '"${SCRIPT_DIR}/kernel-612/stage-kernel.sh"' "${BUILD_ALL}"
grep -Fq '"${SCRIPT_DIR}/kernel-612/stage-kmod.sh"' "${BUILD_ALL}"
grep -Fq '"${SCRIPT_DIR}/tests/test-kernel-612-config.sh"' "${BUILD_ALL}"
grep -Fq 'rootbox_vars+=(HI_MODULE_DIR="${HISTB_KMOD_DIR}")' "${BUILD_ALL}"
# The application consumes canonical boot artifacts and never rebuilds the SDK.
grep -Fq 'using bootargs.bin and fastboot.bin from the common SDK package' "${BUILD_ALL}"
! grep -Fq 'make SHELL=/bin/bash prebuilts' "${BUILD_ALL}"
! grep -Fq 'scripts/kernel612/build/platform.sh' "${BUILD_KERNEL}"
! grep -Fq 'scripts/kernel612/build/platform-package.py' "${BUILD_KERNEL}"

grep -Fq 'common-profile.py' "${BUILD_KERNEL}"
! grep -Fq 'make -C ' "${BUILD_KERNEL}"
grep -Fq 'common-profile.py' "${STAGE_KMOD}"
grep -Fq 'cmp "${HISTB_KERNEL_612_IMAGE}"' "${STAGE_KMOD}"
grep -q 'bootargs_tf=.*root=/dev/mmcblk1p2 ' "${BOOTARGS}"
python3 - "${BOOTARGS}" <<'PYCODE'
import sys
from pathlib import Path
entries=dict(line.split('=',1) for line in Path(sys.argv[1]).read_text().splitlines() if '=' in line)
cmd=entries['bootcmd']
assert cmd.index('fatload usb')<cmd.index('fatload mmc')<cmd.index('mmc read')
PYCODE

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
STAGED_KMOD_LOAD="${HISTB_WORK_ROOT:-${HISTB_DIR}/..}/build/kernel-612/kmod/load"
if [[ -f "${STAGED_KMOD_LOAD}" ]]; then
  grep -Fq 'insmod rtl8xxxu.ko' "${STAGED_KMOD_LOAD}" || {
    echo "staged /kmod/load does not insert rtl8xxxu.ko: ${STAGED_KMOD_LOAD}" >&2
    exit 1
  }
fi
# The kernel package lives in the SDK tree.  A workspace checkout keeps it next
# to the project (../../), while a repo-local checkout keeps it beside the port
# directory (../); probe both instead of hard-coding one layout.
CANDIDATE_CONFIG=
for sdk_candidate in \
    "${HISTB_KERNEL_612_SDK:-}" \
    "${HISTB_DIR}/../../HiSTBLinuxV100R005C00SPC060-6.12" \
    "${HISTB_DIR}/../HiSTBLinuxV100R005C00SPC060-6.12" \
    "${HISTB_WORK_ROOT:-}/HiSTBLinuxV100R005C00SPC060-6.12"; do
  [[ -n "${sdk_candidate}" ]] || continue
  if [[ -f "${sdk_candidate}/out/hi3798mv200_6.12/platform/bookworm/kernel-candidate/kernel.config" ]]; then
    CANDIDATE_CONFIG="${sdk_candidate}/out/hi3798mv200_6.12/platform/bookworm/kernel-candidate/kernel.config"
    break
  fi
done
if [[ -n "${CANDIDATE_CONFIG}" ]]; then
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
