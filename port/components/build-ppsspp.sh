#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${SCRIPT_DIR}/env.sh" >/dev/null
[[ "$HISTB_TARGET" == mv200 ]] || { echo "PPSSPP: skipped for $HISTB_TARGET"; exit 0; }
PPSSPP_SRC=$HISTB_WORK_ROOT/build/ppsspp-1.13.2-histb-source
BUILD_DIR=$HISTB_WORK_ROOT/build/ppsspp-1.13.2-histb-build
SDL_PREFIX=$HISTB_WORK_ROOT/artifacts/overlay/opt/emuelec
FFMPEG_PREFIX=$HISTB_WORK_ROOT/build/ppsspp-ffmpeg-port-prefix
CMAKE_BIN=$HISTB_WORK_ROOT/host-tools/cmake-3.20.6-linux-x86_64/bin/cmake
JOBS=${HISTB_JOBS:-6}
export HISTB_TOOLCHAIN_ROOT HISTB_SYSROOT HISTB_VENDOR_INCLUDE
bash "$SCRIPT_DIR/components/build-ppsspp-ffmpeg.sh"
rm -rf -- "$PPSSPP_SRC" "$BUILD_DIR"
mkdir -p "$PPSSPP_SRC" "$BUILD_DIR"
python3 - "$SCRIPT_DIR/ppsspp-sources.json" "$HISTB_WORK_ROOT/cache/sources" "$PPSSPP_SRC" <<'PYCODE'
import hashlib,json,pathlib,subprocess,sys,urllib.request
manifest,cache,out=map(pathlib.Path,sys.argv[1:])
for row in json.loads(manifest.read_text()):
    archive=cache/row['name']
    if not archive.exists():
        with urllib.request.urlopen(row['url'],timeout=180) as response:
            archive.with_suffix('.part').write_bytes(response.read())
        archive.with_suffix('.part').rename(archive)
    if hashlib.sha256(archive.read_bytes()).hexdigest()!=row['sha256']:
        raise SystemExit('PPSSPP source checksum mismatch: '+str(archive))
    dest=out/row['path'];dest.mkdir(parents=True,exist_ok=True)
    subprocess.run(['tar','-xzf',str(archive),'--strip-components=1','-C',str(dest)],check=True)
PYCODE
patch -d "$PPSSPP_SRC" -p1 --batch --fuzz=0 < "$SCRIPT_DIR/patches/PPSSPP-GCC5-xBRZ.patch"
patch -d "$PPSSPP_SRC" -p1 --batch --fuzz=0 < "$SCRIPT_DIR/patches/PPSSPP-SDL-Exit-Chord.patch"
patch -d "$PPSSPP_SRC" -p1 --batch --fuzz=0 < "$SCRIPT_DIR/patches/PPSSPP-HiSTB-SDL.patch"
patch -d "$PPSSPP_SRC" -p1 --batch --fuzz=0 < "$SCRIPT_DIR/patches/PPSSPP-Assets-Root.patch"
patch -d "$PPSSPP_SRC" -p1 --batch --fuzz=0 < "$SCRIPT_DIR/patches/PPSSPP-SDL-Escape-Exit.patch"
# Runtime staging removes development headers; keep a private build copy.
SDL_INCLUDE=$BUILD_DIR/sdl-include
mkdir -p "$SDL_INCLUDE"
if [[ -f "$SDL_PREFIX/include/SDL2/SDL.h" ]]; then
    cp "$SDL_PREFIX/include/SDL2/"*.h "$SDL_INCLUDE/"
else
    cp "$HISTB_WORK_ROOT/build/sdl2-2.0.9-histb-source/SDL2-2.0.9/include/"*.h "$SDL_INCLUDE/"
    cp "$HISTB_WORK_ROOT/build/sdl2-2.0.9-histb-build/include/SDL_config.h" "$SDL_INCLUDE/"
