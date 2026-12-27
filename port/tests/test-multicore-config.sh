#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HISTB_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
# shellcheck source=../env.sh
source "${HISTB_DIR}/env.sh" >/dev/null
CORE_NAMES=(
  fceumm gambatte gpsp mgba melonds picodrive snes9x2010
  mednafen_pce_fast pcsx_rearmed fbneo mame2003_plus
)
if [[ "${HISTB_TARGET}" == mv200 ]]; then CORE_NAMES+=(flycast_naomi parallel_n64); fi

bash -n "${HISTB_DIR}/components/build-libretro-cores.sh" \
  "${HISTB_DIR}/components/build-retroarch.sh" \
  "${HISTB_DIR}/stage-runtime.sh" \
  "${HISTB_DIR}/packaging/package-tf-card.sh" \
  "${HISTB_DIR}/packaging/package-flash-image.sh" \
  "${HISTB_DIR}/packaging/package-release.sh" \
  "${HISTB_DIR}/checks/check-rootfs-image.sh"
sh -n "${HISTB_DIR}/runtime/bin/run-retroarch.sh" \
  "${HISTB_DIR}/runtime/bin/run-emulationstation.sh" \
  "${HISTB_DIR}/runtime/bin/run-ppsspp.sh" \
  "${HISTB_DIR}/runtime/bin/ports-launch.sh" \
  "${HISTB_DIR}/runtime/bin/histb-sync-es-systems" \
  "${HISTB_DIR}/runtime/bin/histb-controller-db-select" \
  "${HISTB_DIR}/runtime/bin/emuelec-utils"
sh -n "${HISTB_DIR}/rootfs-overlay/emuelec/scripts/emuelec-utils"
python3 - "${HISTB_DIR}/images/split-android-sparse-raw-chunks.py" <<'PY'
import pathlib
import sys
compile(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"), sys.argv[1], "exec")
PY

for core in "${CORE_NAMES[@]}"; do
  grep -Fq "${core}" "${HISTB_DIR}/stage-runtime.sh"
  grep -Fq "${core}" "${HISTB_DIR}/packaging/package-release.sh"
  grep -Fq "${core}" "${HISTB_DIR}/packaging/package-tf-card.sh"
  grep -Fq "${core}" "${HISTB_DIR}/checks/check-rootfs-image.sh"
  grep -Fq "${core}" "${HISTB_DIR}/runtime/bin/run-retroarch.sh"
done

RETROARCH_BINARY="${HISTB_WORK_ROOT}/artifacts/overlay/opt/emuelec/bin/retroarch"
ES_BINARY="${HISTB_WORK_ROOT}/artifacts/overlay/opt/emuelec/bin/emulationstation"
PCSX_BINARY="${HISTB_WORK_ROOT}/artifacts/overlay/opt/emuelec/lib/libretro/pcsx_rearmed_libretro.so"
for binary in "${RETROARCH_BINARY}" "${ES_BINARY}" "${PCSX_BINARY}"; do
  [[ -f "${binary}" ]]
done
grep -aFq 'HISTB_GAMECONTROLLERDB' "${ES_BINARY}"
grep -aFq 'SDL controller mappings from' "${ES_BINARY}"
grep -aFq 'Built: Oct 20 2021' "${RETROARCH_BINARY}"
grep -aFq 'Oct 20 2021' "${PCSX_BINARY}"
# PCSX advertises chd even without libchdr; check the decoder, not the extension string.
grep -aFq 'MComprHD' "${PCSX_BINARY}" || {
  echo 'PCSX-ReARMed lacks CHD support; rebuild the core without reusing the old binary' >&2
  exit 1
}
for binary in "${RETROARCH_BINARY}" "${PCSX_BINARY}"; do
  unexpected_dates="$(
    grep -aoE '(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) [ 0-9][0-9] [0-9]{4}' \
      "${binary}" | grep -Fv 'Oct 20 2021' || true
  )"
  if [[ -n "${unexpected_dates}" ]]; then
    printf '%s\n' "${unexpected_dates}" >&2
    echo "non-deterministic build date remains in ${binary}" >&2
    exit 1
  fi
done
for core in "${CORE_NAMES[@]}"; do
  grep -Fq "${core}_libretro.so" "${HISTB_DIR}/components/build-libretro-cores.sh"
done

