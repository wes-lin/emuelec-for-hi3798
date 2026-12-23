#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=env.sh
source "${SCRIPT_DIR}/env.sh" >/dev/null

SDK_CONFIG_SOURCE="${HISTB_SDK_ROOT}/${HISTB_SDK_CONFIG_REL}"
SDK_CONFIG_SHA256="${HISTB_SDK_CONFIG_SHA256}"
SDK_ROOTFS_DEFAULT_MIB="${HISTB_SDK_ROOTFS_DEFAULT_MIB}"
SDK_TARGET_CONFIG_SOURCE="${SCRIPT_DIR}/${HISTB_SDK_TARGET_CONFIG_REL}"
SDK_TARGET_CONFIG_SHA256="${HISTB_SDK_TARGET_CONFIG_SHA256}"
SDK_EMMC_PARTITIONS_SHA256="${HISTB_SDK_EMMC_PARTITIONS_SHA256}"
SDK_EMMC_BOOTARGS_SHA256="${HISTB_SDK_EMMC_BOOTARGS_SHA256}"
SDK_BOARD_CONFIG="${HISTB_SDK_ROOT}/cfg.mak"
SDK_PATCH="${SCRIPT_DIR}/${HISTB_SDK_ROOTBOX_PATCH_REL}"
SDK_PATCH_SHA256="${HISTB_SDK_ROOTBOX_PATCH_SHA256}"
SDK_FASTBOOT_PATCH=""
SDK_FASTBOOT_PATCH_SHA256=""
if [[ -n "${HISTB_SDK_FASTBOOT_PATCH_REL}" ]]; then
  SDK_FASTBOOT_PATCH="${SCRIPT_DIR}/${HISTB_SDK_FASTBOOT_PATCH_REL}"
  SDK_FASTBOOT_PATCH_SHA256="${HISTB_SDK_FASTBOOT_PATCH_SHA256}"
fi

verify_sha256() {
  local path="$1" expected="$2" label="$3" actual
  actual="$(sha256sum "${path}" | awk '{print $1}')"
  if [[ "${actual}" != "${expected}" ]]; then
    echo "${label} checksum mismatch: ${actual} (expected ${expected})" >&2
    exit 1
  fi
}

[[ -f "${SDK_CONFIG_SOURCE}" ]] || {
  echo "pinned SDK board configuration is missing: ${SDK_CONFIG_SOURCE}" >&2
  echo "  selected target: ${HISTB_TARGET} (${HISTB_TARGET_ID})" >&2
  echo "  HISTB_SDK_ROOT:  ${HISTB_SDK_ROOT}" >&2
  exit 1
}
verify_sha256 "${SDK_CONFIG_SOURCE}" "${SDK_CONFIG_SHA256}" "pinned SDK configuration"

