#!/usr/bin/env python3
"""Exercise the tail-pointer regression with real offline ext4 images."""
import hashlib
import importlib.util
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

SCRIPT = Path(__file__).resolve().parents[1] / "checks/check-ext4-resize.py"
spec = importlib.util.spec_from_file_location("resize_check", SCRIPT)
checker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(checker)


def run(*args, codes=(0,)):
    result = subprocess.run(list(map(str, args)), capture_output=True, text=True)
    assert result.returncode in codes, result.stdout + result.stderr
    return result


with tempfile.TemporaryDirectory(prefix="histb-resize-test-") as directory:
    directory = Path(directory)
    for block_size in (1024, 4096):
        image = directory / f"root-{block_size}.ext4"
        with image.open("wb") as stream:
            stream.truncate(64 << 20)
        run("mke2fs", "-q", "-t", "ext4", "-b", block_size,
            "-O", "^64bit,^metadata_csum", "-E", "resize=134217728", image)
        assert checker.check(image) is None
        payload = directory / "payload"
        payload.write_text("retain user files during resize inode repair\n")
        run("debugfs", "-w", "-R", f"write {payload} /payload", image)
        # Reproduce make_ext4fs's missing final DIND pointer, which is beyond
        # e2fsck 1.46's partial reserved_gdt_blocks/4 validation.
        with image.open("r+b") as stream:
            stream.seek(1024)
            sb = stream.read(1024)
            u32 = lambda off: struct.unpack_from("<I", sb, off)[0]
            reserved = struct.unpack_from("<H", sb, 206)[0]
            groups = (u32(4) - u32(20) + u32(32) - 1) // u32(32)
            gdt = (groups * 32 + block_size - 1) // block_size
            stream.seek((u32(20) + 1) * block_size + 8)
            table = struct.unpack("<I", stream.read(4))[0]
            inode_size = struct.unpack_from("<H", sb, 88)[0]
            stream.seek(table * block_size + 6 * inode_size + 92)
            dind = struct.unpack("<I", stream.read(4))[0]
            slot = (gdt + reserved - 1) % (block_size // 4)
            stream.seek(dind * block_size + slot * 4)
            stream.write(bytes(4))
        assert checker.check(image) is not None
        run(sys.executable, SCRIPT, image, codes=(1,))
        run(sys.executable, SCRIPT, "--repair", image)
        assert checker.check(image) is None
        before = hashlib.sha256(image.read_bytes()).digest()
        run(sys.executable, SCRIPT, "--repair", image)
        assert hashlib.sha256(image.read_bytes()).digest() == before
        assert run("debugfs", "-R", "cat /payload", image).stdout == payload.read_text()
        with image.open("r+b") as stream:
            stream.truncate(2 << 30)
        run("resize2fs", image)
        run("e2fsck", "-fn", image)
        assert checker.check(image) is None
        assert run("debugfs", "-R", "cat /payload", image).stdout == payload.read_text()
    run(sys.executable, SCRIPT, "--repair", "/dev/null", codes=(1,))
print("PASS: 1K/4K tail-pointer detection, repair, retained files, idempotence, 2 GiB growth")