grep -Fxq 'input_driver = "sdl2"' "${HISTB_DIR}/retroarch-histb.cfg"
grep -Fxq 'input_joypad_driver = "sdl2"' "${HISTB_DIR}/retroarch-histb.cfg"
grep -Fxq 'midi_driver = "null"' "${HISTB_DIR}/retroarch-histb.cfg"
grep -Fq 'content_history_path' \
  "${HISTB_DIR}/runtime/bin/run-retroarch.sh"
grep -Fq 'content_favorites_path' \
  "${HISTB_DIR}/runtime/bin/run-retroarch.sh"
# The MV200 AIAO PCM has a single playback substream: the launcher must wait
# for a clean handover and fall back to a silent driver instead of hanging in
# snd_pcm_open().  Keep the guard and the explicit audio driver wired in.
grep -Fq 'audio_owned_elsewhere' \
  "${HISTB_DIR}/runtime/bin/run-retroarch.sh"
grep -Fq 'AUDIO_DRIVER=null' \
  "${HISTB_DIR}/runtime/bin/run-retroarch.sh"
grep -Fq "audio_driver = \"%s\"" \
  "${HISTB_DIR}/runtime/bin/run-retroarch.sh"
for rom_dir in nes snes gb gba megadrive pce psx arcade fbneo mame pgm pgm2; do
  grep -Fq "roms/${rom_dir}" \
    "${HISTB_DIR}/runtime/bin/run-emulationstation.sh"
  grep -Fq "roms/${rom_dir}" \
    "${HISTB_DIR}/rootfs-overlay/usr/bin/histb-storage-init"
done
grep -Fq '${RUNTIME_SOURCE}/bin/emuelec-utils' "${HISTB_DIR}/stage-runtime.sh"
grep -Fq 'emuelec.conf' "${HISTB_DIR}/runtime/bin/run-emulationstation.sh"
grep -Fq 'histb-sync-es-systems' "${HISTB_DIR}/runtime/bin/run-emulationstation.sh"
grep -Fq '/usr/bin/histb-storage-guard --require-marker' \
  "${HISTB_DIR}/runtime/bin/emuelec-utils"
grep -Fq '/bin/emuelec-utils' "${HISTB_DIR}/rootfs-overlay/emuelec/scripts/emuelec-utils"
[[ "$(grep -Fc '${OVERLAY}/bin/emuelec-utils' "${HISTB_DIR}/packaging/package-release.sh")" = 2 ]]
grep -Fq 'libretro-core-info-' "${HISTB_DIR}/stage-runtime.sh"
grep -Fq 'SDL_GameControllerDB-' "${HISTB_DIR}/stage-runtime.sh"
grep -Fq 'contains_bios=0' "${HISTB_DIR}/packaging/package-tf-card.sh"
grep -Fq 'contains_roms=0' "${HISTB_DIR}/packaging/package-tf-card.sh"
grep -Fq 'partition=${HISTB_ROOTFS_PART}/rootfs only' "${HISTB_DIR}/packaging/package-flash-image.sh"
grep -Fq 'not_a_complete_disk_image=1' "${HISTB_DIR}/packaging/package-flash-image.sh"
grep -Fq 'transport_raw_chunk_max_bytes=' "${HISTB_DIR}/packaging/package-flash-image.sh"
grep -Fq 'EmulationStation-ControllerDB-HiSTB.patch' "${HISTB_DIR}/components/build-emulationstation.sh"
grep -Fq 'HISTB_GAMECONTROLLERDB' "${HISTB_DIR}/runtime/bin/run-emulationstation.sh"
# EmulationStation idles into a five-minute screensaver by default, which on a
# TV looks like a dead console.  The launcher seeds a 30 minute value and must
# keep an existing user choice untouched.
grep -Fq 'es_settings.cfg' "${HISTB_DIR}/runtime/bin/run-emulationstation.sh"
grep -Fq 'HISTB_SCREENSAVER_MS:-1800000' \
  "${HISTB_DIR}/runtime/bin/run-emulationstation.sh"
grep -Fq "name=\"ScreenSaverTime\"" \
  "${HISTB_DIR}/runtime/bin/run-emulationstation.sh"
# The board's AIAO mixer is "Master"; the launcher migrates the stale PCM default.
grep -Fq "AudioDevice\" value=\"PCM\"" \
  "${HISTB_DIR}/runtime/bin/run-emulationstation.sh"