if [[ "${HISTB_KERNEL_612}" = 1 ]]; then
  # SDK owns the board config, partitions, bootloader and boot environment.
  # The application may stage rootfs integration but must not overwrite them.
  #
  # The rootfs size is the one exception: `make extfs` sizes and names the
  # sparse image from cfg.mak's CFG_HI_EMMC_ROOTFS_SIZE, so a stale value
  # emits rootfs_<other>M.ext4 while env.sh looks for
  # ${HISTB_ROOTFS_IMAGE}.  Pin that single key to the profile instead of
  # replacing the SDK-owned board configuration.
  installed_rootfs_mib="$(awk -F= '$1 == "CFG_HI_EMMC_ROOTFS_SIZE" { print $2; count++ } END { if (count != 1) exit 1 }' \
    "${SDK_BOARD_CONFIG}")" || {
    echo "${SDK_BOARD_CONFIG} does not declare exactly one CFG_HI_EMMC_ROOTFS_SIZE" >&2
    exit 1
  }
  if [[ "${installed_rootfs_mib}" != "${HISTB_ROOTFS_SIZE_MIB}" ]]; then
    sed -i "s/^CFG_HI_EMMC_ROOTFS_SIZE=.*$/CFG_HI_EMMC_ROOTFS_SIZE=${HISTB_ROOTFS_SIZE_MIB}/" \
      "${SDK_BOARD_CONFIG}"
  fi
  [[ "$(grep -c "^CFG_HI_EMMC_ROOTFS_SIZE=${HISTB_ROOTFS_SIZE_MIB}$" "${SDK_BOARD_CONFIG}")" = 1 ]] || {
    echo "${SDK_BOARD_CONFIG} does not record CFG_HI_EMMC_ROOTFS_SIZE=${HISTB_ROOTFS_SIZE_MIB}" >&2
    exit 1
  }
  # The SDK prebuilt partition table is what HiTool/HiBurn loads, so its rootfs
  # row must describe the image the build actually emits.  Only that row is
  # rewritten; the rest of the table stays SDK-owned.
  SDK_612_PARTITIONS="${HISTB_SDK_ROOT}/configs/${HISTB_SOC}/prebuilts/emmc_partitions.xml"
  [[ -f "${SDK_612_PARTITIONS}" ]] || {
    echo "SDK eMMC partition table is missing: ${SDK_612_PARTITIONS}" >&2
    exit 1
  }
  sed -i \
    -e "/PartitionName=\"rootfs\"/s/Start=\"[^\"]*\"/Start=\"50M\"/" \
    -e "/PartitionName=\"rootfs\"/s/Length=\"[^\"]*\"/Length=\"${HISTB_ROOTFS_SIZE_MIB}M\"/" \
    -e "/PartitionName=\"rootfs\"/s/SelectFile=\"[^\"]*\"/SelectFile=\"rootfs_${HISTB_ROOTFS_SIZE_MIB}M.ext4\"/" \
    "${SDK_612_PARTITIONS}"
  grep -Fq "PartitionName=\"deviceinfo\"" "${SDK_612_PARTITIONS}" || {
    echo "${SDK_612_PARTITIONS} lacks the p7 deviceinfo partition" >&2
    exit 1
  }
  grep -Fq 'Start="46M" Length="4M" SelectFile="deviceinfo.img"' "${SDK_612_PARTITIONS}" || {
    echo "${SDK_612_PARTITIONS} does not describe deviceinfo at 46M + 4M" >&2
    exit 1
  }
  grep -Fq 'PartitionName="rootfs"' "${SDK_612_PARTITIONS}" &&
    grep -Fq 'Start="50M"' "${SDK_612_PARTITIONS}" || {
    echo "${SDK_612_PARTITIONS} does not start the rootfs at 50M" >&2
    exit 1
  }
  grep -Fq "\"rootfs_${HISTB_ROOTFS_SIZE_MIB}M.ext4\"" "${SDK_612_PARTITIONS}" || {
    echo "${SDK_612_PARTITIONS} does not select rootfs_${HISTB_ROOTFS_SIZE_MIB}M.ext4" >&2
    exit 1
  }
  SDK_612_BOOTARGS="${HISTB_SDK_ROOT}/configs/${HISTB_SOC}/prebuilts/emmc_bootargs.txt"
  [[ -f "${SDK_612_BOOTARGS}" ]] || {
    echo "SDK eMMC bootargs are missing: ${SDK_612_BOOTARGS}" >&2
    exit 1
  }
  grep -Fq ',4M(deviceinfo),' "${SDK_612_BOOTARGS}" || {
    echo "${SDK_612_BOOTARGS} does not carry 4M(deviceinfo) in blkdevparts" >&2
    exit 1
  }
  grep -Fq "root=/dev/${HISTB_ROOTFS_DEVICE}" "${SDK_612_BOOTARGS}" || {
    echo "${SDK_612_BOOTARGS} does not use root=/dev/${HISTB_ROOTFS_DEVICE}" >&2
    exit 1
  }
  python3 "${HISTB_KERNEL_612_SDK}/scripts/kernel612/build/common-profile.py" check \
    --candidate "${HISTB_PLATFORM_WORK:-${HISTB_KERNEL_612_SDK}/out/hi3798mv200_6.12/platform}/bookworm/kernel-candidate"
  SDK_ACTIVE_CONFIG_LABEL=sdk-common
  SDK_ACTIVE_CONFIG_SHA256=$(sha256sum "${SDK_BOARD_CONFIG}" | awk '{print $1}')
