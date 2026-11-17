#!/usr/bin/env bash
# Build a USB-bootable disk image for Hi3798MV200 (HiSTBLinuxV100R005C00SPC060-4.4).
#
# Why this exists
# ---------------
# The MV200 fastboot.bin built by this project enables the hush parser and the
# stored bootcmd probes USB at every boot (`usb start` + `fatload`).  A stick
# with a FAT32 kernel partition and an ext4 rootfs is used automatically when
# present; otherwise the bootcmd falls back to the kernel in eMMC.  The Linux
# kernel has CONFIG_USB_STORAGE/SCSI/BLK_DEV_SD/EXT4 built in.
#
# Produced artifacts (under artifacts/usb-boot):
#   <id>-usb.img        full MBR disk image: p1 FAT32 (HIKERNEL.BIN) + p2 ext4 rootfs
#   <id>-usb.img.sha256
#   README.txt          write/boot/troubleshoot instructions
#   fastboot.bin        bootloader copy that performs the automatic USB probe
#   bootargs.bin        environment copy carrying the auto-detect bootcmd
#
# Environment overrides:
#   HISTB_USB_FAT_MIB          FAT boot partition size in MiB (default 64)
#   HISTB_USB_ROOT_DEVICE      kernel root= device (default /dev/sda2)
#   HISTB_USB_OUT_DIR          output directory (default <work>/artifacts/usb-boot)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../env.sh
source "${SCRIPT_DIR}/env.sh" >/dev/null

if [[ "${HISTB_KERNEL_612}" = 1 ]]; then
    exec "${SCRIPT_DIR}/packaging/package-images.sh" "$@"
fi

if [[ "${HISTB_TARGET}" != mv200 ]]; then
    echo "USB boot packaging requires HISTB_TARGET=mv200 (current: ${HISTB_TARGET})" >&2
    exit 1
fi

IMAGE_DIR="${HISTB_OUT_ROOT}/image/emmc_image"
# 6.12 kernels are staged outside the vendor output tree, so prefer the profile
# image and fall back to the SDK-built 4.4 image for the historical series.
KERNEL_IMAGE="${HISTB_KERNEL_IMAGE:-${IMAGE_DIR}/hi_kernel.bin}"
FASTBOOT_IMAGE="${IMAGE_DIR}/fastboot.bin"
BOOTARGS_IMAGE="${IMAGE_DIR}/bootargs.bin"
ROOTFS_SPARSE="${HISTB_ROOTFS_IMAGE}"
OUT_DIR="${HISTB_USB_OUT_DIR:-${HISTB_WORK_ROOT}/artifacts/usb-boot}"
FAT_MIB="${HISTB_USB_FAT_MIB:-64}"
ROOT_DEVICE="${HISTB_USB_ROOT_DEVICE:-/dev/sda2}"
for required in "${KERNEL_IMAGE}" "${FASTBOOT_IMAGE}" "${BOOTARGS_IMAGE}" "${ROOTFS_SPARSE}"; do
    [[ -f "${required}" ]] || { echo "missing required input: ${required}" >&2; exit 1; }
done

# The MBR/FAT32/ext4 image builder is shared with the Debian media workflow and
# lives in the 6.12 SDK tree (next to align-fip.py and build-resize-helper.sh).
# HISTB_KERNEL_612_SDK is the same SDK the 6.12 kernel is built from.
MEDIA_TOOL="${HISTB_BOOT_MEDIA_TOOL:-}"
for candidate in \
    "${HISTB_KERNEL_612_SDK:-}/scripts/kernel612/build/make-boot-media.py" \
    "${HISTB_SDK_ROOT}/scripts/kernel612/build/make-boot-media.py"; do
    if [[ -f "${candidate}" ]]; then
        MEDIA_TOOL="${candidate}"
        break
    fi