# The AIAO driver resets its gain on module load and ignores writes until the
# frontend opens the PCM, so ES restores audio.volume in AudioManager::init().
grep -Fq 'HISTB_VOLUME_RESTORE' \
  "${HISTB_DIR}/components/patch-es-volume.py"
grep -Fq 'AudioManager.cpp' \
  "${HISTB_DIR}/components/patch-es-volume.py"
grep -Fq 'audio.volume' \
  "${HISTB_DIR}/components/patch-es-volume.py"
grep -Fq 'VolumeControl::getInstance()->setVolume' \
  "${HISTB_DIR}/components/patch-es-volume.py"
grep -Fq 'patch-es-volume.py' \
  "${HISTB_DIR}/components/build-emulationstation.sh"
grep -Fq 'share/libretro' "${HISTB_DIR}/packaging/package-release.sh"
grep -Fq 'rootfs_minimum_free_bytes' "${HISTB_DIR}/checks/check-rootfs-image.sh"

DS4_GUID=030000004c050000cc09000011010000
DS4_NAME='Sony Computer Entertainment Wireless Controller'
DS4_AUTOCONFIG="${HISTB_DIR}/runtime/share/retroarch/autoconfig/sdl2/${DS4_NAME}.cfg"
grep -Fxq 'input_driver = "sdl2"' "${DS4_AUTOCONFIG}"
grep -Fxq "input_device = \"${DS4_NAME}\"" "${DS4_AUTOCONFIG}"
grep -Fxq 'input_vendor_id = "1356"' "${DS4_AUTOCONFIG}"
grep -Fxq 'input_product_id = "2508"' "${DS4_AUTOCONFIG}"
grep -Fxq 'input_b_btn = "1"' "${DS4_AUTOCONFIG}"
grep -Fxq 'input_a_btn = "2"' "${DS4_AUTOCONFIG}"
grep -Fxq 'input_r_x_plus_axis = "+2"' "${DS4_AUTOCONFIG}"
grep -Fxq 'input_r_y_plus_axis = "+5"' "${DS4_AUTOCONFIG}"
grep -Fq '${RUNTIME_SOURCE}/share/retroarch/autoconfig/sdl2/' \
  "${HISTB_DIR}/stage-runtime.sh"

XBOX_GUID=03000000373500000f10000000010000
XBOX_NAME='Generic X-Box pad'
XBOX_AUTOCONFIG="${HISTB_DIR}/runtime/share/retroarch/autoconfig/sdl2/${XBOX_NAME}.cfg"
grep -Fxq 'input_driver = "sdl2"' "${XBOX_AUTOCONFIG}"
grep -Fxq "input_device = \"${XBOX_NAME}\"" "${XBOX_AUTOCONFIG}"
grep -Fxq 'input_vendor_id = "13623"' "${XBOX_AUTOCONFIG}"
grep -Fxq 'input_product_id = "4111"' "${XBOX_AUTOCONFIG}"
grep -Fxq 'input_b_btn = "0"' "${XBOX_AUTOCONFIG}"
grep -Fxq 'input_a_btn = "1"' "${XBOX_AUTOCONFIG}"
grep -Fxq 'input_r_x_plus_axis = "+3"' "${XBOX_AUTOCONFIG}"
grep -Fxq 'input_r_y_plus_axis = "+4"' "${XBOX_AUTOCONFIG}"

GASIA_AUTOCONFIG="${HISTB_DIR}/runtime/share/retroarch/autoconfig/sdl2/Gasia Android Game Controller.cfg"
grep -Fxq 'input_driver = "sdl2"' "${GASIA_AUTOCONFIG}"
grep -Fxq 'input_device = "Gasia Co.,Ltd Game Controller for Android "' "${GASIA_AUTOCONFIG}"
grep -Fxq 'input_vendor_id = "121"' "${GASIA_AUTOCONFIG}"
grep -Fxq 'input_product_id = "6172"' "${GASIA_AUTOCONFIG}"
grep -Fxq 'input_b_btn = "0"' "${GASIA_AUTOCONFIG}"
grep -Fxq 'input_a_btn = "1"' "${GASIA_AUTOCONFIG}"
grep -Fxq 'input_y_btn = "3"' "${GASIA_AUTOCONFIG}"
grep -Fxq 'input_x_btn = "4"' "${GASIA_AUTOCONFIG}"
grep -Fxq 'input_l2_btn = "8"' "${GASIA_AUTOCONFIG}"
grep -Fxq 'input_r2_btn = "9"' "${GASIA_AUTOCONFIG}"
grep -Fxq 'input_r_x_plus_axis = "+2"' "${GASIA_AUTOCONFIG}"
grep -Fxq 'input_r_y_plus_axis = "+3"' "${GASIA_AUTOCONFIG}"
# Select+Start must quit the running game, and Select must gate the hotkeys
# (Home alone no longer opens the menu; it becomes Select+Home).
grep -Fxq 'input_enable_hotkey_btn = "10"' "${GASIA_AUTOCONFIG}"
grep -Fxq 'input_exit_emulator_btn = "11"' "${GASIA_AUTOCONFIG}"