else
if [[ -n "${HISTB_SDK_TARGET_CONFIG_REL}" ]]; then
  # Target-owned configuration set.  The pinned upstream file above only proves
  # the SDK tree is the expected release; the installed board config, eMMC
  # partition table and bootargs come from port/sdk-configs/<soc>/ instead.
  [[ -f "${SDK_TARGET_CONFIG_SOURCE}" ]] || {
    echo "target-owned SDK board configuration is missing: ${SDK_TARGET_CONFIG_SOURCE}" >&2
    echo "  selected target: ${HISTB_TARGET} (${HISTB_TARGET_ID})" >&2
    exit 1
  }
  verify_sha256 "${SDK_TARGET_CONFIG_SOURCE}" "${SDK_TARGET_CONFIG_SHA256}" \
    "target SDK board configuration"
  SDK_ACTIVE_CONFIG_LABEL="target-owned"
  SDK_ACTIVE_CONFIG_SHA256="${SDK_TARGET_CONFIG_SHA256}"

  install -m 0644 "${SDK_TARGET_CONFIG_SOURCE}" "${SDK_BOARD_CONFIG}"
  for expected in \
      "CFG_HI_CHIP_TYPE=${HISTB_SOC}" \
      "CFG_HI_64BIT_SYSTEM=y" \
      "CFG_HI_EMMC_ROOTFS_SIZE=${HISTB_ROOTFS_SIZE_MIB}" \
      "CFG_HI_OUT_DIR=${HISTB_BOARD}" \
      "CFG_HI_AARCH64_TOOLCHAINS_NAME=${HISTB_TOOLCHAIN_NAME}"; do
    grep -qx "${expected}" "${SDK_BOARD_CONFIG}" || {
      echo "target SDK board configuration is missing '${expected}'" >&2
      exit 1
    }
  done

  SDK_TARGET_CONFIG_DIR="$(dirname "${SDK_TARGET_CONFIG_SOURCE}")"
  SDK_PREBUILTS_DIR="${HISTB_SDK_ROOT}/configs/${HISTB_SOC}/prebuilts"
  [[ -d "${SDK_PREBUILTS_DIR}" ]] || {
    echo "SDK prebuilts directory is missing: ${SDK_PREBUILTS_DIR}" >&2
    exit 1
  }
  install -m 0644 "${SDK_TARGET_CONFIG_DIR}/emmc_partitions.xml" \
    "${SDK_PREBUILTS_DIR}/emmc_partitions.xml"
  # The vendor 4.4 DTB does not reserve MMZ; bootargs reserve it via mmz=.
  [[ -f "${SCRIPT_DIR}/${HISTB_SDK_EMMC_BOOTARGS_REL}" ]] || {
    echo "target-owned bootargs are missing: ${SCRIPT_DIR}/${HISTB_SDK_EMMC_BOOTARGS_REL}" >&2
    exit 1
  }
  install -m 0644 "${SCRIPT_DIR}/${HISTB_SDK_EMMC_BOOTARGS_REL}" \
    "${SDK_PREBUILTS_DIR}/emmc_bootargs.txt"
  verify_sha256 "${SDK_PREBUILTS_DIR}/emmc_partitions.xml" \
    "${SDK_EMMC_PARTITIONS_SHA256}" "installed eMMC partition table"
  verify_sha256 "${SDK_PREBUILTS_DIR}/emmc_bootargs.txt" \
    "${SDK_EMMC_BOOTARGS_SHA256}" "installed eMMC bootargs"
  # The prebuilt bootargs must describe the same root partition as the profile.
  grep -q "root=/dev/${HISTB_ROOTFS_DEVICE} " "${SDK_PREBUILTS_DIR}/emmc_bootargs.txt" || {
    echo "installed eMMC bootargs do not use root=/dev/${HISTB_ROOTFS_DEVICE}" >&2
    exit 1
  }
  if [[ "${HISTB_TARGET}" = mv200 ]]; then
    grep -Fq ',4M(deviceinfo),' "${SDK_PREBUILTS_DIR}/emmc_bootargs.txt" || {
      echo "installed eMMC bootargs do not define the p7 deviceinfo partition" >&2
      exit 1
    }
    grep -Fq 'PartitionName="deviceinfo"' "${SDK_PREBUILTS_DIR}/emmc_partitions.xml" || {
      echo "installed eMMC partition table lacks the p7 deviceinfo partition" >&2
      exit 1
    }
    grep -Fq 'Start="46M" Length="4M" SelectFile="deviceinfo.img"' \
      "${SDK_PREBUILTS_DIR}/emmc_partitions.xml" || {
      echo "installed eMMC partition table does not place deviceinfo at 46M + 4M" >&2
      exit 1
    }
    grep -Fq 'Start="50M"' "${SDK_PREBUILTS_DIR}/emmc_partitions.xml" || {
      echo "installed eMMC partition table does not start the rootfs at 50M" >&2
      exit 1
    }
  fi
