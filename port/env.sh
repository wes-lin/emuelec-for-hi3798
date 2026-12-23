#!/usr/bin/env bash

# Cross-build environment for the HiSTB EmuELEC application overlay.
# Source this file; it changes only the current shell environment.
#
# Target profiles (select with HISTB_TARGET):
#   mv100  Hi3798MV100, 32-bit ARMv7 softfp, nine-partition layout (default)
#   mv200  Hi3798MV200, 64-bit AArch64,      eight-partition layout
#
# The MV100 profile is the historical, byte-for-byte behaviour of this port.
# The MV200 profile follows HiSTBLinuxV100R005C00SPC060-4.4
# (configs/hi3798mv200/hi3798mv2dmo_hi3798mv200_cfg.mak and
# configs/hi3798mv200/prebuilts/emmc_partitions.xml).

if [[ -n "${BASH_SOURCE[0]:-}" ]]; then
  HISTB_TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
else
  echo "env.sh must be sourced from bash" >&2
  return 1
fi

# Normal operation sources this file from <repo>/emuelec/tools/histb, where the
# EmuELEC checkout is two levels up.  Developers and tests can also source the
# original <repo>/port copy: there <repo>/emuelec is the checkout and <repo> is
# the workspace root, which is identified by WORKSPACE.lock.
HISTB_TOOLS_PARENT="$(cd "${HISTB_TOOLS_DIR}/../.." && pwd)"
if [[ -f "${HISTB_TOOLS_DIR}/../WORKSPACE.lock" ]]; then
  HISTB_REPO_ROOT="$(cd "${HISTB_TOOLS_DIR}/.." && pwd)"
  export HISTB_EMUELEC_ROOT="$(cd "${HISTB_REPO_ROOT}/emuelec" && pwd)"
  HISTB_WORK_ROOT_DEFAULT="${HISTB_REPO_ROOT}"
else
  export HISTB_EMUELEC_ROOT="${HISTB_TOOLS_PARENT}"
  HISTB_WORK_ROOT_DEFAULT="$(dirname "${HISTB_EMUELEC_ROOT}")"
fi
export HISTB_WORK_ROOT="$(readlink -m "${HISTB_WORK_ROOT:-${HISTB_WORK_ROOT_DEFAULT}}")"

# The SDK rootbox hook (rootbox.mak) resolves its tool root through
# HISTB_EMUELEC_TOOL_ROOT.  This port lives in <repo>/port, which is the
# historical <repo>/emuelec/tools/histb directory, so point the hook here;
# otherwise it falls back to a non-existent <work>/emuelec/tools/histb and
# rootbox_compose fails at target/install-release.sh.
export HISTB_EMUELEC_TOOL_ROOT="${HISTB_TOOLS_DIR}"
# Git metadata lives in the enclosing project checkout.  Resolve it from the
# tool directory so both historical layouts work: <repo>/emuelec/tools/histb
# and this port's <repo>/port.
HISTB_GIT_ROOT="$(git -C "${HISTB_TOOLS_DIR}" rev-parse --show-toplevel 2>/dev/null || true)"
if [[ -z "${HISTB_GIT_ROOT}" ]]; then
  HISTB_GIT_ROOT="${HISTB_EMUELEC_ROOT}"
fi
export HISTB_GIT_ROOT

# Keep source, cache and output on a Linux ext filesystem.  The public recipe
# intentionally does not encode the maintainer's workstation path.
HISTB_WORK_FS="$(stat -f -c %T "${HISTB_WORK_ROOT}" 2>/dev/null || true)"
case "${HISTB_WORK_FS}" in
  ext2/ext3|ext4) ;;
  *)
    echo "work root is not the isolated ext filesystem: ${HISTB_WORK_ROOT} (${HISTB_WORK_FS:-unknown})" >&2
    return 1
    ;;
esac

export HISTB_TARGET="${HISTB_TARGET:-mv100}"

