#!/usr/bin/env python3
"""Exercise built-in NAOMI routing and preserve explicit TF core choices."""
import os
from pathlib import Path
import subprocess
import tempfile
import re
import sys

root = Path(__file__).resolve().parents[1]
launcher = (Path(sys.argv[1]) if len(sys.argv) > 1 else root / "runtime/bin/run-retroarch.sh").read_text()
start = launcher.index("# NAOMI audio compatibility selection.")
end = launcher.index("# End NAOMI audio compatibility selection.", start)
block = launcher[start:end]
with tempfile.TemporaryDirectory(prefix="naomi core ") as temp:
    base = Path(temp)
    runtime = base / "runtime with spaces"
    storage = base / "storage"
    tf = base / "tf"
    core = runtime / "lib/libretro/flycast_naomi_libretro.so"
    core.parent.mkdir(parents=True)
    core.touch()
    (runtime / "etc").mkdir()
    cases = [
        (storage / "roms/naomi/example.zip", "builtin", "flycast_naomi", True),
        (storage / "roms/naomi/sub/example.zip", "builtin", "flycast_naomi", True),
        (tf / "EmuELEC/roms/naomi/example.zip", "builtin", "flycast_naomi", True),
        (storage / "roms/naomi/untested.zip", "builtin", "flycast_naomi", True),
        (storage / "roms/atomiswave/example.zip", "builtin", "flycast_naomi", True),
        (tf / "EmuELEC/roms/atomiswave/another.zip", "builtin", "flycast_naomi", True),
        (storage / "roms/dreamcast/example.chd", "builtin", "flycast_naomi", False),
        (storage / "roms/naomi/example.zip", "direct-tf", "flycast_naomi", False),
        (storage / "roms/naomi/example.zip", "tf-cache", "flycast_naomi", False),
        (storage / "roms/naomi/example.zip", "builtin", "fceumm", False),
    ]
    for rom, source, key, selected in cases:
        env = dict(os.environ, CORE=key, CORE_SOURCE=source, ROM=str(rom),
                   CORE_FILE="explicit-parent-core", RUNTIME_ROOT=str(runtime),
                   STORAGE_ROOT=str(storage), TF_MOUNT=str(tf))
        actual = subprocess.check_output(["sh", "-c", block + '\nprintf "%s|%s" "$CORE_FILE" "$CORE_SOURCE"'], env=env, text=True)
        expected = "explicit-parent-core|builtin-naomi-audio" if selected else "explicit-parent-core|" + source
        assert actual == expected, (rom, source, key, actual, expected)
print("NAOMI/Atomiswave selection: 10 cases passed")

body = re.search(r'RUNTIME_CONFIG=\$\{HOME_ROOT\}/retroarch-histb-runtime.cfg\n\{(.*?)\n\} >"\$\{RUNTIME_CONFIG\}\.new"', launcher, re.S)[1]
for source in ["builtin", "builtin-naomi-audio", "direct-tf"]:
    env = dict(os.environ, CORE_SOURCE=source, STORAGE_ROOT="/test/storage",
               RUNTIME_ROOT="/test/runtime", BIOS_ROOT="/test/bios", AUDIO_DRIVER="alsa")
    cfg = subprocess.check_output(["sh", "-c", body], env=env, text=True)
    lines = [line for line in cfg.splitlines() if line.startswith(("savefile_directory =", "savestate_directory ="))]
    assert len(lines) == 2, (source, "duplicate save paths", lines)
    suffix = "/naomi-audio" if source == "builtin-naomi-audio" else ""
    assert lines == ['savefile_directory = "/test/storage/savefiles' + suffix + '"', 'savestate_directory = "/test/storage/savestates' + suffix + '"'], lines
print("NAOMI save isolation: 3 cases passed, no duplicate keys")

start = launcher.index("# Keep compatibility saves isolated after RetroArch reloads core overrides.")
end = launcher.index("# End compatibility override save isolation.", start)
isolation = launcher[start:end]
with tempfile.TemporaryDirectory(prefix="naomi override ") as temp:
    home = Path(temp)
    profile = home / ".config/retroarch/config/Flycast/naomi.cfg"
    profile.parent.mkdir(parents=True)
    profile.write_text('audio_latency = "96"\n')
    env = dict(os.environ, CORE_SOURCE="builtin-naomi-audio", HOME_ROOT=str(home), STORAGE_ROOT="/test/storage")
    for _ in range(2):
        subprocess.check_call(["sh", "-c", isolation], env=env)
    cfg = profile.read_text()
    assert cfg.count('savefile_directory =') == 1 and cfg.count('savestate_directory =') == 1, cfg
    assert '/test/storage/savefiles/naomi-audio' in cfg and 'audio_latency = "96"' in cfg, cfg
    profile.write_text('savefile_directory = "/custom/saves"\nsavestate_directory = "/custom/states"\n')
    subprocess.check_call(["sh", "-c", isolation], env=env)
    assert '/custom/saves' in profile.read_text() and '/test/storage' not in profile.read_text()
    profile.unlink()
    env["CORE_SOURCE"] = "builtin"
    subprocess.check_call(["sh", "-c", isolation], env=env)
    assert not profile.exists()
print("NAOMI override isolation: 3 cases passed; user paths preserved")

with tempfile.TemporaryDirectory(prefix="aw override ") as temp:
    env = dict(os.environ, CORE_SOURCE="builtin-naomi-audio", HOME_ROOT=temp, STORAGE_ROOT="/test/storage", ROM="/test/storage/roms/atomiswave/kofxi.zip", TF_MOUNT="/media/emuelec-tf")
    subprocess.check_call(["sh", "-c", isolation], env=env)
    profile=Path(temp)/".config/retroarch/config/Flycast/atomiswave.cfg"
    assert profile.exists() and '/savefiles/naomi-audio' in profile.read_text()
    assert not profile.with_name('naomi.cfg').exists()
print("Atomiswave override: correct directory profile and isolated saves")

with tempfile.TemporaryDirectory(prefix="dc override ") as temp:
    env = dict(os.environ, CORE_SOURCE="builtin", FLYCAST_DC="true", HOME_ROOT=temp,
               STORAGE_ROOT="/test/storage", ROM="/test/storage/roms/dreamcast/game.cdi", TF_MOUNT="/media/emuelec-tf")
    for _ in range(2):
        subprocess.check_call(["sh", "-c", isolation], env=env)
    profile = Path(temp)/".config/retroarch/config/Flycast/dreamcast.cfg"
    cfg = profile.read_text()
    assert cfg.count('savefile_directory =') == 1 and cfg.count('savestate_directory =') == 1
    assert '/savefiles/dreamcast-flycast' in cfg and '/savestates/dreamcast-flycast' in cfg
    profile.write_text('savefile_directory = "/custom/dc"\nsavestate_directory = "/custom/states"\n')
    subprocess.check_call(["sh", "-c", isolation], env=env)
    assert '/test/storage' not in profile.read_text()
print("Dreamcast override: independent Flycast save paths, idempotent, custom paths preserved")