done
[[ -n "${MEDIA_TOOL}" && -f "${MEDIA_TOOL}" ]] || {
    echo "missing shared image builder: make-boot-media.py" >&2
    echo "  looked in HISTB_KERNEL_612_SDK and HISTB_SDK_ROOT" >&2
    echo "  set HISTB_BOOT_MEDIA_TOOL to the script in the 6.12 SDK" >&2
    exit 1
}

# bootargs.bin is a binary env image (4-byte CRC followed by NUL-separated
# key=value pairs), so match it as text without a line-start anchor.
grep -aq 'bootcmd=.*usb start.*fatload usb .*HIKERNEL.BIN' "${BOOTARGS_IMAGE}" || {
    echo "bootargs.bin does not contain the USB auto-detect bootcmd: ${BOOTARGS_IMAGE}" >&2
    echo "  rebuild the bootloader with prepare-sdk-integration.sh + make prebuilts" >&2
    exit 1
}

git_rev="$(git -C "${HISTB_GIT_ROOT}" rev-parse --short=12 HEAD 2>/dev/null || echo unknown)"
stamp="$(date -u +%Y%m%dT%H%M%SZ)"
release_id="histb-emuelec-${stamp}-${git_rev}-${HISTB_ROOTFS_PART}-usb"

mkdir -p "${OUT_DIR}"
rootfs_raw="${OUT_DIR}/${release_id}-rootfs.raw"
image="${OUT_DIR}/${release_id}-usb.img"

echo "==> converting sparse rootfs to raw"
if [[ -f "${rootfs_raw}" ]] && [[ "$(stat -c %s "${rootfs_raw}")" = "${HISTB_ROOTFS_LOGICAL_SIZE}" ]]; then
    echo "    reusing ${rootfs_raw}"
else
    rm -f "${rootfs_raw}"
    python3 "${SCRIPT_DIR}/images/sparse2raw.py" "${ROOTFS_SPARSE}" "${rootfs_raw}"
fi
[[ "$(stat -c %s "${rootfs_raw}")" = "${HISTB_ROOTFS_LOGICAL_SIZE}" ]] || {
    echo "raw rootfs size does not match HISTB_ROOTFS_LOGICAL_SIZE" >&2
    exit 1
}

echo "==> building USB disk image (FAT32 ${FAT_MIB} MiB + ext4 rootfs)"
# Cover existing sparse inputs that predate resize-inode normalization too.
python3 "${SCRIPT_DIR}/checks/check-ext4-resize.py" --repair "${rootfs_raw}"
tune2fs -L SYSTEM "${rootfs_raw}"
rm -f "${image}"
python3 "${MEDIA_TOOL}" \
    --kernel "${KERNEL_IMAGE}" \
    --rootfs "${rootfs_raw}" \
    --output "${image}" \
    --boot-size "${FAT_MIB}M" \
    --label HISTBBOOT \
    --fit-rootfs

echo "==> staging bootloader binaries"
install -m 0644 "${FASTBOOT_IMAGE}" "${OUT_DIR}/fastboot.bin"
install -m 0644 "${BOOTARGS_IMAGE}" "${OUT_DIR}/bootargs.bin"

echo "==> verifying image"
file "${image}" | grep -q "DOS/MBR boot sector" || {
    echo "image is not a DOS/MBR disk image" >&2
    exit 1
}
python3 - "${image}" <<'PY'
import struct, sys, hashlib
path = sys.argv[1]
with open(path, "rb") as handle:
    mbr = handle.read(512)
    if mbr[510:512] != b"\x55\xaa":
        raise SystemExit("missing MBR signature")
    entries = []
    for index in range(2):
        off = 446 + index * 16
        ptype = mbr[off + 4]
        start = struct.unpack_from("<I", mbr, off + 8)[0]
        count = struct.unpack_from("<I", mbr, off + 12)[0]
        entries.append((ptype, start, count))
    p1, p2 = entries
    handle.seek(p1[1] * 512)
    boot = handle.read(512)
    if boot[510:512] != b"\x55\xaa" or boot[82:87] != b"FAT32":
        raise SystemExit("p1 is not a FAT32 volume")
    if boot[71:82].rstrip(b" ") != b"HISTBBOOT":
        raise SystemExit("p1 label is not HISTBBOOT")
    handle.seek(p2[1] * 512 + 1024 + 56)
    magic = handle.read(2)
    if magic != b"\x53\xef":
        raise SystemExit("p2 does not start with an ext4 superblock")
    handle.seek(p2[1] * 512 + 1024 + 120)
    if handle.read(16).rstrip(b"\0") != b"SYSTEM":
        raise SystemExit("p2 label is not SYSTEM")