case "${HISTB_TARGET}" in
  mv100)
    HISTB_SOC=hi3798mv100
    HISTB_BOARD=hi3798mdmo1g
    HISTB_SDK_CONFIG_REL="configs/hi3798mv100/hi3798mdmo1g_hi3798mv100_cfg.mak"
    HISTB_SDK_CONFIG_SHA256=b73800e5ba039d9e8d67a1c10498e19d69efed24f8801e067ace1b212cdace95
    HISTB_SDK_ROOTFS_DEFAULT_MIB=128

    HISTB_TOOLCHAIN_NAME=arm-histbv310-linux
    HISTB_HOST_TRIPLET=arm-histbv310-linux
    HISTB_ARCH_FLAGS="-mcpu=cortex-a7 -mfloat-abi=softfp -mfpu=vfpv3-d16"
    HISTB_CMAKE_SYSTEM_PROCESSOR=arm
    HISTB_EXPECTED_ELF_CLASS=ELF32
    HISTB_EXPECTED_ELF_MACHINE=ARM
    HISTB_EXPECTED_INTERPRETER=/lib/ld-linux.so.3
    HISTB_ABI_LABEL="ARMv7 EABI5 softfp"
    HISTB_ABI_TOKEN=ARMv7_EABI5_softfp
    HISTB_ABI_DESCRIPTION="ARMv7 EABI5 softfp, Cortex-A7, VFPv3-D16"
    HISTB_MAX_GLIBC=2.24
    HISTB_LIBRETRO_PLATFORM=armv7-cortexa7-softfloat
    HISTB_LIBRETRO_PROCESSOR=arm
    HISTB_LIBRETRO_MAKE_ARCH=
    HISTB_LIBRETRO_ARCH_FLAGS=""
    HISTB_LIBRETRO_HWCAP_CFLAGS="-DHWCAP_NEON=4096 -DHWCAP2_AES=1 -DHWCAP2_SHA1=4 -DHWCAP2_SHA2=8 -DHWCAP2_CRC32=16"
    # Per-core platform overrides; empty means "use HISTB_LIBRETRO_PLATFORM".
    HISTB_LIBRETRO_PLATFORM_GPSP=

    HISTB_LIB_DIR=lib
    HISTB_VENDOR_LIB_SUBDIR=lib/share
    HISTB_ALSA_BUILD_NEEDED=0

    # The board boot partition supplies an Ecoo Android kernel whose display,
    # Mali, HDMI, audio, USB and network drivers are built in.  The SDK /kmod
    # tree targets a different kernel release and must stay unloaded.
    HISTB_KMOD_LOAD=0
    HISTB_KMOD_EXPECTED_KERNEL=4.4.35_ecoo_81082668

    HISTB_ROOTFS_PART=p9
    HISTB_ROOTFS_PART_NUM=9
    HISTB_ROOTFS_DEVICE=mmcblk0p9
    HISTB_DATA_PART_NUM=13
    HISTB_DATA_DEVICE=mmcblk0p13
    HISTB_ROOTFS_SIZE_MIB=6846
    HISTB_ROOTFS_LOGICAL_SIZE=7178551296
    HISTB_ROOTFS_MIN_FREE_BYTES=6442450944
    HISTB_DISK_LAYOUT=nine
    HISTB_DISK_TOTAL_MIB=7456
    HISTB_FLASH_TARGET_DESCRIPTION="EC6108V9C / Hi3798MV100 / verified nine-partition layout"
    HISTB_TARGET_ID=hi3798mv100-hi3798mdmo1g

    # MV100 uses its historical pinned SDK board configuration unchanged.
    HISTB_SDK_TARGET_CONFIG_REL=
    HISTB_SDK_TARGET_CONFIG_SHA256=
    HISTB_SDK_EMMC_PARTITIONS_SHA256=
    HISTB_SDK_EMMC_BOOTARGS_SHA256=
    # rootbox.mak hook for the historical SPC050 tree.
    HISTB_SDK_ROOTBOX_PATCH_REL=patches/SDK-rootbox-HiSTB.patch
    HISTB_SDK_ROOTBOX_PATCH_SHA256=694b1a31a0bd70a6e88e6fe9331760b2f0963c88b154e8081f27f8f2e88b86e1
    # MV100 keeps the original bootloader: no hush parser, no USB bootcmd.
    HISTB_SDK_FASTBOOT_PATCH_REL=
    HISTB_SDK_FASTBOOT_PATCH_SHA256=
    ;;
  mv200)
    HISTB_SOC=hi3798mv200
    HISTB_BOARD=hi3798mv2dmo
    HISTB_SDK_CONFIG_REL="configs/hi3798mv200/hi3798mv2dmo_hi3798mv200_cfg.mak"
    HISTB_SDK_CONFIG_SHA256=d2143d8599c57e09c114e3d14515e198449b45fa4f4c47d0117bb03642cca88c
    HISTB_SDK_ROOTFS_DEFAULT_MIB=384

    HISTB_TOOLCHAIN_NAME=aarch64-histbv100-linux
    HISTB_HOST_TRIPLET=aarch64-histbv100-linux
    HISTB_ARCH_FLAGS="-march=armv8-a"
    HISTB_CMAKE_SYSTEM_PROCESSOR=aarch64
    HISTB_EXPECTED_ELF_CLASS=ELF64
    HISTB_EXPECTED_ELF_MACHINE=AArch64
    HISTB_EXPECTED_INTERPRETER=/lib/ld-linux-aarch64.so.1
    HISTB_ABI_LABEL="AArch64 LP64"
    HISTB_ABI_TOKEN=AArch64_LP64
    HISTB_ABI_DESCRIPTION="AArch64 LP64, ARMv8-A"
    HISTB_MAX_GLIBC=2.22
    HISTB_LIBRETRO_PLATFORM=unix
    HISTB_LIBRETRO_PROCESSOR=aarch64
    HISTB_LIBRETRO_MAKE_ARCH=aarch64
    HISTB_LIBRETRO_ARCH_FLAGS=""
    HISTB_LIBRETRO_HWCAP_CFLAGS=""
    # Per-core platform overrides; empty means "use HISTB_LIBRETRO_PLATFORM".
    # gpsp's generic `unix` branch probes the build host with uname and then
    # selects the x86 dynarec stub, which the AArch64 assembler cannot build.
    # Its dedicated AArch64 branch is named `arm64`.
    HISTB_LIBRETRO_PLATFORM_GPSP=arm64

    HISTB_LIB_DIR=lib64
    HISTB_VENDOR_LIB_SUBDIR=lib64/share
    # The MV200 SDK does not ship a 64-bit alsa-lib in this tree, so the port
    # builds alsa-lib-1.0.28 from third_party/open_source before SDL2.
    HISTB_ALSA_BUILD_NEEDED=1

    # The MV200 SDK kernel builds hi_fb, mali, hdmi and the rest as
    # loadable modules.  Without /kmod/load there is no /dev/fb0 and no
    # /dev/mali, and the EmuELEC supervisor exits while the boot logo
    # stays on screen.
    HISTB_KMOD_LOAD=1
    HISTB_KMOD_EXPECTED_KERNEL=4.4.35_hi3798mv2x

    HISTB_ROOTFS_PART=p8
    HISTB_ROOTFS_PART_NUM=8
    HISTB_ROOTFS_DEVICE=mmcblk0p8
    # The verified eight-partition table adds a 4 MiB p7 deviceinfo partition
    # (MAC/SN/OUI/HW) before the rootfs, and has no separate data partition:
    # the remaining eMMC space is the unnamed "-(others)" tail, so user data
    # lives inside the rootfs and the storage guard must not expect a follow-on
    # data partition (the MV100 profile uses mmcblk0p13 there).
    HISTB_DATA_PART_NUM=0
    HISTB_DATA_DEVICE=none
    HISTB_ROOTFS_SIZE_MIB=512
    HISTB_ROOTFS_LOGICAL_SIZE=536870912
    HISTB_ROOTFS_MIN_FREE_BYTES=67108864
    HISTB_DISK_LAYOUT=eight
    HISTB_DISK_TOTAL_MIB=562
    HISTB_FLASH_TARGET_DESCRIPTION="Hi3798MV200 / verified eight-partition layout"
    HISTB_TARGET_ID=hi3798mv200-hi3798mv2dmo

    # The pinned upstream board config is the 32-bit / 384 MiB default.  This
    # port installs a target-owned 64-bit / 512 MiB configuration set (board
    # config, eMMC partition table and bootargs) and verifies every checksum.
    HISTB_SDK_TARGET_CONFIG_REL=sdk-configs/hi3798mv200/hi3798mv2dmo_hi3798mv200_64bit_cfg.mak
    HISTB_SDK_TARGET_CONFIG_SHA256=2bacddef6697959cf3ae7b3a6dd2b4bf001516fa8e2d8d8f96847002d8bf5435
    HISTB_SDK_EMMC_PARTITIONS_SHA256=f33bbd10fa69b7af24aedc563e25ae5b1313807af66ee5b1f7bde7707b74c7ca
    # 4.4 bootargs reserve MMZ with mmz=ddr,...; the 6.12 SDK owns its bootargs.
    HISTB_SDK_EMMC_BOOTARGS_REL=sdk-configs/hi3798mv200/emmc_bootargs.txt
    HISTB_SDK_EMMC_BOOTARGS_SHA256=e6ef0b0fc4a9f1efd25526b2a9907804b0e969b026efd7e121187d0a8a822a4e
    # SPC060-2 rootbox.mak differs from SPC050 (extra CFG_HI_ROOTFS_STRIP
    # block), so MV200 keeps its own target-owned patch.
    HISTB_SDK_ROOTBOX_PATCH_REL=sdk-configs/hi3798mv200/SDK-rootbox-HiSTB.patch
    HISTB_SDK_ROOTBOX_PATCH_SHA256=6743995351664a81a68b3036fc7689113e7f04d37f0d352429a1d2d436239aae
    # The vendor fastboot is built without CONFIG_SYS_HUSH_PARSER, so its
    # bootcmd cannot branch on whether a USB stick is present.  MV200 enables
    # the parser that already ships in source/boot/fastboot/common/hush.c.
    HISTB_SDK_FASTBOOT_PATCH_REL=sdk-configs/hi3798mv200/SDK-fastboot-hush.patch
    HISTB_SDK_FASTBOOT_PATCH_SHA256=0c41c28b7dd05ed62def6888ddcee7e78df6d80565818caf04b02650a2110565
    ;;
  *)
    echo "unsupported HISTB_TARGET: ${HISTB_TARGET} (expected mv100 or mv200)" >&2
    return 1
    ;;