else
  # MV100 keeps using its historical pinned SDK board configuration unchanged.
  SDK_ACTIVE_CONFIG_LABEL="pinned"
  SDK_ACTIVE_CONFIG_SHA256="${SDK_CONFIG_SHA256}"
  install -m 0644 "${SDK_CONFIG_SOURCE}" "${SDK_BOARD_CONFIG}"
  [[ "$(grep -c "^CFG_HI_EMMC_ROOTFS_SIZE=${SDK_ROOTFS_DEFAULT_MIB}$" "${SDK_BOARD_CONFIG}")" = 1 ]] || {
    echo "pinned SDK config no longer has the expected ${SDK_ROOTFS_DEFAULT_MIB} MiB rootfs setting" >&2
    exit 1
  }
  sed -i "s/^CFG_HI_EMMC_ROOTFS_SIZE=${SDK_ROOTFS_DEFAULT_MIB}$/CFG_HI_EMMC_ROOTFS_SIZE=${HISTB_ROOTFS_SIZE_MIB}/" \
    "${SDK_BOARD_CONFIG}"
  grep -qx "CFG_HI_EMMC_ROOTFS_SIZE=${HISTB_ROOTFS_SIZE_MIB}" "${SDK_BOARD_CONFIG}"
fi
fi

[[ -f "${SDK_PATCH}" ]] || {
  echo "SDK rootbox patch is missing: ${SDK_PATCH}" >&2
  echo "  selected target: ${HISTB_TARGET} (${HISTB_TARGET_ID})" >&2
  exit 1
}
verify_sha256 "${SDK_PATCH}" "${SDK_PATCH_SHA256}" "SDK rootbox patch"

if git -C "${HISTB_SDK_ROOT}" apply --reverse --check "${SDK_PATCH}" >/dev/null 2>&1; then
  :
elif git -C "${HISTB_SDK_ROOT}" apply --check "${SDK_PATCH}" >/dev/null 2>&1; then
  git -C "${HISTB_SDK_ROOT}" apply "${SDK_PATCH}"
else
  echo "SDK rootbox.mak is neither the pinned base nor the expected HiSTB patch state" >&2
  echo "  selected target: ${HISTB_TARGET} (${HISTB_TARGET_ID})" >&2
  echo "  patch:           ${SDK_PATCH}" >&2
  exit 1
fi

