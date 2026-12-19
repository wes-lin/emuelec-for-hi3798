#!/usr/bin/env bash
# Off-device launcher contract: frontend settings survive RetroArch's reload.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PYTHONPATH="${SCRIPT_DIR}${PYTHONPATH:+:${PYTHONPATH}}" python3 -B - <<'PY'
from pathlib import Path
import tempfile

from retroarch_launcher_fixture import Launcher, config

with tempfile.TemporaryDirectory(prefix="retroarch settings ") as temp:
    fixture = Launcher(Path(temp))
    tf_bios = fixture.tf / "EmuELEC/bios"
    tf_bios.mkdir(parents=True)
    rom = fixture.touch(fixture.tf / "EmuELEC/roms/nds/Game 'with spaces'.nds")
    core = fixture.overrides / "melonDS"
    (fixture.base_config.parent / "extra.cfg").write_text('pause_nonactive = "false"\n')
    with fixture.base_config.open("a") as base:
        base.write('#include "extra.cfg"\n')
    original_base = fixture.base_config.read_bytes()

    def launch(text, driver="alsa", device=None, fps="false"):
        fixture.frontend.write_text(text)
        fixture.audio.write_text("closed\n" if driver == "alsa" else "state: RUNNING\n")
        _, launch = fixture.launch("melonds", rom, "--verbose")
        assert launch["argv"] == ["--config", str(fixture.primary), "-L",
                                  str(fixture.runtime / "lib/libretro/melonds_libretro.so"),
                                  str(rom), "--verbose"], launch
        assert launch["home"] == str(fixture.home), launch
        assert launch["xdg"] == str(fixture.home / ".config"), launch
        expected = {
            "system_directory": str(tf_bios), "audio_driver": driver, "fps_show": fps,
            "config_save_on_exit": "false", "pause_nonactive": "false", "video_driver": "gl",
            "core_options_path": str(fixture.runtime / "etc/retroarch-core-options.cfg"),
            "rgui_config_directory": str(fixture.overrides),
            "content_history_path": str(fixture.storage / "playlists/content_history.lpl"),
        }
        for stage in ("initial", "reloaded"):
            assert launch[stage].get("audio_device") == device, launch
            assert all(launch[stage].get(k) == v for k, v in expected.items()), (stage, expected, launch)
        assert fixture.base_config.read_bytes() == original_base
        assert not list(fixture.home.glob(f"{fixture.primary.name}.*"))
        return launch

    first = launch("")
    assert first["overrides"] == ["melonDS"], first
    assert first["initial"]["video_threaded"] == "false", first
    assert first["reloaded"]["video_threaded"] == "true", first
    assert (core / "melonDS.opt").is_file()
    launch("ee_audio_device=0,0\nglobal.showFPS=1\n", device="hw:0,0", fps="true")
    launch("ee_audio_device=1,0\nglobal.showFPS=0\n", device="hw:1,0")
    launch("ee_audio_device=auto\n")
    launch("ee_audio_device=0,0\nglobal.showFPS=1\n", driver="null", fps="true")
    for bad in ("nonsense", "a,b", '0,0" ', r"0,0\nfoo", "..", ",", ",0", "0,", "0,1,2"):
        launch(f"ee_audio_device={bad}\n")
    for bad in ("yes", "true", "2", "1 ", "on"):
        launch(f"global.showFPS={bad}\n")
    print("PASS: melonDS override reload retains TF BIOS, validated audio/FPS, base settings and no save-on-exit")

    (core / "nds.cfg").write_text('video_threaded = "false"\naudio_latency = "72"\n')
    (core / f"{rom.stem}.cfg").write_text('video_threaded = "true"\naudio_latency = "96"\n')
    stacked = launch("global.showFPS=1\n", fps="true")
    assert stacked["overrides"] == ["melonDS", "nds", rom.stem], stacked
    assert stacked["reloaded"]["video_threaded"] == "true", stacked
    assert stacked["reloaded"]["audio_latency"] == "96", stacked
    assert config(fixture.primary)["fps_show"] == "true"
    print("PASS: core, content-directory and game precedence stays intact")

    old_primary = fixture.primary.read_bytes()
    fixture.base_config.unlink()
    failed, invocation = fixture.launch("melonds", rom, expected=1)
    assert "base config is not readable" in failed.stderr and invocation is None, failed
    assert fixture.primary.read_bytes() == old_primary
    print("PASS: missing base fails before publishing or starting RetroArch")
PY