python3 - "${HISTB_DIR}/runtime/etc/emulationstation/es_input.cfg" \
  "${DS4_GUID}" "${DS4_NAME}" "${XBOX_GUID}" "${XBOX_NAME}" <<'PY'
import sys
import xml.etree.ElementTree as ET

path, ds4_guid, ds4_name, xbox_guid, xbox_name = sys.argv[1:]
root = ET.parse(path).getroot()
configs = root.findall("inputConfig")
by_guid = {config.attrib.get("deviceGUID"): config for config in configs}
# Pre-seeded profiles (for example an extra gamepad or keyboard) are allowed as
# long as the two pinned controllers below keep their exact identities.
for guid in (ds4_guid, xbox_guid):
    if guid not in by_guid:
        raise SystemExit(f"missing pinned input config: {guid}")
config = by_guid.get(ds4_guid)
if config is None or config.attrib != {"type": "joystick", "deviceName": ds4_name, "deviceGUID": ds4_guid}:
    raise SystemExit(f"unexpected DS4 identity: {None if config is None else config.attrib}")
mapping = {node.attrib["name"]: node.attrib for node in config.findall("input")}
expected = {
    "up": ("hat", "0", "1"),
    "down": ("hat", "0", "4"),
    "left": ("hat", "0", "8"),
    "right": ("hat", "0", "2"),
    "a": ("button", "1", "1"),
    "b": ("button", "2", "1"),
    "x": ("button", "0", "1"),
    "y": ("button", "3", "1"),
    "select": ("button", "8", "1"),
    "start": ("button", "9", "1"),
}
for key, (kind, ident, value) in expected.items():
    item = mapping.get(key)
    if not item or (item.get("type"), item.get("id"), item.get("value")) != (kind, ident, value):
        raise SystemExit(f"{key}: unexpected mapping {item}")

config = by_guid.get(xbox_guid)
if config is None or config.attrib != {"type": "joystick", "deviceName": xbox_name, "deviceGUID": xbox_guid}:
    raise SystemExit(f"unexpected Xbox identity: {None if config is None else config.attrib}")
mapping = {node.attrib["name"]: node.attrib for node in config.findall("input")}
expected = {
    "up": ("hat", "0", "1"),
    "down": ("hat", "0", "4"),
    "left": ("hat", "0", "8"),
    "right": ("hat", "0", "2"),
    "a": ("button", "0", "1"),
    "b": ("button", "1", "1"),
    "x": ("button", "2", "1"),
    "y": ("button", "3", "1"),
    "select": ("button", "6", "1"),
    "start": ("button", "7", "1"),
    "hotkeyenable": ("button", "8", "1"),
}
for key, (kind, ident, value) in expected.items():
    item = mapping.get(key)
    if not item or (item.get("type"), item.get("id"), item.get("value")) != (kind, ident, value):
        raise SystemExit(f"Xbox {key}: unexpected mapping {item}")
PY

grep -Fq 'RetroArch-Reproducible-Build-Date.patch' \
  "${HISTB_DIR}/components/build-retroarch.sh"
grep -Fq 'PCSX-ReARMed-Reproducible-Build-Date.patch' \
  "${HISTB_DIR}/components/build-libretro-cores.sh"
for patch in \
  "${HISTB_DIR}/patches/RetroArch-Reproducible-Build-Date.patch" \
  "${HISTB_DIR}/patches/PCSX-ReARMed-Reproducible-Build-Date.patch"; do
  grep -Fq 'Oct 20 2021' "${patch}"
  if grep -E '^\+.*__(DATE|TIME)__' "${patch}"; then
    echo "reproducible date patch still adds a wall-clock macro: ${patch}" >&2
    exit 1
  fi