if [[ "${HISTB_KERNEL_612}" != 1 && -n "${SDK_FASTBOOT_PATCH}" ]]; then
  # MV200 only: enable the hush parser so the stored bootcmd can probe for a
  # USB stick with `if fatload usb ...` and fall back to eMMC.
  [[ -f "${SDK_FASTBOOT_PATCH}" ]] || {
    echo "SDK fastboot patch is missing: ${SDK_FASTBOOT_PATCH}" >&2
    echo "  selected target: ${HISTB_TARGET} (${HISTB_TARGET_ID})" >&2
    exit 1
  }
  verify_sha256 "${SDK_FASTBOOT_PATCH}" "${SDK_FASTBOOT_PATCH_SHA256}" "SDK fastboot patch"
  if git -C "${HISTB_SDK_ROOT}" apply --reverse --check "${SDK_FASTBOOT_PATCH}" >/dev/null 2>&1; then
    :
  elif git -C "${HISTB_SDK_ROOT}" apply --check "${SDK_FASTBOOT_PATCH}" >/dev/null 2>&1; then
    git -C "${HISTB_SDK_ROOT}" apply "${SDK_FASTBOOT_PATCH}"
  else
    echo "SDK fastboot config is neither the pinned base nor the expected HiSTB patch state" >&2
    echo "  selected target: ${HISTB_TARGET} (${HISTB_TARGET_ID})" >&2
    echo "  patch:           ${SDK_FASTBOOT_PATCH}" >&2
    exit 1
  fi

  # The board header is the only place that survives the build: the SDK
  # regenerates include/configs/hi3798mv2x_config.h from cfg.mak on every
  # invocation, so a define placed there is silently dropped.
  FASTBOOT_CONFIG="${HISTB_SDK_ROOT}/source/boot/fastboot/include/configs/hi3798mv2x.h"
  grep -qx '#define CONFIG_SYS_HUSH_PARSER' "${FASTBOOT_CONFIG}" || {
    echo "fastboot hush parser is not enabled in ${FASTBOOT_CONFIG}" >&2
    exit 1
  }

  INSTALLED_BOOTARGS="${HISTB_SDK_ROOT}/configs/${HISTB_SOC}/prebuilts/emmc_bootargs.txt"
  grep -q '^bootcmd=.*usb start.*fatload usb [0-9]:[0-9].*HIKERNEL.BIN.*mmc read ' \
    "${INSTALLED_BOOTARGS}" || {
    echo "installed bootcmd does not probe USB and fall back to eMMC: ${INSTALLED_BOOTARGS}" >&2
    exit 1
  }
  grep -q '^bootargs_usb=.*root=/dev/sda2 ' "${INSTALLED_BOOTARGS}" || {
    echo "installed bootargs_usb does not use root=/dev/sda2: ${INSTALLED_BOOTARGS}" >&2
    exit 1
  }

  # The kernel loaded from the stick has to mount its own rootfs, so the USB
  # host controllers must not be modules: the vendor defconfig builds
  # xhci-plat/ehci-platform/ohci-platform as =m, and those .ko files live on the
  # very /dev/sda2 the kernel is trying to mount.  The kernel panics with
  # "VFS: Unable to mount root fs" before any module can be loaded.  The DTS
  # nodes are generic-xhci / generic-ehci / generic-ohci, so these three platform
  # drivers are the ones that matter.  Both copies are pinned because
  # source/kernel/Makefile copies linux-4.4.y.patch over linux-4.4.y on every
  # make invocation, and that copy is what the defconfig target reads.

    for defconfig in \
        "${HISTB_SDK_ROOT}/source/kernel/linux-4.4.y.patch/arch/arm64/configs/hi3798mv200_defconfig" \
        "${HISTB_SDK_ROOT}/source/kernel/linux-4.4.y/arch/arm64/configs/hi3798mv200_defconfig"; do
      [[ -f "${defconfig}" ]] || {
        echo "kernel defconfig is missing: ${defconfig}" >&2
        exit 1
      }
      sed -i \
        -e 's/^CONFIG_USB_XHCI_PLATFORM=m$/CONFIG_USB_XHCI_PLATFORM=y/' \
        -e 's/^CONFIG_USB_EHCI_HCD_PLATFORM=m$/CONFIG_USB_EHCI_HCD_PLATFORM=y/' \
        -e 's/^CONFIG_USB_OHCI_HCD_PLATFORM=m$/CONFIG_USB_OHCI_HCD_PLATFORM=y/' \
        "${defconfig}"
      for expected in \
          CONFIG_USB_XHCI_PLATFORM=y \
          CONFIG_USB_EHCI_HCD_PLATFORM=y \
          CONFIG_USB_OHCI_HCD_PLATFORM=y; do
        grep -qx "${expected}" "${defconfig}" || {
          echo "kernel defconfig lacks '${expected}': ${defconfig}" >&2
          exit 1
        }
      done
    done
fi

grep -Fq 'HISTB_EMUELEC_ROOTFS_OVERLAY ?= $(HISTB_EMUELEC_TOOL_ROOT)/rootfs-overlay' \
  "${HISTB_SDK_ROOT}/rootbox.mak"
grep -Fq '$(AT)cp -arf $(HISTB_EMUELEC_ROOTFS_OVERLAY)/. $(HI_ROOTBOX_DIR)/' \
  "${HISTB_SDK_ROOT}/rootbox.mak"
# CFG_HI_ROOTFS_STRIP runs `find .../usr/ | xargs strip` over the composed
# rootbox.  histb-mbr-grow, resize2fs and histb-deviceinfo are already-stripped
# static helpers owned by this port; the vendor pass rewrites their ELF section
# headers (drops .note/.comment), so the shipped bytes stop matching the staged
# overlay and check-rootfs-image's integration gate fails.  Exclude the
# helpers from the vendor strip so the image always carries exactly the staged
# bytes.  Applied idempotently per helper because the SDK tree is a fresh
# checkout on some build hosts.
for excluded_helper in histb-mbr-grow resize2fs histb-deviceinfo; do
  if ! grep -Fq "! -path '*/usr/sbin/${excluded_helper}'" "${HISTB_SDK_ROOT}/rootbox.mak"; then
    sed -i \
      "s#\$(HI_ROOTBOX_DIR)/usr/ #\$(HI_ROOTBOX_DIR)/usr/ ! -path '*/usr/sbin/${excluded_helper}' #g" \
      "${HISTB_SDK_ROOT}/rootbox.mak"
  fi
done
for excluded_helper in histb-mbr-grow resize2fs histb-deviceinfo; do
  grep -Fq "! -path '*/usr/sbin/${excluded_helper}'" "${HISTB_SDK_ROOT}/rootbox.mak" || {
    echo "rootbox.mak strip rule does not exclude /usr/sbin/${excluded_helper}" >&2
    exit 1
  }
