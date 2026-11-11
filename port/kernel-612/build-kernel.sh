#!/usr/bin/env bash
#
# Build the Hi3798MV200 Linux 6.12 kernel image that this port flashes.
#
# Why this exists
# ---------------
# The ported 6.12 SDK produces a Debian kernel: its Image carries a built-in
# initramfs that hardcodes /dev/mmcblk0p7 and switches to the Debian rootfs.
# EmuELEC boots a busybox rootfs and must also support the USB path
# (root=/dev/sda2), so that initramfs is unusable here.  This script rebuilds
# only the kernel Image from the same 6.12 sources and configuration, with:
#
#   CONFIG_INITRAMFS_SOURCE=""        boot root= directly from the cmdline
#   CONFIG_USB_XHCI_* = y             USB boot needs the host controller before
#                                     any module can be read from the stick
#
# LOCALVERSION is kept identical to the release the verified media/GPU modules
# were built for, so their vermagic still matches and the modules do not have
# to be rebuilt (CONFIG_MODVERSIONS and CONFIG_MODULE_SIG are off).
#
# The result is repacked exactly like Makefile.6.12 does it: Image padded to
# _kernel_size_le, wrapped by mkimage, the validated DTB appended, and the
# uImage packed with BL31 into a FIP named hi_kernel.bin.
#
# Environment overrides:
#   HISTB_KERNEL_612_FORCE=1          rebuild even when the stamp is current
#   HISTB_KERNEL_612_JOBS=<n>         make -j (default: nproc)
#   HISTB_KERNEL_612_BUNDLE=<tarball> explicit kernel-candidate release tarball

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../env.sh
source "${SCRIPT_DIR}/../env.sh" >/dev/null

if [[ "${HISTB_KERNEL_612}" != 1 ]]; then
  echo "kernel-612: HISTB_KERNEL_SERIES is ${HISTB_KERNEL_SERIES}; nothing to build"
  exit 0
fi

SDK="${HISTB_KERNEL_612_SDK}"
SRC="${SDK}/source/kernel/linux-6.12.y"
WORK="${HISTB_KERNEL_612_WORK}"
OBJ="${WORK}/obj"
JOBS="${HISTB_KERNEL_612_JOBS:-$(nproc)}"
CROSS="${SDK}/tools/linux/toolchains/aarch64-gcc12-linux-gnu/bin/aarch64-none-linux-gnu-"
STAMP="${WORK}/.kernel-stamp"

# The 6.12 source tree lives inside the SDK git checkout, so scripts/
# setlocalversion appends '+' to every release (the SDK has local changes).
# Setting LOCALVERSION - to the empty string, not leaving it unset - tells
# setlocalversion not to append the scm suffix, exactly like the SDK's own
# scripts/kernel612/build/platform.sh does.  CONFIG_LOCALVERSION still carries
# the real -20261106 suffix.
export LOCALVERSION=

for required in "${SRC}/Makefile" "${SRC}/scripts/config" "${CROSS}gcc"; do
  [[ -e "${required}" ]] || {
    echo "kernel-612: missing required input: ${required}" >&2
    echo "  HISTB_KERNEL_612_SDK=${SDK}" >&2
    exit 1
  }
done

mkdir -p "${WORK}"

# ---------------------------------------------------------------- candidate --
# The verified media/GPU modules live next to a kernel-candidate directory.  Use
# the newest one in the SDK, or an explicit release tarball.  Both provide the
# base .config, the validated DTB (256 MiB MMZ reservation) and the modules.
CANDIDATE=
if [[ -n "${HISTB_KERNEL_612_BUNDLE:-}" ]]; then
  [[ -f "${HISTB_KERNEL_612_BUNDLE}" ]] || {
    echo "kernel-612: HISTB_KERNEL_612_BUNDLE does not exist: ${HISTB_KERNEL_612_BUNDLE}" >&2
    exit 1
  }
  CANDIDATE="${WORK}/bundle"
  if [[ ! -f "${CANDIDATE}/kernel.config" ]]; then
    rm -rf "${CANDIDATE}"
    mkdir -p "${CANDIDATE}"
    tar xzf "${HISTB_KERNEL_612_BUNDLE}" -C "${CANDIDATE}" --strip-components=1
  fi