done

# The mGBA audio fix must stay wired in.  Without it the core advertises the
# GBA hardware's runtime-varying sample rate, RetroArch tears down and reopens
# ALSA on every SOUNDBIAS change, and on this board the reopen fails, leaving
# the core permanently silent.  It is applied with --fuzz=0 so drift against the
# pinned archive stops the build instead of silently shipping silent audio.
MGBA_AUDIO_PATCH="${HISTB_DIR}/patches/mGBA-Fixed-Sample-Rate-HiSTB.patch"
grep -Fq 'mGBA-Fixed-Sample-Rate-HiSTB.patch' \
  "${HISTB_DIR}/components/build-libretro-cores.sh"
grep -Fq -- '--fuzz=0' "${HISTB_DIR}/components/build-libretro-cores.sh"
grep -Fq '#define MGBA_FIXED_SAMPLE_RATE 32768' "${MGBA_AUDIO_PATCH}"
grep -Fq 'mAudioResamplerSetSource(&audioResampler, buffer,' "${MGBA_AUDIO_PATCH}"
grep -Fq 'mAudioResamplerProcess(&audioResampler);' "${MGBA_AUDIO_PATCH}"
grep -Fq 'mINTERPOLATOR_SINC' "${MGBA_AUDIO_PATCH}"
# The frontend must never be told to reopen its audio device from
# _audioRateChanged(), otherwise the silence comes back.
grep -Fq -- $'-\tenvironCallback(RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO, &info);' \
  "${MGBA_AUDIO_PATCH}"
if grep -Fq -- $'+\tenvironCallback(RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO' \
  "${MGBA_AUDIO_PATCH}"; then
  echo "mGBA audio patch still emits SET_SYSTEM_AV_INFO from _audioRateChanged()" >&2
  exit 1
fi

# NDS ships no touchscreen and the provisioned pads have no mouse, so the
# shipped melonDS defaults must be driveable with a gamepad alone: the two
# screens sit side by side as equal 960x720 panes (both stay large and nothing
# is wasted, unlike a hybrid layout whose unused half-pane shows as black), and
# "Joystick" maps the touch pointer to the right stick + R3.
# "Mouse" (the upstream default) leaves the touch screen unusable here.
MELONDS_OPT="${HISTB_DIR}/runtime/etc/retroarch-core-defaults/melonDS/melonDS.opt"
grep -Fxq 'melonds_screen_layout = "Left/Right"' "${MELONDS_OPT}"
grep -Fxq 'melonds_touch_mode = "Joystick"' "${MELONDS_OPT}"
# melonDS has no usable GL renderer on the Mali-450 (GLES 2.0 only); the
# software renderer must stay selected or the core fails to initialise video.
grep -Fxq 'melonds_threaded_renderer = "enabled"' "${MELONDS_OPT}"
if grep -Fxq 'melonds_opengl_renderer = "enabled"' "${MELONDS_OPT}"; then
  echo "melonDS must not default to the OpenGL renderer on MV200/MV100" >&2
  exit 1
fi

grep -Fq 'EmulationStation-OptionalSplash-HiSTB.patch' "${HISTB_DIR}/components/build-emulationstation.sh"
grep -Fq 'path == ":/splash.xml" || path == ":/gamesplash.xml"' \
  "${HISTB_DIR}/patches/EmulationStation-OptionalSplash-HiSTB.patch"
# GCC 5.1 silently ignores `#elifdef`, which would leave the generic
# EmulationStation logo as the default splash instead of the EmuELEC one.
grep -Fq 'EmulationStation-DefaultSplashImage-HiSTB.patch' \
  "${HISTB_DIR}/components/build-emulationstation.sh"
grep -Fq '#elif defined(_ENABLEEMUELEC)' \
  "${HISTB_DIR}/patches/EmulationStation-DefaultSplashImage-HiSTB.patch"
# The bundled theme must not override the built-in EmuELEC splash.
grep -Fq 'rm -f -- "${THEME_SOURCE}/splash.xml"' "${HISTB_DIR}/stage-runtime.sh"

python3 - "${HISTB_DIR}/runtime/etc/emulationstation/es_systems.cfg" <<'PY'
import sys
import xml.etree.ElementTree as ET