done
for required in \
  rootfs-overlay/etc/init.d/rcS \
  rootfs-overlay/etc/init.d/S01udev \
  rootfs-overlay/etc/init.d/S05histb-resize-root \
  rootfs-overlay/etc/init.d/S90modules \
  rootfs-overlay/etc/init.d/S80histb-hostname \
  rootfs-overlay/etc/init.d/S81histb-network \
  rootfs-overlay/etc/init.d/S82dropbear \
  rootfs-overlay/etc/init.d/S93histb-wifi \
  rootfs-overlay/etc/init.d/S94histb-time \
  rootfs-overlay/etc/init.d/S91histb-tf-storage \
  rootfs-overlay/etc/init.d/S95emuelec \
  rootfs-overlay/usr/sbin/histb-resize-root \
  rootfs-overlay/usr/sbin/histb-mbr-grow \
  rootfs-overlay/usr/sbin/resize2fs \
  rootfs-overlay/usr/sbin/histb-deviceinfo \
  rootfs-overlay/usr/bin/histb-emuelec-supervisor \
  rootfs-overlay/usr/bin/histb-emuelec-stop \
  rootfs-overlay/usr/bin/histb-storage-init \
  rootfs-overlay/usr/bin/histb-storage-guard \
  rootfs-overlay/usr/bin/histb-time-sync \
  rootfs-overlay/usr/bin/histb-tf-storage \
  rootfs-overlay/usr/bin/histb-tf-core-select \
  rootfs-overlay/usr/bin/histb-ssh \
  rootfs-overlay/usr/bin/batocera-info \
  rootfs-overlay/usr/bin/batocera-version \
  rootfs-overlay/usr/bin/batocera-wifi \
  rootfs-overlay/usr/bin/batocera-config \
  rootfs-overlay/emuelec/scripts/emuelec-utils \
  rootfs-overlay/emuelec/scripts/batocera/batocera-wifi \
  rootfs-overlay/emuelec/scripts/batocera/batocera-config \
  target/install-release.sh; do
  [[ -x "${SCRIPT_DIR}/${required}" ]] || {
    echo "missing executable SDK integration input: ${SCRIPT_DIR}/${required}" >&2
    exit 1
  }
done

# Dropbear implements SSH login and the "subsystem sftp" exec, but the SFTP
# protocol itself lives in a helper binary at the absolute path compiled into
# dropbear (2026.94 uses /usr/libexec/sftp-server).  The EmuELEC rootfs never
# shipped it, so SSH login worked while every SFTP client failed on the device
# with "sh: /usr/libexec/sftp-server: not found".  Validate the pinned helper
# before it is staged so a corrupted or wrong-architecture blob cannot ship.
"${SCRIPT_DIR}/checks/check-sftp-server.sh"

# The 4.4 SDK release tree has no .git metadata, where `git diff --check`
# fails with "Not a git repository".  Only run the whitespace gate when the
# SDK actually is a Git checkout (the 6.12 SDK is).
if [[ -d "${HISTB_SDK_ROOT}/.git" ]]; then
  git -C "${HISTB_SDK_ROOT}" diff --check -- rootbox.mak
fi

# The SPC060-2 extfs rule calls $(ROOTFS_SRC_DIR)/scripts/check_sparse_ext4.py,
# but that release tree does not ship the file, so `make extfs` would abort
# after make_ext4fs has already produced a valid image.  Install the port's
# structural checker at the expected path (idempotent, content-compared) so the
# vendor Makefile gate works without patching the vendor Makefile.
SPARSE_CHECK_SOURCE="${SCRIPT_DIR}/images/check_sparse_ext4.py"
SPARSE_CHECK_DEST="${HISTB_SDK_ROOT}/source/rootfs/scripts/check_sparse_ext4.py"
[[ -f "${SPARSE_CHECK_SOURCE}" ]] || {
  echo "port sparse ext4 checker is missing: ${SPARSE_CHECK_SOURCE}" >&2
  exit 1
}
mkdir -p "$(dirname "${SPARSE_CHECK_DEST}")"
if [[ "${HISTB_KERNEL_612}" != 1 ]] && ! cmp -s "${SPARSE_CHECK_SOURCE}" "${SPARSE_CHECK_DEST}"; then
  install -m 0755 "${SPARSE_CHECK_SOURCE}" "${SPARSE_CHECK_DEST}"
