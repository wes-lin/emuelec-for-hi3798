#!/usr/bin/env python3
"""Build a USB-bootable disk image for the Hi3798MV200 fastboot chain.

Why this layout:

  * The vendor fastboot.bin (U-Boot 2010.06, no CONFIG_SYS_HUSH_PARSER) can only
    read files from FAT (`fatload`); it has no ext4/read support.
  * The Linux kernel in this SDK has CONFIG_USB_STORAGE/SCSI/BLK_DEV_SD/EXT4
    built in, so the *root* filesystem may live on USB even when U-Boot only
    understands FAT.

Disk layout produced here (MBR, 512-byte sectors):

    sector 0            MBR (two primary partitions)
    sector 2048         p1  FAT32, <fat-mib> MiB, label HISTBBOOT, holds HIKERNEL.BIN
    p1_end              p2  Linux ext4, raw copy of the p7 rootfs image

The kernel image in p1 is only needed for the optional "usb-full" boot mode
(U-Boot loads the kernel from the stick).  The recommended mode keeps the
kernel in eMMC and only moves the root filesystem to the stick.

Usage:
    mkusbimage.py --kernel hi_kernel.bin --rootfs rootfs.raw --out usb.img
"""

from __future__ import annotations

import argparse
import os
import shutil
import struct
import subprocess
import sys
from pathlib import Path

SECTOR = 512
PART1_START = 2048  # 1 MiB alignment
FAT_NAME = b"HIKERNELBIN"  # 8.3 name: HIKERNEL.BIN
ATTR_ARCHIVE = 0x20
EOC = 0x0FFFFFFF


def die(message: str) -> "NoReturn":
    raise SystemExit(message)


def find_mkfs_fat() -> str:
    for candidate in ("mkfs.fat", "mkfs.vfat", "mkdosfs"):
        path = shutil.which(candidate)
        if path:
            return path
    die("mkfs.fat/mkfs.vfat/mkdosfs is required to build the FAT boot partition")


def run(cmd: list[str]) -> None:
    result = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if result.returncode != 0:
        die("command failed: %s\n%s" % (" ".join(cmd), result.stdout))


def format_fat(path: Path, size_bytes: int, label: str) -> None:
    with path.open("wb") as handle:
        handle.truncate(size_bytes)
    # 2 sectors per cluster (1 KiB) keeps a 128 MiB volume comfortably above the
    # FAT32 minimum cluster count of 65525.
    run([find_mkfs_fat(), "-F", "32", "-s", "2", "-n", label, "-i", "48534254", str(path)])


def fat_geometry(image: bytes) -> dict[str, int]:
    if image[510:512] != b"\x55\xaa":
        die("FAT boot sector is missing the 0x55aa signature")
    bytes_per_sector = struct.unpack_from("<H", image, 11)[0]
    sectors_per_cluster = image[13]
    reserved = struct.unpack_from("<H", image, 14)[0]
    num_fats = image[16]
    total_sectors = struct.unpack_from("<I", image, 32)[0]
    if total_sectors == 0:
        total_sectors = struct.unpack_from("<I", image, 19)[0]
    fat_size = struct.unpack_from("<I", image, 36)[0]
    root_cluster = struct.unpack_from("<I", image, 44)[0]
    fsinfo_sector = struct.unpack_from("<H", image, 48)[0]
    if bytes_per_sector != SECTOR:
        die("unexpected FAT sector size %d" % bytes_per_sector)
    data_sector = reserved + num_fats * fat_size
    clusters = (total_sectors - data_sector) // sectors_per_cluster
    return {
        "bytes_per_sector": bytes_per_sector,
        "spc": sectors_per_cluster,
        "reserved": reserved,
        "num_fats": num_fats,
        "total_sectors": total_sectors,
        "fat_size": fat_size,
        "root_cluster": root_cluster,
        "fsinfo_sector": fsinfo_sector,
        "data_sector": data_sector,
        "clusters": clusters,
    }


def entry_offset(geom: dict[str, int], cluster: int) -> int:
    return (geom["data_sector"] + (cluster - 2) * geom["spc"]) * SECTOR