esac

# Kernel series -----------------------------------------------------------
# The MV200 port can keep the vendor SPC060 4.4 kernel (historical default) or
# boot the ported 6.12 kernel.  MV100 has no 6.12 kernel, DTS or driver
# support, so that combination is rejected instead of silently shipping a
# mismatched kernel/module pair.  Selecting 6.12 also changes the expected
# module release, because /kmod/load must insert modules built by that kernel.
export HISTB_KERNEL_SERIES="${HISTB_KERNEL_SERIES:-4.4}"
case "${HISTB_KERNEL_SERIES}" in
  4.4)
    HISTB_KERNEL_612=0
    ;;
  6.12)
    if [[ "${HISTB_TARGET}" != mv200 ]]; then
      echo "HISTB_KERNEL_SERIES=6.12 requires HISTB_TARGET=mv200 (current: ${HISTB_TARGET})" >&2
      return 1
    fi
    HISTB_KERNEL_612=1
    # Full runtime and theme plus at least 64 MiB free in the shared image.
    # eMMC p8 starts at 50 MiB and extends to the end of the device.
    HISTB_ROOTFS_SIZE_MIB=768
    HISTB_ROOTFS_LOGICAL_SIZE=$((HISTB_ROOTFS_SIZE_MIB * 1024 * 1024))
    HISTB_DISK_TOTAL_MIB=$((50 + HISTB_ROOTFS_SIZE_MIB))
    # Release string embedded in the SDK kernel image and in every shipped
    # module's vermagic.
    common_sdk="${HISTB_KERNEL_612_SDK:-${HISTB_SDK_ROOT:-${HISTB_WORK_ROOT}/sdk}}"
    common_package="${HISTB_PLATFORM_WORK:-${common_sdk}/out/hi3798mv200_6.12/platform}/bookworm/kernel-candidate"
    if [[ -f "${common_package}/kernel-release.txt" ]]; then
      HISTB_KERNEL_612_RELEASE="$(cat "${common_package}/kernel-release.txt")"
    else
      HISTB_KERNEL_612_RELEASE="6.12.0-$(bash "${common_sdk}/scripts/kernel612/build/release-date.sh")"
    fi
    HISTB_KMOD_EXPECTED_KERNEL="${HISTB_KERNEL_612_RELEASE}"
    ;;
  *)
    echo "unsupported HISTB_KERNEL_SERIES: ${HISTB_KERNEL_SERIES} (expected 4.4 or 6.12)" >&2
    return 1
    ;;
