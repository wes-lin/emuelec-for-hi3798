#!/usr/bin/env python3
"""Check full Flycast launches, override reloads, and explicit TF selection."""
from pathlib import Path
import sys
import tempfile

sys.dont_write_bytecode = True
from retroarch_launcher_fixture import Launcher, PORT

launcher = Path(sys.argv[1]) if len(sys.argv) > 1 else PORT / "runtime/bin/run-retroarch.sh"
with tempfile.TemporaryDirectory(prefix="flycast launch ") as temp:
    fixture = Launcher(Path(temp), launcher)
    fixture.frontend.write_text("ee_audio_device=1,0\nglobal.showFPS=1\n")
    card_bios = fixture.tf / "EmuELEC/bios"
    direct = fixture.touch(fixture.tf / "EmuELEC/cores/flycast_naomi_libretro.so")
    cache = fixture.touch(fixture.storage / "ee/core-cache/flycast_naomi_libretro.so")
    builtin = fixture.runtime / "lib/libretro/flycast_naomi_libretro.so"
    profile = fixture.overrides / "Flycast"

    def launch(game, save_subdir="", tf=False, tf_core="", fallback_bios=False):
        roms = fixture.tf / "EmuELEC/roms" if tf else fixture.storage / "roms"
        rom = fixture.touch(roms / game)
        result, session = fixture.launch("flycast_naomi", rom, tf_core=tf_core)
        bios = card_bios if tf and not fallback_bios else fixture.storage / "roms/bios"
        source = {direct: "direct-tf", cache: "tf-cache"}.get(tf_core,
                 "builtin-naomi-audio" if save_subdir == "naomi-audio" else "builtin")
        assert f"core source={source} path={tf_core or builtin}\n" in result.stderr, result.stderr
        assert session["argv"][3:] == [str(tf_core or builtin), str(rom)], session
        for phase in ("initial", "reloaded"):
            cfg = session[phase]
            assert cfg["system_directory"] == str(bios), cfg
            assert cfg["audio_driver"] == "alsathread", cfg
            if phase == "reloaded":
                assert cfg["audio_latency"] == "96" and cfg["audio_volume"] == "-3.0", cfg
                assert cfg["audio_sync"] == "true", cfg
            assert cfg["audio_device"] == "hw:1,0" and cfg["fps_show"] == "true", cfg
            for key, directory in (("savefile_directory", "savefiles"), ("savestate_directory", "savestates")):
                assert cfg[key] == str(fixture.storage / directory / save_subdir), cfg
                assert Path(cfg[key]).is_dir(), cfg
        return session

    session = launch("naomi/example.zip", "naomi-audio")
    assert session["overrides"] == ["Flycast"], session
    session = launch("naomi/nested/game.zip", "naomi-audio")
    assert session["overrides"] == ["Flycast"], session
    launch("atomiswave/kofxi.zip", "naomi-audio", tf=True, fallback_bios=True)
    card_bios.mkdir()
    launch("naomi/another.zip", "naomi-audio", tf=True)
    launch("dreamcast/game.cdi", "dreamcast-flycast")
    launch("dreamcast/game.chd", "dreamcast-flycast", tf=True)
    print("PASS: built-in NAOMI/Atomiswave and Dreamcast keep separate save roots and TF BIOS fallback")

    # Launches using the same content directory must not inherit compatibility
    # paths from earlier built-in launches via a mutated shared override.
    launch("naomi/another.zip", tf=True, tf_core=direct)
    launch("atomiswave/kofxi.zip", tf=True, tf_core=cache)
    packaged = fixture.defaults / "Flycast/Flycast.cfg"
    assert (profile / packaged.name).read_bytes() == packaged.read_bytes()
    for system in ("naomi", "atomiswave", "dreamcast"):
        assert not (profile / f"{system}.cfg").exists()
    assert (profile / "Flycast.opt").is_file()
    print("PASS: direct/cached explicit TF cores retain ordinary arcade save roots after built-in launches")

    fixture.audio.write_text("state: RUNNING\n")
    rom = fixture.storage / "roms/naomi/example.zip"
    _, busy = fixture.launch("flycast_naomi", rom)
    assert all(busy[phase]["audio_driver"] == "null" for phase in ("initial", "reloaded")), busy
    fixture.audio.write_text("closed\n")

    custom_save = fixture.storage / "custom-saves"
    custom_state = fixture.storage / "custom-states"
    custom = (f'audio_latency = "72"\nsavefile_directory = "{custom_save}"\n'
              f'savestate_directory = "{custom_state}"\n')
    custom_save.mkdir()
    custom_state.mkdir()
    (profile / "naomi.cfg").write_text(custom)
    rom = fixture.storage / "roms/naomi/example.zip"
    _, session = fixture.launch("flycast_naomi", rom)
    assert session["reloaded"]["savefile_directory"] == str(custom_save), session
    assert session["reloaded"]["savestate_directory"] == str(custom_state), session
    assert session["reloaded"]["audio_latency"] == "72", session
    assert session["reloaded"]["audio_volume"] == "-3.0", session
    assert (profile / "naomi.cfg").read_text() == custom
    print("PASS: launcher does not overwrite existing user-selected save paths or audio tuning")