expected = {
    "nes": "fceumm",
    "snes": "snes9x2010",
    "gb": "gambatte",
    "gba-mgba": "mgba",
    "nds": "melonds",
    "megadrive": "picodrive",
    "pce": "mednafen_pce_fast",
    "psx": "pcsx_rearmed",
    "n64": "parallel_n64",
    "psp": "ppsspp",
    "dreamcast": "flycast_naomi",
    "naomi": "flycast_naomi",
    "atomiswave": "flycast_naomi",
    "arcade": "mame2003_plus",
    "cps1": "fbneo", "cps2": "fbneo", "cps3": "fbneo", "neogeo": "fbneo",
    "fbneo": "fbneo",
    "mame": "mame2003_plus",
    "pgm": "fbneo",
    "pgm2": "fbneo",
    "famicom": "fceumm",
    "tf-nes": "fceumm",
    "tf-snes": "snes9x2010",
    "tf-gb": "gambatte",
    "tf-gba-mgba": "mgba",
    "tf-nds": "melonds",
    "tf-megadrive": "picodrive",
    "tf-pce": "mednafen_pce_fast",
    "tf-psx": "pcsx_rearmed",
    "tf-n64": "parallel_n64",
    "tf-psp": "ppsspp",
    "tf-dreamcast": "flycast_naomi",
    "tf-naomi": "flycast_naomi",
    "tf-atomiswave": "flycast_naomi",
    "tf-arcade": "mame2003_plus",
    "tf-fbneo": "fbneo",
    "tf-mame": "mame2003_plus",
    "tf-pgm": "fbneo",
    "tf-pgm2": "fbneo",
    "tf-nesh": "fceumm",
    "tf-famicom": "fceumm",
    "ports": "ports",
    "tf-ports": "ports",
}
root = ET.parse(sys.argv[1]).getroot()
systems = {node.findtext("name"): node for node in root.findall("system")}
if set(systems) != set(expected):
    raise SystemExit(f"unexpected ES systems: {sorted(systems)}")
for name, core in expected.items():
    command = systems[name].findtext("command") or ""
    if core == "ppsspp":
        wanted = "run-ppsspp.sh %ROM%"
    elif core == "ports":
        wanted = "ports-launch.sh %ROM%"
    elif core is None:
        wanted = '/bin/sh %ROM%'
    else:
        wanted = f'run-retroarch.sh {core} %ROM%'
    if wanted not in command:
        raise SystemExit(f"{name}: missing command fragment {wanted!r}")
    path = systems[name].findtext("path") or ""
    if name in ("psx", "tf-psx"):
        extensions = (systems[name].findtext("extension") or "").split()
        if not {".chd", ".CHD", ".cue", ".bin", ".m3u"}.issubset(extensions):
            raise SystemExit(f"{name}: missing PS1 disc extensions")
    if name in ("ports", "tf-ports"):
        # Ports entries are .run wrappers; a .sh rule would rescan the launchers
        # inside each game folder as separate menu items.
        extensions = (systems[name].findtext("extension") or "").split()
        if {ext.lower() for ext in extensions} != {".run"}:
            raise SystemExit(f"{name}: Ports must scan only .run entries: {extensions}")
    if name.startswith("tf-") and not path.startswith("/media/emuelec-tf/EmuELEC/roms/"):
        raise SystemExit(f"{name}: TF path is not below the stable mount: {path!r}")

# arcade/fbneo/mame must keep distinct theme names so the installed theme can
# resolve an independent logo/background for each system (tf-* variants reuse
# the internal-card mapping on purpose).
theme_map = {
    "arcade": "arcade", "tf-arcade": "arcade",
    "fbneo": "fbneo", "tf-fbneo": "fbneo",
    "mame": "mame", "tf-mame": "mame",
    "pgm": "pgm", "tf-pgm": "pgm",
    "pgm2": "pgm2", "tf-pgm2": "pgm2",
}
for name, wanted_theme in theme_map.items():
    actual_theme = systems[name].findtext("theme")
    if actual_theme != wanted_theme:
        raise SystemExit(
            f"{name}: theme {actual_theme!r} != {wanted_theme!r}; "
            "arcade/fbneo/mame must not share one cover")
PY

python3 -B "${SCRIPT_DIR}/test-es-command-argv.py" \
  "${HISTB_DIR}/runtime/etc/emulationstation/es_systems.cfg"

printf 'PASS: %s-core build, package, launcher, ES mappings, and controller profiles\n' "${#CORE_NAMES[@]}"