esac

# External media may need more room than the fixed eMMC rootfs partition.
# Require an explicit disk-only build so this cannot enlarge an eMMC package.
if [[ -n "${HISTB_EXTERNAL_ROOTFS_SIZE_MIB:-}" ]]; then
  [[ "${HISTB_TARGET}" = mv200 && "${HISTB_KERNEL_612}" = 1 &&
     "${HISTB_IMAGE_OUTPUTS:-}" = disk &&
     "${HISTB_EXTERNAL_ROOTFS_SIZE_MIB}" =~ ^[1-9][0-9]{2,4}$ ]] || {
    echo 'External rootfs size requires MV200 / 6.12 and disk-only output' >&2
    return 1
  }
  [[ "${HISTB_EXTERNAL_ROOTFS_SIZE_MIB}" -ge 512 && "${HISTB_EXTERNAL_ROOTFS_SIZE_MIB}" -le 16384 ]] || {
    echo 'External rootfs size must be between 512 and 16384 MiB' >&2
    return 1
  }
  HISTB_ROOTFS_SIZE_MIB=${HISTB_EXTERNAL_ROOTFS_SIZE_MIB}
  HISTB_ROOTFS_LOGICAL_SIZE=$((HISTB_ROOTFS_SIZE_MIB * 1024 * 1024))