fi
[[ -x "${SPARSE_CHECK_DEST}" ]] || {
  echo "installed sparse ext4 checker is not executable: ${SPARSE_CHECK_DEST}" >&2
  exit 1
}

# The checked-in rootfs overlay is target neutral.  Stage a per-target copy so
# the rootfs identity (root partition, data partition and marker) matches the
# selected profile instead of the historical MV100 p9 layout.  build-all.sh
# passes this staged directory to the SDK as HISTB_EMUELEC_ROOTFS_OVERLAY.
ROOTFS_OVERLAY_SOURCE="${SCRIPT_DIR}/rootfs-overlay"
ROOTFS_OVERLAY_STAGE="${HISTB_WORK_ROOT}/build/rootfs-overlay"
case "${ROOTFS_OVERLAY_STAGE}" in
  "${HISTB_WORK_ROOT}/build/"*) ;;
  *) echo "unsafe rootfs overlay staging path: ${ROOTFS_OVERLAY_STAGE}" >&2; exit 1 ;;
esac
rm -rf -- "${ROOTFS_OVERLAY_STAGE}"
mkdir -p "${ROOTFS_OVERLAY_STAGE}"
cp -a "${ROOTFS_OVERLAY_SOURCE}/." "${ROOTFS_OVERLAY_STAGE}/"
# Resize helpers are static, so ABI only has to match the target ELF class.
# The checked-in overlay carries the AArch64 set for mv200; the 32-bit mv100
# profile swaps in the armhf pair produced by build-resize-helper.sh.
RESIZE_BIN_DIR="${SCRIPT_DIR}/resize-bin"
case "${HISTB_EXPECTED_ELF_CLASS}" in
  ELF64) RESIZE_ABI=aarch64 ;;
  ELF32) RESIZE_ABI=armhf ;;
  *) echo "unknown ELF class for resize helpers: ${HISTB_EXPECTED_ELF_CLASS}" >&2; exit 1 ;;
esac
for helper in histb-mbr-grow resize2fs histb-deviceinfo; do
  [[ -x "${RESIZE_BIN_DIR}/${helper}.${RESIZE_ABI}" ]] || {
    echo "missing ${RESIZE_ABI} resize helper: ${RESIZE_BIN_DIR}/${helper}.${RESIZE_ABI}" >&2
    echo "run scripts/kernel612/build/build-resize-helper.sh first" >&2
    exit 1
  }
  install -m 0755 "${RESIZE_BIN_DIR}/${helper}.${RESIZE_ABI}" "${ROOTFS_OVERLAY_STAGE}/usr/sbin/${helper}"
done
rm -f "${ROOTFS_OVERLAY_STAGE}/etc/histb-emuelec-"*"-root-storage-v1" 2>/dev/null || true
# The pinned SFTP helper is AArch64 only.  Staging it into the 32-bit MV100
# rootfs would ship an ELF64 payload whose interpreter does not exist there, so
# keep that profile free of it (SSH login is unaffected either way).
if [[ "${HISTB_TARGET}" != mv200 ]]; then
  rm -f "${ROOTFS_OVERLAY_STAGE}/usr/libexec/sftp-server"
fi
printf '%s\n' "${HISTB_STORAGE_MARKER}" \
  >"${ROOTFS_OVERLAY_STAGE}/etc/${HISTB_STORAGE_MARKER}"
# MV200 rootfs images are also booted from the USB boot disk, whose root is
# /dev/sda2 instead of the eMMC p7 partition.  Record that second accepted root
# device so histb-storage-guard allows both boot paths.
USB_ROOT_DEVICE=
TF_ROOT_DEVICE=
if [[ "${HISTB_BOARD}" = hi3798mv2dmo ]]; then
  USB_ROOT_DEVICE="${HISTB_USB_ROOT_DEVICE:-/dev/sda2}"
  USB_ROOT_DEVICE="${USB_ROOT_DEVICE#/dev/}"
  # The same MV200 image can boot from an SD/TF card, where the ext4 root is
  # /dev/mmcblk1p2.  Record that third accepted root device as well.
  TF_ROOT_DEVICE="${HISTB_TF_ROOT_DEVICE:-/dev/mmcblk1p2}"
  TF_ROOT_DEVICE="${TF_ROOT_DEVICE#/dev/}"
