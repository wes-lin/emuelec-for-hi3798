#!/bin/bash
# Install the workspace's verified development/runtime outputs into this product.
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$SCRIPT_DIR/env.sh" >/dev/null
workspace=${HISTB_WORKSPACE_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}
prefix=$HISTB_RUNTIME_PREFIX
destination=$HISTB_WORK_ROOT/artifacts/overlay/opt/emuelec
python3 "$workspace/scripts/port-package.py" verify "$prefix"
mkdir -p "$destination/lib" "$destination/include" "$destination/share/licenses/runtime"
cp -a "$prefix/lib/"libSDL2*.so* "$prefix/lib/"libasound.so* "$destination/lib/"
cp -a "$prefix/include/." "$destination/include/"
rm -rf "$destination/share/alsa"
cp -a "$prefix/share/alsa" "$destination/share/"
cp -a "$prefix/share/licenses/." "$destination/share/licenses/runtime/"
mkdir -p "$destination/bin"
sed "s#^prefix=.*#prefix=${destination}#" "$prefix/bin/sdl2-config" > "$destination/bin/sdl2-config"
chmod +x "$destination/bin/sdl2-config"
install -m 755 "$SCRIPT_DIR/runtime/bin/histb-runtime-exec" "$destination/bin/histb-runtime-exec"
"${CC}" ${CPPFLAGS} ${CFLAGS} -I"$destination/include/SDL2" -D_REENTRANT \
 "$SCRIPT_DIR/sdl2-smoke.c" -o "$destination/bin/histb-sdl2-smoke" \
 ${LDFLAGS} -L"$destination/lib" -Wl,-rpath,/opt/emuelec/lib \
 -lSDL2 -lEGL -lGLESv2 -ldl -lpthread -lm -lrt
"$SCRIPT_DIR/checks/check-elf-abi.sh" "$destination/bin/histb-sdl2-smoke"
if [[ "${HISTB_KERNEL_612:-0}" = 1 ]]; then
  # Restores the saved "audio.volume" to the AIAO Master mixer at frontend
  # start; the driver resets its gain to 30 on every module load.
  "${CC}" ${CPPFLAGS} ${CFLAGS} -I"${HISTB_ALSA_INCLUDE}" \
    "$SCRIPT_DIR/runtime/src/histb-audio-volume.c" -o "$destination/bin/histb-audio-volume" \
    ${LDFLAGS} -L"$destination/lib" -Wl,-rpath,/opt/emuelec/lib -lasound
  "$SCRIPT_DIR/checks/check-elf-abi.sh" "$destination/bin/histb-audio-volume"
fi
echo "Installed shared runtime into $destination"