fi

export HISTB_SOC HISTB_BOARD HISTB_TARGET HISTB_TARGET_ID
export HISTB_KERNEL_SERIES HISTB_KERNEL_612
export HISTB_SDK_CONFIG_REL HISTB_SDK_CONFIG_SHA256 HISTB_SDK_ROOTFS_DEFAULT_MIB
export HISTB_SDK_TARGET_CONFIG_REL HISTB_SDK_TARGET_CONFIG_SHA256
export HISTB_SDK_EMMC_PARTITIONS_SHA256 HISTB_SDK_EMMC_BOOTARGS_REL HISTB_SDK_EMMC_BOOTARGS_SHA256
export HISTB_SDK_ROOTBOX_PATCH_REL HISTB_SDK_ROOTBOX_PATCH_SHA256
export HISTB_TOOLCHAIN_NAME HISTB_HOST_TRIPLET HISTB_ARCH_FLAGS
export HISTB_CMAKE_SYSTEM_PROCESSOR HISTB_EXPECTED_ELF_CLASS HISTB_EXPECTED_ELF_MACHINE
export HISTB_EXPECTED_INTERPRETER HISTB_ABI_LABEL HISTB_ABI_TOKEN HISTB_ABI_DESCRIPTION
export HISTB_MAX_GLIBC HISTB_LIBRETRO_PLATFORM HISTB_LIBRETRO_PROCESSOR
export HISTB_LIBRETRO_MAKE_ARCH HISTB_LIBRETRO_ARCH_FLAGS HISTB_LIBRETRO_HWCAP_CFLAGS
export HISTB_LIBRETRO_PLATFORM_GPSP
export HISTB_LIB_DIR HISTB_VENDOR_LIB_SUBDIR HISTB_ALSA_BUILD_NEEDED
export HISTB_KMOD_LOAD HISTB_KMOD_EXPECTED_KERNEL
export HISTB_ROOTFS_PART HISTB_ROOTFS_PART_NUM HISTB_ROOTFS_DEVICE HISTB_DATA_PART_NUM
export HISTB_DATA_DEVICE
export HISTB_ROOTFS_SIZE_MIB HISTB_ROOTFS_LOGICAL_SIZE HISTB_ROOTFS_MIN_FREE_BYTES
export HISTB_DISK_LAYOUT HISTB_DISK_TOTAL_MIB HISTB_FLASH_TARGET_DESCRIPTION

