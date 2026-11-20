#!/usr/bin/env bash
# Build the FFmpeg revision pinned by PPSSPP v1.13.2 against the vendor ABI.
set -euo pipefail
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
source "$SCRIPT_DIR/env.sh" >/dev/null
[[ "$HISTB_TARGET" == mv200 ]] || { echo "PPSSPP requires MV200" >&2; exit 1; }
ROOT=$HISTB_WORK_ROOT
REV=3ad7ddb9eb2af898dce8c4b5e9a28b77b3f7ddd7
SRC="$ROOT/build/ppsspp-ffmpeg-port-source"
BUILD="$ROOT/build/ppsspp-ffmpeg-port-build"
PREFIX="$ROOT/build/ppsspp-ffmpeg-port-prefix"
TC="$HISTB_TOOLCHAIN_ROOT"
ARCHIVE="$ROOT/cache/sources/ppsspp-ffmpeg-3ad7ddb9.tar.gz"
mkdir -p "$(dirname "$ARCHIVE")"
if [[ ! -f "$ARCHIVE" ]]; then
  curl -L --fail --connect-timeout 15 --max-time 300 \
    "https://codeload.github.com/hrydgard/ppsspp-ffmpeg/tar.gz/$REV" -o "$ARCHIVE.part"
  mv "$ARCHIVE.part" "$ARCHIVE"
fi
printf '%s  %s\n' ab471002a909b0b984f90858d541079e11363195cd51c2801aedc38a48caa934 "$ARCHIVE" | sha256sum -c -
# Keep this component independent of mutable PoC sources and stale objects.
rm -rf -- "$SRC" "$BUILD" "$PREFIX"
mkdir -p "$SRC"
tar -xzf "$ARCHIVE" -C "$SRC" --strip-components=1 \
  --exclude='*/Windows' --exclude='*/android' --exclude='*/ios' \
  --exclude='*/linux' --exclude='*/macosx' --exclude='*/blackberry' --exclude='*/symbian'
mkdir -p "$BUILD" "$PREFIX"
cd "$BUILD"
"$SRC/configure" --target-os=linux --arch=aarch64 --enable-cross-compile \
  --cross-prefix="$TC/bin/aarch64-histbv100-linux-" \
  --cc="$TC/bin/aarch64-histbv100-linux-gcc" \
  --nm="$TC/bin/aarch64-histbv100-linux-nm" --sysroot="$TC/target" \
  --prefix="$PREFIX" --extra-cflags='-O2 -march=armv8-a -fno-strict-aliasing' \
  --disable-shared --enable-static --enable-pic --disable-debug \
  --disable-everything --disable-doc --disable-programs \
  --disable-avdevice --disable-avfilter --disable-postproc --disable-network \
  --enable-zlib \
  --enable-decoder=h264,mpeg4,mpeg2video,mjpeg,mjpegb,aac,aac_latm,atrac3,atrac3p,mp3,pcm_s16le,pcm_s8 \
  --enable-encoder=huffyuv,ffv1,mjpeg,pcm_s16le \
  --enable-demuxer=h264,m4v,mpegvideo,mpegps,mp3,avi,aac,pmp,oma,pcm_s16le,pcm_s8,wav \
  --enable-muxer=avi \
  --enable-parser=h264,mpeg4video,mpegaudio,mpegvideo,aac,aac_latm
make -j"${HISTB_JOBS:-6}"
make install
printf '%s\n' "$REV" > "$PREFIX/SOURCE-REVISION"