else
  CANDIDATE="$(find "${SDK}/out/hi3798mv200_6.12" -maxdepth 3 \
    -type d -name kernel-candidate -path '*/release-*/*' -print 2>/dev/null |
    LC_ALL=C sort | tail -n 1)"
  [[ -n "${CANDIDATE}" ]] || {
    echo "kernel-612: no kernel-candidate release found under ${SDK}/out/hi3798mv200_6.12" >&2
    echo "  set HISTB_KERNEL_612_BUNDLE to hisielec-kernel-6.12.0-*.tar.gz" >&2
    exit 1
  }
fi

for required in "${CANDIDATE}/kernel.config" "${CANDIDATE}/hi3798mv200-hisielec.dtb"; do
  [[ -f "${required}" ]] || {
    echo "kernel-612: kernel candidate is incomplete: ${required}" >&2
    exit 1
  }
done

BASE_CONFIG_SHA="$(sha256sum "${CANDIDATE}/kernel.config" | awk '{print $1}')"
DTB_SHA="$(sha256sum "${CANDIDATE}/hi3798mv200-hisielec.dtb" | awk '{print $1}')"
STAMP_VALUE="${HISTB_KERNEL_SERIES}|${HISTB_KERNEL_612_RELEASE}|${HISTB_KERNEL_612_LOCALVERSION}|${BASE_CONFIG_SHA}|${DTB_SHA}|no-initramfs-usb-y"

if [[ "${HISTB_KERNEL_612_FORCE:-0}" != 1 && -f "${STAMP}" &&
      -f "${HISTB_KERNEL_612_IMAGE}" && -f "${HISTB_KERNEL_612_DTB}" &&
      "$(cat "${STAMP}")" = "${STAMP_VALUE}" ]]; then
  echo "kernel-612: up to date (${HISTB_KERNEL_612_RELEASE}): ${HISTB_KERNEL_612_IMAGE}"
  exit 0
fi

# ---------------------------------------------------------------- build tree --
# Seeding from the SDK's incremental build tree turns a complete kernel build
# into a relink plus a few recompiled files.  A missing tree still works: the
# candidate .config is applied to a fresh output directory.
SEED="${SDK}/out/hi3798mv200_6.12/platform/bookworm/media-probe/kernel"
if [[ ! -f "${OBJ}/.config" ]]; then
  mkdir -p "${OBJ}"
  if [[ -f "${SEED}/.config" ]]; then
    echo "kernel-612: seeding object tree from ${SEED}"
    cp -a "${SEED}/." "${OBJ}/"
  fi
fi

cp -f "${CANDIDATE}/kernel.config" "${OBJ}/.config"

# Apply the EmuELEC-specific delta.  scripts/config keeps the file sorted and
# warns about options that do not exist in this tree.
"${SRC}/scripts/config" --file "${OBJ}/.config" \
  --set-str LOCALVERSION "${HISTB_KERNEL_612_LOCALVERSION}" \
  --disable LOCALVERSION_AUTO \
  --set-str INITRAMFS_SOURCE "" \
  --enable COMPAT \
  --enable COMPAT_32BIT_TIME \
  --enable USB_XHCI_HCD \
  --enable USB_XHCI_PLATFORM \
  --enable USB_XHCI_HI3798MV200 \
  --enable NLS \
  --enable NLS_CODEPAGE_437 \
  --enable NLS_ISO8859_1 \
  --enable NLS_UTF8

make -C "${SRC}" O="${OBJ}" ARCH=arm64 CROSS_COMPILE="${CROSS}" olddefconfig >/dev/null

