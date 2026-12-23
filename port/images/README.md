# Offline image tools

These tools run on the build host and operate on offline images:

| Tool                                 | Purpose                                                    |
| ------------------------------------ | ---------------------------------------------------------- |
| `normalize-rootfs-image.sh`          | Normalize and audit the SDK sparse ext4 image              |
| `rootfs-image-lib.sh`                | Shared host libsparse build helpers; sourced, not executed |
| `sparse2raw.py`                      | Expand Android sparse images into raw files                |
| `split-android-sparse-raw-chunks.py` | Split sparse images into bounded transport chunks          |
| `check_sparse_ext4.py`               | Compatibility checker installed into the vendor SDK        |
| `assemble_user_area.py`              | Assemble the complete user area from raw partition images  |

The resize-inode checker and repair tool is `../checks/check-ext4-resize.py`.

## Complete-image assembly

`assemble_user_area.py` creates a regular file only. It does not contain a
flashing implementation and refuses to overwrite existing output.

Two verified layouts are supported:

| `--target`        | Target                     | Partitions | Output size |
| ----------------- | -------------------------- | ---------- | ----------- |
| `mv100` (default) | EC6108V9C / Hi3798MV100    | p1–p9      | 7456 MiB    |
| `mv200`           | Hi3798MV200 / Hi3798MV2DMO | p1–p8      | 562 MiB     |

The inputs must be raw, expanded images of the exact audited logical sizes:
MV100 1, 1, 4, 4, 4, 20, 64, 512 and 6846 MiB; MV200 1, 1, 4, 4, 4, 32, 4 and
512 MiB. The p7 deviceinfo image is a 512 KiB record; the assembler copies it
to 46 MiB and pads the rest of the 4 MiB partition with `0xFF`. Android sparse
ext4 inputs must first be expanded with a compatible `simg2img`. Supply p1–p8
(MV100) or p1–p6 (MV200) only from the same board layout and a lawful backup;
use the freshly built deviceinfo image for p7 and the freshly built rootfs for
the final partition.

```sh
python3 images/assemble_user_area.py --target mv100 \
  --p1 p1.raw --p2 p2.raw --p3 p3.raw --p4 p4.raw --p5 p5.raw \
  --p6 p6.raw --p7 p7.raw --p8 p8.raw --p9 p9.raw \
  --output EC6108V9C-user-area.raw
```

```sh
python3 images/assemble_user_area.py --target mv200 \
  --p1 p1.raw --p2 p2.raw --p3 p3.raw --p4 p4.raw --p5 p5.raw \
  --p6 p6.raw --p7 deviceinfo.img --p8 rootfs.raw \
  --output Hi3798MV200-user-area.raw
```

The MV200 eight-partition table ends with an unnamed `-(others)` area that is
not a partition image, so it is not an input. Use `--total-mib` only when you
intend to pad the output to a larger disk.

The result is accompanied by a JSON manifest (schema 2) recording the target
profile, per-partition and whole-image SHA-256 values. The partition table,
boot0, boot1, and RPMB are not represented. Review the manifest and use a
separately qualified recovery/write process; this repository does not
authorize a write.
