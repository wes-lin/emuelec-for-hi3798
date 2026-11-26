#!/usr/bin/env bash
# Gate the packaged Lightspark (Flash) runtime: files, ABI, GLES2 backend and
# the documented Mali limitation that made Ruffle unusable on this board.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$SCRIPT_DIR/env.sh" >/dev/null
[[ "$HISTB_TARGET" == mv200 ]] || exit 0
root=${1:-$HISTB_WORK_ROOT/artifacts/overlay/opt/emuelec}

for file in bin/lightspark bin/run-lightspark.sh lib/liblightspark.so.0.10.0 \
    lib/libCore.so share/licenses/lightspark/SOURCE-REVISION; do
  [[ -f "$root/$file" ]] || { echo "missing Flash runtime: $root/$file" >&2; exit 1; }
done
[[ "$(readlink "$root/lib/liblightspark.so.0.10")" == liblightspark.so.0.10.0 ]] || {
  echo 'Flash player library soname link is wrong' >&2
  exit 1
}
"$SCRIPT_DIR/checks/check-elf-abi.sh" \
  "$root/bin/lightspark" "$root/lib/liblightspark.so.0.10.0" "$root/lib/libCore.so"

# The MV200 GPU has no GLES3 and no Vulkan, so the player must be the GLES2
# (nanovg) build.  A host build would instead pull in libGL/libX11.
for forbidden in libGL.so libX11.so libwayland-client.so libvulkan.so; do
  if "${READELF}" -d "$root/lib/liblightspark.so.0.10.0" | grep -q "\[${forbidden}"; then
    echo "Flash player unexpectedly depends on ${forbidden}" >&2
    exit 1
  fi
done
"${READELF}" -d "$root/lib/liblightspark.so.0.10.0" | grep -q '\[libEGL\.so\]' || {
  echo 'Flash player does not link the vendor EGL surface' >&2
  exit 1
}
grep -Fq 'run-lightspark.sh' "$root/etc/emulationstation/es_systems.cfg" || {
  echo 'EmulationStation does not advertise the Flash system' >&2
  exit 1
}
echo 'Lightspark runtime/GLES2/ABI gate passed'