print("mbr=PASS")
print("p1=type0x%02x start=%d sectors=%d" % p1)
print("p2=type0x%02x start=%d sectors=%d" % p2)
PY

(
    cd "${OUT_DIR}"
    sha256sum "$(basename "${image}")" "${rootfs_raw}" > "${release_id}-usb.sha256"
)

rootfs_sha="$(sha256sum "${rootfs_raw}" | awk '{print $1}')"
image_sha="$(sha256sum "${image}" | awk '{print $1}')"
image_bytes="$(stat -c %s "${image}")"

cat >"${OUT_DIR}/README.txt" <<EOF
artifact=${release_id}-usb.img
image_bytes=${image_bytes}
image_sha256=${image_sha}
rootfs_raw_sha256=${rootfs_sha}
rootfs_logical_bytes=${HISTB_ROOTFS_LOGICAL_SIZE}
kernel_series=${HISTB_KERNEL_SERIES}
kernel_release=${HISTB_KMOD_EXPECTED_KERNEL}
target=${HISTB_TARGET_ID} (${HISTB_FLASH_TARGET_DESCRIPTION})
layout=MBR: p1 FAT32 ${FAT_MIB}MiB (HIKERNEL.BIN) + p2 ext4 rootfs
kernel_source=${KERNEL_IMAGE}
kernel_root_device=${ROOT_DEVICE}
bootloader_fastboot=fastboot.bin
bootloader_bootargs=bootargs.bin

write_to_usb=
  # on the target itself (the stick must be unmounted):
  umount /dev/sda1 2>/dev/null || true
  cat ${release_id}-usb.img | dd of=/dev/sda bs=4M conv=fsync

automatic_switch=
  The MV200 fastboot.bin built by this project probes USB at every boot:
    usb start
    if fatload usb 0:1 0x1FFFFC0 HIKERNEL.BIN; then
        setenv bootargs \${bootargs_usb}; bootm 0x1FFFFC0
    fi
    setenv bootargs \${bootargs_emmc}; mmc read 0 0x1FFFFC0 0x7000 0x10000; bootm 0x1FFFFC0
  Insert the stick before power-on to boot with root on the stick (/dev/sda2);
  remove it and power on to boot entirely from eMMC.  No on-target tool is
  required and the eMMC content is never modified by a USB boot.

install_bootloader=
  # only needed once, on a box that still runs the vendor bootloader
  # (fastboot.bin -> first 1 MiB of /dev/mmcblk0, bootargs.bin -> /dev/mmcblk0p2)
  dd if=fastboot.bin of=/dev/mmcblk0 bs=512 conv=fsync
  dd if=bootargs.bin of=/dev/mmcblk0p2 bs=512 conv=fsync

notes=
  - The USB kernel image is HIKERNEL.BIN in the FAT32 first partition.
  - The root filesystem is /dev/sda2 (ext4) on the stick.
  - Keep the built fastboot.bin/bootargs.bin with this image: older vendor
    bootloaders right after power-on and cannot probe USB.
EOF

echo
echo "PASS: USB boot image is ready"
echo "  image:   ${image}"
echo "  sha256:  ${image_sha}"
echo "  bootldr: ${OUT_DIR}/fastboot.bin + ${OUT_DIR}/bootargs.bin"
echo "  readme:  ${OUT_DIR}/README.txt"
echo "  note:    bootloader auto-detects the stick; root=${ROOT_DEVICE}"
