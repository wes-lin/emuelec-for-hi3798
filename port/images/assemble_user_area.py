#!/usr/bin/env python3
"""Assemble an offline target user-area image (MV100 nine-partition or MV200
eight-partition layout).

Inputs must already be raw, expanded partition images with the exact audited
logical sizes. This tool never opens a block device and never flashes hardware.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path


MIB = 1024 * 1024
CHUNK_BYTES = 8 * MIB

# Each profile mirrors the verified partition table of its own target.  The
# MV100 recipe keeps the historical EC6108V9C nine-partition layout; the MV200
# recipe follows HiSTBLinuxV100R005C00SPC060-4.4
# (configs/hi3798mv200/prebuilts/emmc_partitions.xml), whose trailing
# "-(others)" area is not a partition image and is therefore not an input.
#
# A partition entry may carry a metadata mapping as its fourth element.
# "source_bytes" accepts a source image smaller than the partition (the p7
# deviceinfo image is 512 KiB inside a 4 MiB partition), and "fill" pads the
# remaining partition bytes with that byte value (512 KiB deviceinfo records
# use 0xFF).
LAYOUTS = {
    "mv100": {
        "description": "EC6108V9C/Hi3798MV100 audited p1-p9 user area",
        "partitions": (
            ("p1", 0, 1),
            ("p2", 1, 1),
            ("p3", 2, 4),
            ("p4", 6, 4),
            ("p5", 10, 4),
            ("p6", 14, 20),
            ("p7", 34, 64),
            ("p8", 98, 512),
            ("p9", 610, 6846),
        ),
        "total_mib": 7456,
    },
    "mv200": {
        "description": "Hi3798MV200/Hi3798MV2DMO audited p1-p8 user area",
        "partitions": (
            ("p1", 0, 1),
            ("p2", 1, 1),
            ("p3", 2, 4),
            ("p4", 6, 4),
            ("p5", 10, 4),
            ("p6", 14, 32),
            ("p7", 46, 4, {"source_bytes": 512 * 1024, "fill": 0xFF}),
            ("p8", 50, 512),
        ),
        "total_mib": 562,
    },
}


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(CHUNK_BYTES), b""):
            digest.update(chunk)
    return digest.hexdigest()


def partition_spec(entry):
    name, offset_mib, size_mib = entry[0], entry[1], entry[2]
    meta = entry[3] if len(entry) > 3 else {}
    return name, offset_mib, size_mib, meta


def copy_exact(source: Path, destination, expected_bytes: int) -> str:
    digest = hashlib.sha256()
    copied = 0
    with source.open("rb") as stream:
        while copied < expected_bytes:
            chunk = stream.read(min(CHUNK_BYTES, expected_bytes - copied))
            if not chunk:
                raise RuntimeError(f"short input: {source}")
            destination.write(chunk)
            digest.update(chunk)
            copied += len(chunk)
        if stream.read(1):
            raise RuntimeError(f"oversized input: {source}")
    return digest.hexdigest()


def pad_fill(destination, total_bytes: int, fill: int) -> None:
    remaining = total_bytes
    block = bytes([fill]) * min(CHUNK_BYTES, total_bytes)
    while remaining > 0:
        chunk = block[: min(len(block), remaining)]
        destination.write(chunk)
        remaining -= len(chunk)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="assemble a raw target user-area file; no device writes"
    )
    parser.add_argument(
        "--target",
        choices=sorted(LAYOUTS),
        default="mv100",
        help="partition layout to assemble (default: mv100)",
    )
    for name in sorted(
        {entry[0] for layout in LAYOUTS.values() for entry in layout["partitions"]}
    ):
        parser.add_argument(f"--{name}", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument(
        "--manifest",
        type=Path,
        help="JSON result path (default: OUTPUT.manifest.json)",
    )
    parser.add_argument(
        "--total-mib",
        type=int,
        help="output size in MiB (default: end of the selected target layout)",
    )
    args = parser.parse_args()

    layout = LAYOUTS[args.target]
    missing = [
        entry[0] for entry in layout["partitions"] if getattr(args, entry[0]) is None
    ]
    if missing:
        parser.error(
            f"--target {args.target} requires: "
            + " ".join(f"--{name}" for name in missing)
        )
    layout_end = max(entry[1] + entry[2] for entry in layout["partitions"])
    total_mib = layout["total_mib"] if args.total_mib is None else args.total_mib
    if total_mib < layout_end:
        parser.error(
            f"--total-mib {total_mib} is smaller than the {args.target} "
            f"layout end ({layout_end} MiB)"
        )
    args.layout = layout
    args.total_mib = total_mib
    return args


def main() -> int:
    args = parse_args()
    output = args.output.resolve()
    manifest = (args.manifest or Path(f"{output}.manifest.json")).resolve()
    if output.exists() or manifest.exists():
        raise RuntimeError("refusing to overwrite output or manifest")

    inputs = {}
    partitions = args.layout["partitions"]
    total_bytes = args.total_mib * MIB
    for entry in partitions:
        name, offset_mib, size_mib, meta = partition_spec(entry)
        path = getattr(args, name).resolve()
        expected = size_mib * MIB
        source_bytes = meta.get("source_bytes", expected)
        if source_bytes > expected:
            raise RuntimeError(
                f"{name} source_bytes {source_bytes} exceeds partition size {expected}"
            )
        actual = path.stat().st_size
        if actual != source_bytes:
            raise RuntimeError(
                f"{name} size mismatch: expected {source_bytes}, got {actual}: {path}"
            )
        inputs[name] = (path, offset_mib * MIB, expected, source_bytes)

    output.parent.mkdir(parents=True, exist_ok=True)
    records = []
    try:
        with output.open("xb") as destination:
            destination.truncate(total_bytes)
            for entry in partitions:
                name, _, _, meta = partition_spec(entry)
                path, offset, expected, source_bytes = inputs[name]
                destination.seek(offset)
                digest = copy_exact(path, destination, source_bytes)
                record = {
                    "partition": name,
                    "offset": offset,
                    "size": expected,
                    "source": str(path),
                    "source_sha256": digest,
                }
                if source_bytes != expected:
                    fill = meta.get("fill", 0xFF)
                    pad_fill(destination, expected - source_bytes, fill)
                    record["source_bytes"] = source_bytes
                    record["fill"] = fill
                records.append(record)
            destination.flush()
            os.fsync(destination.fileno())

        result = {
            "schema_version": 2,
            "target": args.target,
            "layout": args.layout["description"],
            "output": str(output),
            "output_bytes": output.stat().st_size,
            "output_mib": args.total_mib,
            "output_sha256": sha256_file(output),
            "partition_table_included": False,
            "boot0_boot1_rpmb_included": False,
            "partitions": records,
        }
        manifest.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(result, indent=2))
    except BaseException:
        output.unlink(missing_ok=True)
        manifest.unlink(missing_ok=True)
        raise
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
