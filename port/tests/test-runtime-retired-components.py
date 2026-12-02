#!/usr/bin/env python3
"""Exercise the real staging cleanup against isolated fixture directories."""
from pathlib import Path
import os
import subprocess
import tempfile

port = Path(__file__).resolve().parents[1]
stage = (port / "stage-runtime.sh").read_text()
start = stage.index("# Retire optional download helpers")
end = stage.index("EGL_ARTIFACTS=", start)
cleanup = stage[start:end]
with tempfile.TemporaryDirectory() as tmp:
    overlay = Path(tmp) / "artifacts/overlay/opt/emuelec"
    (overlay / "bin").mkdir(parents=True)
    (overlay / "etc").mkdir()
    for name in ("histb-fetch", "histb-openlist", "batocera-store"):
        (overlay / "bin" / name).write_text("stale")
    (overlay / "etc/histb-store.conf").symlink_to("missing")
    sentinel = overlay / "bin/emulationstation"
    sentinel.write_text("shared frontend")
    env = dict(os.environ, HISTB_WORK_ROOT=tmp, OVERLAY=str(overlay))
    subprocess.run(["bash", "-eu", "-c", cleanup], env=env, check=True)
    assert sentinel.read_text() == "shared frontend"
    assert not any((overlay / "bin" / x).exists() for x in
                   ("histb-fetch", "histb-openlist", "batocera-store"))
    assert not (overlay / "etc/histb-store.conf").is_symlink()
    subprocess.run(["bash", "-eu", "-c", cleanup], env=env, check=True)
    (overlay / "bin/histb-fetch").mkdir()
    assert subprocess.run(["bash", "-eu", "-c", cleanup], env=env,
                          capture_output=True).returncode != 0
    env["OVERLAY"] = str(Path(tmp) / "wrong")
    assert subprocess.run(["bash", "-eu", "-c", cleanup], env=env,
                          capture_output=True).returncode != 0
audit = (port / "checks/check-rootfs-image.sh").read_text()
audit_start = audit.index("# Reject retired optional download components")
audit_end = audit.index('"${SCRIPT_DIR}/checks/check-ppsspp.sh"', audit_start)
gate = audit[audit_start:audit_end]
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    (root / "runtime/bin").mkdir(parents=True)
    mock = root / "debugfs"
    mock.write_text('#!/bin/sh\nif [ "${MOCK_BACKEND:-0}" = 1 ]; then echo "Inode: 42"; fi\n')
    mock.chmod(0o755)
    env = dict(os.environ, IMAGE_RUNTIME=str(root / "runtime"),
               RAW_IMAGE=str(root / "fixture.ext4"),
               PATH=str(root) + os.pathsep + os.environ["PATH"])
    subprocess.run(["bash", "-eu", "-c", gate], env=env, check=True)
    link = root / "runtime/bin/batocera-store"
    link.symlink_to("missing")
    assert subprocess.run(["bash", "-eu", "-c", gate], env=env,
                          capture_output=True).returncode != 0
    link.unlink()
    env["MOCK_BACKEND"] = "1"
    assert subprocess.run(["bash", "-eu", "-c", gate], env=env,
                          capture_output=True).returncode != 0
print("Runtime cleanup and image rejection gates: PASS")