# Runtime branding ---------------------------------------------------------
# Bundled EmulationStation theme.  The pinned upstream theme is Alekfull-NX and
# it is the only theme staged into the runtime payload.  Staging, packaging,
# image audit, tests and the launcher consume HISTB_THEME_NAME instead of
# repeating the literal, so a differently branded build only has to set it.
# It must stay one path component: it is interpolated into rm -rf targets and
# verified image paths.
export HISTB_THEME_NAME="${HISTB_THEME_NAME:-Alekfull-NX}"
case "${HISTB_THEME_NAME}" in
  ""|*/*|.|..)
    echo "HISTB_THEME_NAME must be a single path component: ${HISTB_THEME_NAME}" >&2
    return 1
    ;;
esac

# Pin the theme archive and the es_systems.cfg theme names here so staging,
# packaging, the image audit and the tests cannot drift apart.  Every listed
# system name must resolve to assets/logos2/<name>.png and
# assets/arts/<name>.jpg inside the installed theme; arcade, fbneo and mame
# are intentionally distinct so each gets an independent cover.
export HISTB_THEME_COMMIT="9b4e7bea2494f0bed7075d13bf6bf1514b9d2d5f"
export HISTB_THEME_ARCHIVE_NAME="Alekfull-NX-${HISTB_THEME_COMMIT}.tar.gz"
export HISTB_THEME_SOURCE_SHA256="a649ca0fe13529e911a7dc5d53c495811cdcb9fb036451da1ac0c11e776ecb7a"
export HISTB_THEME_SYSTEMS="nes snes gb gba nds megadrive pcengine n64 psx psp arcade fbneo mame pgm pgm2 cps1 cps2 cps3 neogeo dreamcast naomi atomiswave ports"

export HISTB_OUT_ROOT="$(readlink -m "${HISTB_OUT_ROOT:-${HISTB_SDK_ROOT:-${HISTB_WORK_ROOT}/sdk}/out/${HISTB_SOC}/${HISTB_BOARD}}")"
export HISTB_SDK_ROOT="$(readlink -m "${HISTB_SDK_ROOT:-${HISTB_WORK_ROOT}/sdk}")"
export HISTB_TOOLCHAIN_ROOT="$(readlink -m "${HISTB_TOOLCHAIN_ROOT:-${HISTB_SDK_ROOT}/tools/linux/toolchains/${HISTB_TOOLCHAIN_NAME}}")"

# 6.12 kernel artifacts.  They are built from the ported kernel sources in the
# 6.12 SDK tree, but must stay outside the vendor 4.4 output tree so an SDK
# rebuild cannot silently replace a matching kernel with a 4.4 one.  The /kmod
# tree shipped in the rootfs comes from HISTB_KERNEL_612_KMOD, and the eMMC/USB
# kernel image comes from HISTB_KERNEL_612_IMAGE.
if [[ "${HISTB_KERNEL_612}" = 1 ]]; then
  export HISTB_KERNEL_612_SDK="$(readlink -m "${HISTB_KERNEL_612_SDK:-${HISTB_SDK_ROOT}}")"
  export HISTB_KERNEL_612_WORK="$(readlink -m "${HISTB_KERNEL_612_WORK:-${HISTB_WORK_ROOT}/build/kernel-612}")"
  export HISTB_KERNEL_612_IMAGE="${HISTB_KERNEL_612_WORK}/hi_kernel.bin"
  export HISTB_KERNEL_612_KMOD="${HISTB_KERNEL_612_WORK}/kmod"
  # Package/manifest name, so a release cannot mix 4.4 and 6.12 artifacts.
  export HISTB_KERNEL_IMAGE="${HISTB_KERNEL_612_IMAGE}"
  export HISTB_KMOD_DIR="${HISTB_KERNEL_612_KMOD}"
fi

for HISTB_SCOPED_PATH in \
    "${HISTB_EMUELEC_ROOT}" "${HISTB_SDK_ROOT}" \
    "${HISTB_OUT_ROOT}" "${HISTB_TOOLCHAIN_ROOT}"; do
  case "${HISTB_SCOPED_PATH}" in
    "${HISTB_WORK_ROOT}"|"${HISTB_WORK_ROOT}"/*) ;;
    *)
      echo "refusing project path outside ${HISTB_WORK_ROOT}: ${HISTB_SCOPED_PATH}" >&2
      return 1
      ;;
  esac
done
unset HISTB_SCOPED_PATH HISTB_WORK_FS
export HISTB_CROSS_PREFIX="${HISTB_TOOLCHAIN_ROOT}/bin/${HISTB_TOOLCHAIN_NAME}-"

export CC="${HISTB_CROSS_PREFIX}gcc"
export CXX="${HISTB_CROSS_PREFIX}g++"
export AR="${HISTB_CROSS_PREFIX}ar"
export AS="${HISTB_CROSS_PREFIX}as"
export LD="${HISTB_CROSS_PREFIX}ld"
export NM="${HISTB_CROSS_PREFIX}nm"
export OBJCOPY="${HISTB_CROSS_PREFIX}objcopy"
export OBJDUMP="${HISTB_CROSS_PREFIX}objdump"
export RANLIB="${HISTB_CROSS_PREFIX}ranlib"
export READELF="${HISTB_CROSS_PREFIX}readelf"
export STRIP="${HISTB_CROSS_PREFIX}strip"
export CROSS_COMPILE="${HISTB_CROSS_PREFIX}"

if [[ ! -x "${CC}" ]]; then
  echo "HiSTB cross compiler not found: ${CC}" >&2
  return 1
fi

export HISTB_SYSROOT="$(${CC} --print-sysroot)"
export HISTB_VENDOR_INCLUDE="${HISTB_OUT_ROOT}/include"
export HISTB_VENDOR_LIB="${HISTB_OUT_ROOT}/${HISTB_VENDOR_LIB_SUBDIR}"
export HISTB_TARGET_ROOT="${HISTB_OUT_ROOT}/rootbox"
export HISTB_ROOTFS_IMAGE="${HISTB_OUT_ROOT}/image/emmc_image/rootfs_${HISTB_ROOTFS_SIZE_MIB}M.ext4"
export HISTB_ROOTFS_BLOCK_SIZE=4096
export HISTB_ROOTFS_BLOCK_COUNT=$((HISTB_ROOTFS_LOGICAL_SIZE / HISTB_ROOTFS_BLOCK_SIZE))
export HISTB_STORAGE_MARKER="histb-emuelec-${HISTB_ROOTFS_PART}-root-storage-v1"

# MV200 builds alsa-lib itself because the 64-bit vendor tree has no libasound.
export HISTB_ALSA_PREFIX="${HISTB_WORK_ROOT}/build/alsa-lib-1.0.28-histb-prefix"
if [[ "${HISTB_ALSA_BUILD_NEEDED}" = 1 ]]; then
  # The tree is a DESTDIR staging root for the /opt/emuelec runtime prefix, so
  # every installed path is repeated below ${HISTB_ALSA_PREFIX}.
  export HISTB_ALSA_INCLUDE="${HISTB_ALSA_PREFIX}/opt/emuelec/include"
  export HISTB_ALSA_LIBRARY="${HISTB_ALSA_PREFIX}/opt/emuelec/lib/libasound.so"
else
  export HISTB_ALSA_INCLUDE="${HISTB_VENDOR_INCLUDE}"
  export HISTB_ALSA_LIBRARY="${HISTB_VENDOR_LIB}/libasound.so"
fi

if [[ "${HISTB_ARCH_FLAGS}" == *softfp* ]]; then
  # The MV100 vendor binaries are ARM EABI5 softfp. Do not change this to
  # hard-float: it would compile but would not load against the vendor libs.
  :
fi
# The shared runtime is ABI-scoped and built independently of EmuELEC.
if [[ "${HISTB_KERNEL_612}" = 1 ]]; then
  export HISTB_RUNTIME_PREFIX="${HISTB_RUNTIME_PREFIX:-${HISTB_WORK_ROOT}/staging/runtime/mv200-vendor-glibc222}"
  export HISTB_ALSA_INCLUDE="${HISTB_RUNTIME_PREFIX}/include"
  export HISTB_ALSA_LIBRARY="${HISTB_RUNTIME_PREFIX}/lib/libasound.so"
fi
export CPPFLAGS="${CPPFLAGS:-} --sysroot=${HISTB_SYSROOT} -I${HISTB_VENDOR_INCLUDE}"
export CFLAGS="${CFLAGS:-} ${HISTB_ARCH_FLAGS}"
export CXXFLAGS="${CXXFLAGS:-} ${HISTB_ARCH_FLAGS}"
export LDFLAGS="${LDFLAGS:-} --sysroot=${HISTB_SYSROOT} -L${HISTB_VENDOR_LIB} -Wl,-rpath-link,${HISTB_VENDOR_LIB}"

export PATH="${HISTB_TOOLCHAIN_ROOT}/bin:${PATH}"

printf 'HiSTB application build environment\n'
printf '  target:   %s (%s)\n' "${HISTB_TARGET}" "${HISTB_TARGET_ID}"
printf '  compiler: %s\n' "${CC}"
printf '  sysroot:  %s\n' "${HISTB_SYSROOT}"
printf '  vendor:   %s\n' "${HISTB_OUT_ROOT}"
printf '  ABI:      %s\n' "${HISTB_ABI_DESCRIPTION}"
printf '  rootfs:   /dev/%s, %s MiB\n' "${HISTB_ROOTFS_DEVICE}" "${HISTB_ROOTFS_SIZE_MIB}"