# The Debian-derived candidate config targets an aarch64-only userland and
# leaves CONFIG_COMPAT off.  The MV200 EmuELEC rootfs, however, boots a 32-bit
# armhf /sbin/init (busybox), so without COMPAT the kernel cannot exec init at
# all.  Keep this gate next to the other direct-root requirements.
grep -qx "CONFIG_COMPAT=y" "${OBJ}/.config" || {
    echo "kernel-612: CONFIG_COMPAT is not built in; the 32-bit EmuELEC init would not run" >&2
    exit 1
}

# COMPAT alone is not enough.  Without COMPAT_32BIT_TIME the time32 compat
# syscalls (nanosleep, clock_gettime, setitimer, utimensat) are not registered,
# so the 32-bit busybox userland sees sleep/timeout fire immediately and
# touch/cp -p fail with ENOSYS.  run-retroarch.sh relies on sleep for both the
# single-instance lock wait and the audio handover wait, so this must stay on.
grep -qx "CONFIG_COMPAT_32BIT_TIME=y" "${OBJ}/.config" || {
    echo "kernel-612: CONFIG_COMPAT_32BIT_TIME is not built in; 32-bit sleep/touch would break" >&2
    exit 1
}

# Gate the options a direct root= boot depends on.  Any of these regressing
# turns into "VFS: Unable to mount root fs" or a missing /dev/fb0 on the board.
check_y() {
  grep -qx "CONFIG_$1=y" "${OBJ}/.config" || {
    echo "kernel-612: CONFIG_$1 is not built in; a direct root= boot would fail" >&2
    exit 1
  }
}
for option in EXT4_FS MMC MMC_BLOCK MMC_DW MMC_DW_HI3798MV200 \
              BLK_DEV_SD DEVTMPFS DEVTMPFS_MOUNT USB_STORAGE \
              USB_XHCI_HCD USB_XHCI_PLATFORM USB_XHCI_HI3798MV200 \
              NLS NLS_CODEPAGE_437 NLS_UTF8; do
  check_y "${option}"
done
grep -qx 'CONFIG_INITRAMFS_SOURCE=""' "${OBJ}/.config" || {
  echo "kernel-612: the Image still carries a built-in initramfs" >&2
  exit 1
}

echo "kernel-612: building Image (${HISTB_KERNEL_612_RELEASE}, -j${JOBS})"
make -C "${SRC}" O="${OBJ}" ARCH=arm64 CROSS_COMPILE="${CROSS}" -j"${JOBS}" Image

KERNEL_RELEASE="$(cat "${OBJ}/include/config/kernel.release")"
if [[ "${KERNEL_RELEASE}" != "${HISTB_KERNEL_612_RELEASE}" ]]; then
  echo "kernel-612: built release '${KERNEL_RELEASE}' but modules expect '${HISTB_KERNEL_612_RELEASE}'" >&2
  echo "  set HISTB_KERNEL_612_LOCALVERSION so 6.12.0 + localversion matches" >&2
  exit 1
fi

# ------------------------------------------------------------------ repack ---
IMAGE="${OBJ}/arch/arm64/boot/Image"
LOADADDR="$(sed -n 's/^HI_KERNEL_6_12_LOADADDR=//p' "${SDK}/cfg.mak.6.12" 2>/dev/null | head -n1)"
LOADADDR="${LOADADDR:-0x02000000}"

install -m 0644 "${IMAGE}" "${HISTB_KERNEL_612_IMAGE_BIN}"
install -m 0644 "${CANDIDATE}/hi3798mv200-hisielec.dtb" "${HISTB_KERNEL_612_DTB}"

UIMAGE_TMP="${HISTB_KERNEL_612_UIMAGE}.tmp"
python3 - "${IMAGE}" "${WORK}/Image.pad" <<'PY'
import struct
import sys

source, target = sys.argv[1], sys.argv[2]
with open(source, "rb") as handle:
    header = handle.read(24)
    payload = handle.read()
# arm64 Image offset 0x10 holds _kernel_size_le (includes BSS).  fastboot
# computes the image end as 64 + ih_size, so the payload must be padded past
# __bss_start or the appended DTB is zeroed by early_map_kernel().
padded = struct.unpack("<Q", header[16:24])[0]
if padded < len(payload):
    padded = len(payload)