fi
cat > "$BUILD_DIR/git-version.cpp" <<'VERSION'
const char *PPSSPP_GIT_VERSION = "v1.13.2-histb";
#define PPSSPP_GIT_VERSION_NO_UPDATE 1
VERSION
"${CMAKE_BIN}" -S "${PPSSPP_SRC}" -B "${BUILD_DIR}" \
  -U 'FFmpeg_*' \
  -DCMAKE_TOOLCHAIN_FILE="${SCRIPT_DIR}/cmake/ppsspp-mv200.cmake" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX=/opt/emuelec \
  -DCMAKE_BUILD_WITH_INSTALL_RPATH=ON \
  -DCMAKE_INSTALL_RPATH=/opt/emuelec/lib \
  -DUSING_GLES2=ON \
  -DUSING_EGL=OFF \
  -DUSING_FBDEV=OFF \
  -DARM64=ON \
  -DARM=OFF -DARMV7=OFF -DX86=OFF -DX86_64=OFF -DMIPS=OFF -DRISCV64=OFF \
  -DUSING_X11_VULKAN=OFF \
  -DUSE_VULKAN_DISPLAY_KHR=OFF \
  -DUSE_WAYLAND_WSI=OFF \
  -DUSE_SYSTEM_LIBSDL2=ON \
  -DSDL2_LIBRARY="${SDL_PREFIX}/lib/libSDL2.so" \
  -DSDL2_INCLUDE_DIR="${SDL_INCLUDE}" \
  -DUSE_SYSTEM_LIBPNG=OFF \
  -DUSE_SYSTEM_LIBZIP=OFF \
  -DUSE_SYSTEM_ZSTD=OFF \
  -DUSE_SYSTEM_SNAPPY=OFF \
  -DUSE_SYSTEM_MINIUPNPC=OFF \
  -DUSE_SYSTEM_FFMPEG=OFF \
  -DUSE_FFMPEG=ON \
  -DFFMPEG_DIR="${FFMPEG_PREFIX}" \
  -DUSE_DISCORD=OFF \
  -DUSE_MINIUPNPC=OFF \
  -DUSE_QT_UI=OFF \
  -DLIBRETRO=OFF \
  -DHEADLESS=OFF \
  -DUNITTEST=OFF \
  -DCMAKE_C_FLAGS="-O2 -Wno-error -D_DEFAULT_SOURCE" \
  -DCMAKE_CXX_FLAGS="-O2 -Wno-error -D_DEFAULT_SOURCE"


"$CMAKE_BIN" --build "$BUILD_DIR" -j"$JOBS"
install -d "$SDL_PREFIX/bin" "$SDL_PREFIX/share/ppsspp" "$SDL_PREFIX/share/licenses/ppsspp"
install -m 755 "$BUILD_DIR/PPSSPPSDL" "$SDL_PREFIX/bin/PPSSPPSDL"
"${HISTB_CROSS_PREFIX}strip" "$SDL_PREFIX/bin/PPSSPPSDL"
"$CC" -Wall -Wextra -Werror -O2 "$SCRIPT_DIR/runtime/src/histb-fb-alpha.c" -o "$SDL_PREFIX/bin/histb-fb-alpha"
rm -rf "$SDL_PREFIX/share/ppsspp/assets"
cp -a "$BUILD_DIR/assets" "$SDL_PREFIX/share/ppsspp/assets"
# Ship God of War: Ghost of Sparta at its native 30 fps rhythm.  Upstream keeps
# GoWFramerateHack30 commented out ("most people wouldn't need it"), but on the
# MV200's Mali-450 the 60 fps path is unplayable, so enable it in the shipped
# compat database instead of asking every user for an override file.
# The database uses CRLF line endings, so a `$`-anchored pattern never matches;
# uncomment exactly the one entry inside the GoWFramerateHack30 section.
awk '
  /^\[GoWFramerateHack30\]/ { section = 1 }
  section && /^\[/ && !/GoWFramerateHack30/ { section = 0 }
  section && $0 == "# UCUS98737 = true\r" { print "UCUS98737 = true\r"; done = 1; next }
  { print }
  END { exit done ? 0 : 1 }
' "$SDL_PREFIX/share/ppsspp/assets/compat.ini" > "$SDL_PREFIX/share/ppsspp/assets/compat.ini.new" || {
    rm -f "$SDL_PREFIX/share/ppsspp/assets/compat.ini.new"
    echo 'could not enable the God of War 30 fps compat flag' >&2
    exit 1
}
mv -f "$SDL_PREFIX/share/ppsspp/assets/compat.ini.new" "$SDL_PREFIX/share/ppsspp/assets/compat.ini"
find "$SDL_PREFIX/share/ppsspp" -name '.git*' -type f -delete
for tree in "$PPSSPP_SRC" "$HISTB_WORK_ROOT/build/ppsspp-ffmpeg-port-source"; do
    prefix=ppsspp; [[ "$tree" == "$PPSSPP_SRC" ]] || prefix=ffmpeg
    while IFS= read -r -d '' file; do
        relative=${file#"$tree/"}
        install -D -m 644 "$file" "$SDL_PREFIX/share/licenses/ppsspp/$prefix/$relative"
    done < <(find "$tree" -type f \( -iname 'license*' -o -iname 'copying*' -o -iname 'copyright*' \) -print0)
done
cp "$SCRIPT_DIR/ppsspp-sources.json" "$SDL_PREFIX/share/licenses/ppsspp/sources.json"
"$SCRIPT_DIR/checks/check-elf-abi.sh" "$SDL_PREFIX/bin/PPSSPPSDL" "$SDL_PREFIX/bin/histb-fb-alpha"