def inject_file(fat_path: Path, payload: bytes, name83: bytes) -> None:
    image = bytearray(fat_path.read_bytes())
    geom = fat_geometry(bytes(image))
    if geom["clusters"] < 65525:
        die("FAT32 volume only has %d clusters" % geom["clusters"])

    cluster_bytes = geom["spc"] * SECTOR
    needed = (len(payload) + cluster_bytes - 1) // cluster_bytes
    first_free = 3
    last_free = geom["clusters"] + 1
    if first_free + needed - 1 > last_free:
        die("FAT volume is too small for %d bytes" % len(payload))

    # Directory entry in the root directory cluster.
    root_off = entry_offset(geom, geom["root_cluster"])
    entry = bytearray(32)
    entry[0:8] = name83[0:8].ljust(8, b" ")
    entry[8:11] = name83[8:11].ljust(3, b" ")
    entry[11] = ATTR_ARCHIVE
    struct.pack_into("<H", entry, 26, first_free & 0xFFFF)  # start cluster low
    struct.pack_into("<H", entry, 20, first_free >> 16)  # start cluster high
    struct.pack_into("<I", entry, 28, len(payload))
    image[root_off : root_off + 32] = entry

    # Data clusters.
    for index in range(needed):
        cluster = first_free + index
        start = index * cluster_bytes
        chunk = payload[start : start + cluster_bytes]
        off = entry_offset(geom, cluster)
        image[off : off + len(chunk)] = chunk

    # FAT chains in every FAT copy.
    for fat_index in range(geom["num_fats"]):
        base = (geom["reserved"] + fat_index * geom["fat_size"]) * SECTOR
        for index in range(needed):
            cluster = first_free + index
            value = EOC if index == needed - 1 else cluster + 1
            struct.pack_into("<I", image, base + cluster * 4, value)
        # Root directory cluster must stay terminated.
        if struct.unpack_from("<I", image, base + geom["root_cluster"] * 4)[0] == 0:
            struct.pack_into("<I", image, base + geom["root_cluster"] * 4, EOC)

    # FSInfo free-cluster accounting (best effort: U-Boot ignores it, Linux fsck
    # would only warn).
    if geom["fsinfo_sector"]:
        fsinfo = geom["fsinfo_sector"] * SECTOR
        if image[fsinfo : fsinfo + 4] == b"RRaA":
            free = struct.unpack_from("<I", image, fsinfo + 488)[0]
            if free not in (0xFFFFFFFF, 0):
                struct.pack_into("<I", image, fsinfo + 488, max(0, free - needed))
            struct.pack_into("<I", image, fsinfo + 492, first_free + needed)

    fat_path.write_bytes(image)

    # Self-check: read the file back through the FAT structures.
    check = bytes(fat_path.read_bytes())
    root = check[entry_offset(geom, geom["root_cluster"]) : entry_offset(geom, geom["root_cluster"]) + 32]
    if root[0:11] != name83[0:8].ljust(8, b" ") + name83[8:11].ljust(3, b" "):
        die("directory entry self-check failed")
    start_cluster = struct.unpack_from("<H", root, 26)[0] | (struct.unpack_from("<H", root, 20)[0] << 16)
    size = struct.unpack_from("<I", root, 28)[0]
    if start_cluster != first_free or size != len(payload):
        die("directory entry metadata self-check failed")
    rebuilt = bytearray()
    cluster = start_cluster
    fat_base = geom["reserved"] * SECTOR
    while True:
        off = entry_offset(geom, cluster)
        rebuilt += check[off : off + cluster_bytes]
        nxt = struct.unpack_from("<I", check, fat_base + cluster * 4)[0] & 0x0FFFFFFF
        if nxt >= EOC - 1:
            break
        cluster = nxt
    if bytes(rebuilt[: len(payload)]) != payload:
        die("FAT payload round-trip mismatch")
    print("fat_inject=PASS clusters=%d" % needed)


def build_mbr(p1_start: int, p1_sectors: int, p2_start: int, p2_sectors: int) -> bytes:
    mbr = bytearray(SECTOR)
    struct.pack_into("<I", mbr, 440, 0x48534254)  # harmless disk signature "HSBT"
    entries = [
        (0x0C, p1_start, p1_sectors),  # FAT32 LBA
        (0x83, p2_start, p2_sectors),  # Linux
    ]
    for index, (ptype, start, count) in enumerate(entries):
        off = 446 + index * 16
        mbr[off] = 0x00
        mbr[off + 1 : off + 4] = b"\xfe\xff\xff"  # CHS start (unused)
        mbr[off + 4] = ptype
        mbr[off + 5 : off + 8] = b"\xfe\xff\xff"  # CHS end (unused)
        struct.pack_into("<I", mbr, off + 8, start)
        struct.pack_into("<I", mbr, off + 12, count)
    mbr[510:512] = b"\x55\xaa"
    return bytes(mbr)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--kernel", required=True, type=Path)
    parser.add_argument("--rootfs", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--fat-mib", type=int, default=128)
    parser.add_argument("--label", default="HISTBBOOT")
    args = parser.parse_args()

    kernel = args.kernel.read_bytes()
    if not kernel:
        die("kernel image is empty")

    p1_start = PART1_START
    p1_sectors = args.fat_mib * 1024 * 1024 // SECTOR
    p2_start = p1_start + p1_sectors
    rootfs_size = args.rootfs.stat().st_size
    p2_sectors = (rootfs_size + SECTOR - 1) // SECTOR
    if p2_sectors >= 0xFFFFFFFF:
        die("rootfs is too large for MBR")

    out = args.out
    if out.exists():
        die("refusing to overwrite %s" % out)
    temporary = out.with_name(out.name + ".new")
    fat_path = out.with_name(out.name + ".p1.fat")
    for stale in (temporary, fat_path):
        if stale.exists():
            stale.unlink()

    try:
        format_fat(fat_path, p1_sectors * SECTOR, args.label)
        inject_file(fat_path, kernel, FAT_NAME)

        total_bytes = (p2_start + p2_sectors) * SECTOR
        with temporary.open("wb") as handle:
            handle.truncate(total_bytes)
            handle.seek(0)
            handle.write(build_mbr(p1_start, p1_sectors, p2_start, p2_sectors))
            handle.seek(p1_start * SECTOR)
            with fat_path.open("rb") as source:
                shutil.copyfileobj(source, handle, 8 * 1024 * 1024)
            handle.seek(p2_start * SECTOR)
            with args.rootfs.open("rb") as source:
                shutil.copyfileobj(source, handle, 16 * 1024 * 1024)
            handle.flush()
            os.fsync(handle.fileno())
        temporary.replace(out)
    finally:
        for stale in (temporary, fat_path):
            if stale.exists():
                stale.unlink()

    print("result=PASS")
    print("image=%s" % out)
    print("image_bytes=%d" % out.stat().st_size)
    print("p1_start_sector=%d p1_sectors=%d (FAT32, %d MiB)" % (p1_start, p1_sectors, args.fat_mib))
    print("p2_start_sector=%d p2_sectors=%d (ext4 rootfs, %d bytes)" % (p2_start, p2_sectors, rootfs_size))
    print("kernel_bytes=%d fat_name=HIKERNEL.BIN" % len(kernel))
    return 0


if __name__ == "__main__":
    sys.exit(main())
