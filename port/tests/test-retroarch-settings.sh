#!/usr/bin/env bash
#
# Off-device contract test for the RetroArch settings that EMUELEC SETTINGS
# writes into emuelec.conf.
#
# Two switches used to write a key that nothing read:
#   AUDIO DEVICE      ee_audio_device   -> RetroArch audio_device
#   SHOW RETROARCH FPS global.showFPS   -> RetroArch fps_show
# run-retroarch.sh regenerates a runtime config on every launch, so this test
# extracts that generation block into a throwaway script with fixed paths and
# asserts the emitted keys for every value the frontend can store plus the
# malformed cases a hand-edited file can contain.
#
# The emuelec.conf values are attacker-reachable in the sense that the file is
# writable by the frontend and by the player over SSH, and the result is written
# into a config file under /storage, so quoting matters: a value that escapes
# into the config must not be able to inject another directive.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HISTB_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
LAUNCHER="${HISTB_DIR}/runtime/bin/run-retroarch.sh"

[[ -f "${LAUNCHER}" ]] || { echo "launcher is missing: ${LAUNCHER}" >&2; exit 1; }

WORK="$(mktemp -d)"
cleanup() { rm -rf "${WORK}"; }
trap cleanup EXIT

pass() { echo "PASS: $1"; }

CONF="${WORK}/storage/.config/emuelec/configs/emuelec.conf"
RUNTIME_CFG="${WORK}/storage/ee/config/retroarch-histb-runtime.cfg"
mkdir -p "$(dirname "${CONF}")" "$(dirname "${RUNTIME_CFG}")"

# Extract the generation block from the launcher so the test cannot drift from
# the shipped script.
python3 - "${LAUNCHER}" "${WORK}/block.sh" "${WORK}" <<'PY'
import pathlib, sys
launcher, dest, work = sys.argv[1], sys.argv[2], sys.argv[3]
text = pathlib.Path(launcher).read_text()
start = text.index('EMUELEC_CONF=')
end = text.index('} >"${RUNTIME_CONFIG}.new"') + len('} >"${RUNTIME_CONFIG}.new"')
block = text[start:end]
prelude = f'''#!/bin/sh
set -u
STORAGE_ROOT={work}/storage
RUNTIME_ROOT=/opt/emuelec
BIOS_ROOT={work}/bios
HOME_ROOT={work}/storage/ee/config
RUNTIME_CONFIG=${{HOME_ROOT}}/retroarch-histb-runtime.cfg
AUDIO_DRIVER=${{AUDIO_DRIVER:-alsa}}
CORE_SOURCE=
FLYCAST_DC=false
'''
tail = '\nmv -f "${RUNTIME_CONFIG}.new" "${RUNTIME_CONFIG}"\n'
pathlib.Path(dest).write_text(prelude + block + tail)
PY
chmod 0755 "${WORK}/block.sh"

generate()
{
  # $1 is the emuelec.conf payload, $2 optionally overrides AUDIO_DRIVER.
  printf '%s' "$1" >"${CONF}"
  AUDIO_DRIVER="${2:-alsa}" sh "${WORK}/block.sh"
}

field()
{
  # Print the value of one directive, or the empty string when it is absent.
  sed -n "s/^$1 = \"\\(.*\\)\"$/\\1/p" "${RUNTIME_CFG}" | sed -n '1p'
}

# --------------------------------------------------------------- defaults -----
# No keys at all: preserve the behaviour of every image built before these
# switches existed.  fps_show is written explicitly so a player who once enabled
# it cannot keep it after resetting the file.
generate ''
[[ -z "$(field audio_device)" ]] || {
  echo "audio_device was emitted without a saved value: $(field audio_device)" >&2
  exit 1
}
[[ "$(field fps_show)" = "false" ]] || {
  echo "fps_show default is not false: $(field fps_show)" >&2
  exit 1
}
pass "no saved settings keeps the previous launch behaviour"

# ----------------------------------------------------------------- audio ------
generate 'ee_audio_device=0,0
'
[[ "$(field audio_device)" = "hw:0,0" ]] || {
  echo "0,0 was not mapped to hw:0,0: $(field audio_device)" >&2
  exit 1
}
pass "AUDIO DEVICE card,device maps to an ALSA device name"

generate 'ee_audio_device=1,0
'
[[ "$(field audio_device)" = "hw:1,0" ]] || { echo "1,0 mapping failed" >&2; exit 1; }
pass "a non-zero card index is preserved"

# "auto" means "let RetroArch choose", which on this SoC is the AIAO default.
generate 'ee_audio_device=auto
'
[[ -z "$(field audio_device)" ]] || {
  echo "auto emitted an explicit device: $(field audio_device)" >&2
  exit 1
}
pass "auto leaves the device to RetroArch"

# A hand-edited or corrupted value must not reach the config.
for bad in 'nonsense' 'a,b' '0,0" ' '0,0\nfoo' '..' ',' ',0'; do
  generate "ee_audio_device=${bad}
"
  [[ -z "$(field audio_device)" ]] || {
    echo "malformed audio device '${bad}' was emitted as $(field audio_device)" >&2
    exit 1
  }
done
pass "malformed audio device values are ignored"

# The null-driver fallback means the card was never handed over, so pinning a
# device would be misleading in the log and pointless for the run.
generate 'ee_audio_device=0,0
' null
[[ -z "$(field audio_device)" ]] || {
  echo "a device was pinned while the run uses the null driver" >&2
  exit 1
}
[[ "$(field audio_driver)" = "null" ]] || { echo "audio_driver was not preserved" >&2; exit 1; }
pass "the null-driver fallback drops the pinned device"

# ------------------------------------------------------------------ fps -------
generate 'global.showFPS=1
'
[[ "$(field fps_show)" = "true" ]] || { echo "showFPS=1 did not enable fps_show" >&2; exit 1; }
pass "SHOW RETROARCH FPS enables fps_show"

generate 'global.showFPS=0
'
[[ "$(field fps_show)" = "false" ]] || { echo "showFPS=0 did not disable fps_show" >&2; exit 1; }
pass "SHOW RETROARCH FPS off disables fps_show"

# Anything that is not exactly "1" is off: the switch only ever writes 0 or 1,
# so a stray value is a corrupted file rather than an intent.
for bad in 'yes' 'true' '2' '1 ' 'on'; do
  generate "global.showFPS=${bad}
"
  [[ "$(field fps_show)" = "false" ]] || {
    echo "showFPS='${bad}' was treated as enabled" >&2
    exit 1
  }
done
pass "non-canonical FPS values fall back to off"

# ------------------------------------------------------------ file shape -----
# The generated file must stay a flat key = "value" list; an injected newline
# would show up as a line without the expected shape.
generate 'global.showFPS=1
'
if grep -vE '^[a-z_]+ = ".*"$' "${RUNTIME_CFG}" | grep -q .; then
  echo "runtime config contains malformed lines:" >&2
  grep -vE '^[a-z_]+ = ".*"$' "${RUNTIME_CFG}" >&2
  exit 1
fi
pass "the generated config stays well formed"

echo "PASS: RetroArch settings contract"