fi
cat >"${ROOTFS_OVERLAY_STAGE}/etc/histb-emuelec-root-storage.conf" <<EOF
# Generated by tools/histb/prepare-sdk-integration.sh; do not edit on target.
target=${HISTB_TARGET_ID}
root_device=${HISTB_ROOTFS_DEVICE}
usb_root_device=${USB_ROOT_DEVICE}
tf_root_device=${TF_ROOT_DEVICE}
root_partition=${HISTB_ROOTFS_PART}
data_device=${HISTB_DATA_DEVICE}
marker=${HISTB_STORAGE_MARKER}
EOF
chmod 0644 "${ROOTFS_OVERLAY_STAGE}/etc/histb-emuelec-root-storage.conf" \
  "${ROOTFS_OVERLAY_STAGE}/etc/${HISTB_STORAGE_MARKER}"

# Kernel module policy.  MV100 boots an Ecoo Android kernel with built-in
# display/Mali drivers and must never insert the SDK /kmod tree.  MV200 boots
# the HiSTB SDK kernel, whose hi_fb/mali/hdmi drivers are loadable modules;
# S90modules loads them only when the running release matches this value.
cat >"${ROOTFS_OVERLAY_STAGE}/etc/default/histb-kmod" <<EOF
# Generated by tools/histb/prepare-sdk-integration.sh; do not edit on target.
HISTB_KMOD_LOAD=${HISTB_KMOD_LOAD}
HISTB_KMOD_EXPECTED_KERNEL=${HISTB_KMOD_EXPECTED_KERNEL}
EOF
chmod 0644 "${ROOTFS_OVERLAY_STAGE}/etc/default/histb-kmod"

# The MV200 4.4 SDK layout gained a 4 MiB p7 deviceinfo partition whose
# 512 KiB record is generated from configs/deviceinfo.example (or the
# git-ignored build/deviceinfo.local with real MAC/SN/OUI/HW).  The vendor
# `make prebuilts` target also writes it, but the EmuELEC application build
# never runs that target, so stage the image next to the rootfs here.  The
# 6.12 SDK owns its own candidate package; MV100 has no deviceinfo partition.
if [[ "${HISTB_KERNEL_612}" != 1 && "${HISTB_TARGET}" = mv200 ]]; then
  DEVICEINFO_TOOL="${HISTB_DEVICEINFO_TOOL:-${HISTB_WORK_ROOT}/scripts/deviceinfo.py}"
  if [[ -n "${HISTB_DEVICEINFO_INPUT:-}" ]]; then
    DEVICEINFO_INPUT="${HISTB_DEVICEINFO_INPUT}"
  elif [[ -f "${HISTB_WORK_ROOT}/build/deviceinfo.local" ]]; then
    DEVICEINFO_INPUT="${HISTB_WORK_ROOT}/build/deviceinfo.local"
  elif [[ -f "${HISTB_WORK_ROOT}/configs/deviceinfo.example" ]]; then
    DEVICEINFO_INPUT="${HISTB_WORK_ROOT}/configs/deviceinfo.example"
  else
    echo "missing deviceinfo input (set HISTB_DEVICEINFO_INPUT)" >&2
    exit 1
  fi
  [[ -f "${DEVICEINFO_TOOL}" ]] || {
    echo "deviceinfo generator is missing: ${DEVICEINFO_TOOL}" >&2
    exit 1
  }
  [[ -f "${DEVICEINFO_INPUT}" ]] || {
    echo "deviceinfo input is missing: ${DEVICEINFO_INPUT}" >&2
    exit 1
  }
  DEVICEINFO_OUTPUT="${HISTB_OUT_ROOT}/image/emmc_image/deviceinfo.img"
  mkdir -p "$(dirname "${DEVICEINFO_OUTPUT}")"
  python3 "${DEVICEINFO_TOOL}" generate \
    --input "${DEVICEINFO_INPUT}" --output "${DEVICEINFO_OUTPUT}"
  [[ "$(stat -c %s "${DEVICEINFO_OUTPUT}")" = 524288 ]] || {
    echo "deviceinfo image has an unexpected size: ${DEVICEINFO_OUTPUT}" >&2
    exit 1
  }
fi

echo "SDK integration ready: ${HISTB_BOARD} (${SDK_ACTIVE_CONFIG_LABEL}) config ${SDK_ACTIVE_CONFIG_SHA256}, ${HISTB_ROOTFS_PART} rootfs ${HISTB_ROOTFS_SIZE_MIB} MiB"
echo "Rootfs overlay staged for /dev/${HISTB_ROOTFS_DEVICE}: ${ROOTFS_OVERLAY_STAGE}"