with open(target, "wb") as handle:
    handle.write(header)
    handle.write(payload)
    if padded > len(payload):
        handle.write(b"\0" * (padded - len(payload)))
PY

rm -f "${UIMAGE_TMP}"
mkimage -A arm64 -O linux -T kernel -C none \
  -a "${LOADADDR}" -e "${LOADADDR}" \
  -n "Linux-6.12.0_hi3798mv200" -d "${WORK}/Image.pad" "${UIMAGE_TMP}" >/dev/null
cat "${HISTB_KERNEL_612_DTB}" >>"${UIMAGE_TMP}"
mv -f "${UIMAGE_TMP}" "${HISTB_KERNEL_612_UIMAGE}"

BL31="${SDK}/out/hi3798mv200_6.12/bl31.bin"
[[ -f "${BL31}" ]] || BL31="${SDK}/out/hi3798mv200/hi3798mv2dmo/obj64/source/kernel/arm-trusted-firmware/build/hi3798mv200/debug/bl31.bin"
FIP_CREATE="${SDK}/source/kernel/arm-trusted-firmware/tools/fip_create/fip_create"
for required in "${BL31}" "${FIP_CREATE}"; do
  [[ -x "${required}" || -f "${required}" ]] || {
    echo "kernel-612: missing FIP input: ${required}" >&2
    exit 1
  }
done

rm -f "${HISTB_KERNEL_612_IMAGE}"
"${FIP_CREATE}" --bl31 "${BL31}" --bl33 "${HISTB_KERNEL_612_UIMAGE}" \
  "${HISTB_KERNEL_612_IMAGE}" >/dev/null
if [[ -f "${SDK}/scripts/kernel612/build/align-fip.py" ]]; then
  python3 "${SDK}/scripts/kernel612/build/align-fip.py" "${HISTB_KERNEL_612_IMAGE}" >/dev/null
fi

# grep -F (not -q) reads the whole stream: with `set -o pipefail`, -q closes
# the pipe as soon as it matches and strings dies with SIGPIPE, which would make
# a perfectly good Image look like it lacks the version banner.
if ! strings "${HISTB_KERNEL_612_IMAGE}" | grep -F "Linux version ${HISTB_KERNEL_612_RELEASE}" >/dev/null; then
  echo "kernel-612: packed image does not contain 'Linux version ${HISTB_KERNEL_612_RELEASE}'" >&2
  exit 1
fi
if strings "${HISTB_KERNEL_612_IMAGE}" | grep -F "Debian eMMC boot" >/dev/null; then
  echo "kernel-612: packed image still contains the Debian initramfs" >&2
  exit 1
fi

printf '%s\n' "${STAMP_VALUE}" >"${STAMP}"

{
  printf 'release=%s\n' "${HISTB_KERNEL_612_RELEASE}"
  printf 'localversion=%s\n' "${HISTB_KERNEL_612_LOCALVERSION}"
  printf 'kernel_candidate=%s\n' "${CANDIDATE}"
  printf 'kernel_config_sha256=%s\n' "${BASE_CONFIG_SHA}"
  printf 'initramfs=none\n'
  printf 'usb_xhci=builtin\n'
  printf 'loadaddr=%s\n' "${LOADADDR}"
  for artifact in Image hi_kernel.bin uImage hi3798mv200-hisielec.dtb; do
    printf '%s_sha256=%s\n' "${artifact}" \
      "$(sha256sum "${WORK}/${artifact}" | awk '{print $1}')"
  done
} >"${WORK}/kernel-info.txt"

printf 'PASS: kernel 6.12 image is ready\n'
printf '  image: %s\n' "${HISTB_KERNEL_612_IMAGE}"
printf '  dtb:   %s\n' "${HISTB_KERNEL_612_DTB}"
printf '  info:  %s\n' "${WORK}/kernel-info.txt"
