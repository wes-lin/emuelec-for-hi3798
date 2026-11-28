#!/usr/bin/env bash
#
# Standalone Lightspark (Flash / SWF player) for Hi3798MV200.
#
# Why Lightspark and not Ruffle: the MV200 GPU is a Mali-450 (Utgard) with
# OpenGL ES 2.0 only.  Ruffle renders through wgpu, whose GL backend refuses
# any context below GLES 3.0 (wgpu-hal "Returned GLES context is 2.0, when
# 3.0+ was requested"), so both Ruffle desktop and the experimental
# ruffle_libretro core are unusable on this board.  Lightspark has a native
# GLES2 (nanovg) backend and an SDL2 window path, which matches the vendor
# EGL/fbdev stack the rest of this port already runs on.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../env.sh
source "${SCRIPT_DIR}/env.sh" >/dev/null

# Flash is an MV200-only feature: the MV100 profile is ARMv7 softfp with a
# gcc 4.9.4 toolchain that cannot build the C++14 sources.
[[ "${HISTB_TARGET}" == mv200 ]] || {
  echo "Lightspark: skipped for ${HISTB_TARGET} (MV200 only)"
  exit 0
}

LIGHTSPARK_COMMIT=597425a2b8cd79cdeebed0a5f5a4d49cfdee12e6
XZ_VERSION=5.2.3
JOBS="${HISTB_JOBS:-8}"

ROOT="${HISTB_WORK_ROOT}"
SOURCE_CACHE="${ROOT}/cache/sources"
BUILD_BASE="${ROOT}/build/lightspark-${LIGHTSPARK_COMMIT:0:12}-histb-mv200-v1"
LIGHTSPARK_SRC="${BUILD_BASE}/source"
LIGHTSPARK_BUILD="${BUILD_BASE}/build-libspark"
XZ_SRC="${BUILD_BASE}/xz-source"
XZ_BUILD="${BUILD_BASE}/xz-build"
DEPS="${ROOT}/build/lightspark-deps-mv200-prefix-v1"
RUNTIME="${ROOT}/artifacts/overlay/opt/emuelec"
SDL_SOURCE="${ROOT}/build/sdl2-2.0.9-histb-source/SDL2-2.0.9"
SDL_CONFIGURED="${ROOT}/build/sdl2-2.0.9-histb-build/include/SDL_config.h"
ES_DEPS="${ROOT}/build/emulationstation-deps-mv200-prefix-v1"
CMAKE_BIN="${ROOT}/host-tools/cmake-3.20.6-linux-x86_64/bin/cmake"

LIGHTSPARK_ARCHIVE="${SOURCE_CACHE}/lightspark-${LIGHTSPARK_COMMIT:0:12}.tar.gz"
LIGHTSPARK_SHA256="2d5ff1a4a6ce01a39fdbe729c2455bddf8035656b8714c3e72888e888afd5853"
XZ_ARCHIVE="${SOURCE_CACHE}/xz-${XZ_VERSION}.tar.bz2"
XZ_SHA256="fd9ca16de1052aac899ad3495ad20dfa906c27b4a5070102a2ec35ca3a4740c1"

verify_source() {
  local file="$1" expected="$2" actual
  [[ -f "${file}" ]] || { echo "missing source archive: ${file}" >&2; exit 1; }
  actual="$(sha256sum "${file}" | awk '{print $1}')"
  [[ "${actual}" == "${expected}" ]] || {
    echo "checksum mismatch: ${file}" >&2
    echo "  expected: ${expected}" >&2
    echo "  actual:   ${actual}" >&2
    exit 1
  }
}

verify_source "${LIGHTSPARK_ARCHIVE}" "${LIGHTSPARK_SHA256}"
verify_source "${XZ_ARCHIVE}" "${XZ_SHA256}"

for tool in "${CMAKE_BIN}" "${SDL_SOURCE}/include/SDL.h" "${SDL_CONFIGURED}"; do
  [[ -e "${tool}" ]] || {
    echo "Lightspark prerequisite missing: ${tool}" >&2
    echo "  SDL2 comes from components/build-sdl2.sh; run the full build first." >&2
    exit 1
  }
done

case "${BUILD_BASE}" in
  "${ROOT}/build/"*) rm -rf -- "${BUILD_BASE}" ;;
  *) echo "unsafe build path: ${BUILD_BASE}" >&2; exit 1 ;;
esac
mkdir -p "${LIGHTSPARK_SRC}" "${LIGHTSPARK_BUILD}" "${XZ_SRC}" "${XZ_BUILD}" "${DEPS}/lib/pkgconfig"

# ---------------------------------------------------------------------------
# 1. liblzma (static).  Upstream requires liblzma unconditionally; the vendor
#    tree only ships it for the qt-player sample, so build the pinned xz
#    release that is already in SOURCES.lock instead of patching the player.
# ---------------------------------------------------------------------------
if [[ ! -f "${DEPS}/lib/liblzma.a" ]]; then
  tar -xjf "${XZ_ARCHIVE}" -C "${XZ_SRC}" --strip-components=1
  (
    cd "${XZ_BUILD}"
    "${XZ_SRC}/configure" \
      --build="$(gcc -dumpmachine)" --host="aarch64-histbv100-linux" \
      --prefix="${DEPS}" --disable-shared --enable-static \
      --disable-xz --disable-xzdec --disable-lzmadec --disable-lzmainfo \
      --disable-scripts --disable-doc --disable-nls \
      CC="${CC}" AR="${AR}" RANLIB="${RANLIB}" \
      CFLAGS="-O2 -march=armv8-a --sysroot=${HISTB_SYSROOT}" \
      LDFLAGS="--sysroot=${HISTB_SYSROOT}"
    make -j"${JOBS}"
    make install
  )
fi
[[ -f "${DEPS}/lib/liblzma.a" ]] || { echo "liblzma.a was not installed" >&2; exit 1; }

# ---------------------------------------------------------------------------
# 2. Target pkg-config descriptions.
#
#    The vendor tree is not a sysroot and ships no .pc files, and the SDL2
#    include directory has to be the configured one (SDL_config.h decides that
#    the Mali video driver and the ALSA audio driver are compiled in).  Writing
#    the descriptions here keeps the player build independent of whatever
#    pkg-config happens to find on the build host.
# ---------------------------------------------------------------------------
mkdir -p "${DEPS}/include/SDL2" "${DEPS}/include/curl"
cp "${SDL_SOURCE}/include/"*.h "${DEPS}/include/SDL2/"
cp "${SDL_CONFIGURED}" "${DEPS}/include/SDL2/SDL_config.h"
if [[ -d "${ES_DEPS}/include/curl" ]]; then
  cp "${ES_DEPS}/include/curl/"*.h "${DEPS}/include/curl/"
fi
[[ -f "${DEPS}/include/curl/curl.h" ]] || {
  echo "libcurl headers missing; run components/build-emulationstation.sh first" >&2
  exit 1
}

write_pc() { # name, body
  printf '%s\n' "$2" >"${DEPS}/lib/pkgconfig/$1.pc"
}

write_pc egl "prefix=${HISTB_OUT_ROOT}
libdir=${HISTB_VENDOR_LIB}
includedir=${HISTB_VENDOR_INCLUDE}

Name: egl
Description: Vendor EGL for Mali-450 fbdev
Version: 1.4
Libs: -L\${libdir} -lEGL
Cflags: -I\${includedir}"

write_pc glesv2 "prefix=${HISTB_OUT_ROOT}
libdir=${HISTB_VENDOR_LIB}
includedir=${HISTB_VENDOR_INCLUDE}

Name: glesv2
Description: Vendor OpenGL ES 2.0 (Mali-450 Utgard)
Version: 2.0
Libs: -L\${libdir} -lGLESv2
Cflags: -I\${includedir}"

write_pc sdl2 "prefix=${DEPS}
exec_prefix=\${prefix}
libdir=${RUNTIME}/lib
includedir=\${prefix}/include

Name: sdl2
Description: Simple DirectMedia Layer (HiSTB Mali fbdev)
Version: 2.0.9
Libs: -L\${libdir} -lSDL2
Cflags: -I\${includedir}/SDL2 -D_REENTRANT"

# libcurl is the one EmulationStation already builds for the runtime prefix;
# only its description has to be restated, with our own include and lib dirs.
CURL_VERSION="$(sed -n 's/^Version: //p' "${ES_DEPS}/lib/pkgconfig/libcurl.pc" 2>/dev/null | head -n 1)"
write_pc libcurl "prefix=${DEPS}
exec_prefix=\${prefix}
libdir=${RUNTIME}/lib
includedir=\${prefix}/include

Name: libcurl
Description: Library to transfer files with HTTP/HTTPS
Version: ${CURL_VERSION:-7.71.1}
Libs: -L\${libdir} -lcurl
Cflags: -I\${includedir}"

# ---------------------------------------------------------------------------
# 3. Lightspark itself.
# ---------------------------------------------------------------------------
tar -xzf "${LIGHTSPARK_ARCHIVE}" -C "${LIGHTSPARK_SRC}" --strip-components=1 \
  --exclude='*/tests/*'
patch -d "${LIGHTSPARK_SRC}" -p1 --batch --fuzz=0 \
  <"${SCRIPT_DIR}/patches/Lightspark-CMake320-Install.patch"
patch -d "${LIGHTSPARK_SRC}" -p1 --batch --fuzz=0 \
  <"${SCRIPT_DIR}/patches/Lightspark-GCC5-StdIsnan.patch"
patch -d "${LIGHTSPARK_SRC}" -p1 --batch --fuzz=0 \
  <"${SCRIPT_DIR}/patches/Lightspark-Shutdown-Crash.patch"
patch -d "${LIGHTSPARK_SRC}" -p1 --batch --fuzz=0 \
  <"${SCRIPT_DIR}/patches/Lightspark-Freelist-StoredMemberCount.patch"
patch -d "${LIGHTSPARK_SRC}" -p1 --batch --fuzz=0 \
  <"${SCRIPT_DIR}/patches/Lightspark-AVM1-Stack-Root.patch"
patch -d "${LIGHTSPARK_SRC}" -p1 --batch --fuzz=0 \
  <"${SCRIPT_DIR}/patches/Lightspark-AVM1-InitAction-Local-Write.patch"
patch -d "${LIGHTSPARK_SRC}" -p1 --batch --fuzz=0 \
  <"${SCRIPT_DIR}/patches/Lightspark-GLES2-Texture-Formats.patch"
patch -d "${LIGHTSPARK_SRC}" -p1 --batch --fuzz=0 \
  <"${SCRIPT_DIR}/patches/Lightspark-GLES2-RectMask-Cache.patch"

# Only the descriptions written above may be visible: a host liblzma or
# host SDL2 would link cleanly and then fail on the device.
export PKG_CONFIG_LIBDIR="${DEPS}/lib/pkgconfig"
export PKG_CONFIG_PATH=""
export PKG_CONFIG_SYSROOT_DIR=""
export HISTB_TOOLCHAIN_ROOT HISTB_SYSROOT HISTB_VENDOR_INCLUDE HISTB_VENDOR_LIB HISTB_OUT_ROOT

# libcurl, libSDL2 and liblzma are resolved from their real directories; the
# vendor tree supplies EGL/GLESv2/zlib/jpeg/png/freetype.  -rpath-link is what
# lets the linker resolve libcurl's own libssl/libcrypto/libz dependencies.
LINK_FLAGS="-L${HISTB_VENDOR_LIB} -L${DEPS}/lib -L${RUNTIME}/lib"
LINK_FLAGS+=" -Wl,-rpath-link,${HISTB_VENDOR_LIB}"
LINK_FLAGS+=" -Wl,-rpath-link,${RUNTIME}/lib"

"${CMAKE_BIN}" -S "${LIGHTSPARK_SRC}" -B "${LIGHTSPARK_BUILD}" \
  -DCMAKE_TOOLCHAIN_FILE="${SCRIPT_DIR}/cmake/lightspark-mv200.cmake" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX=/opt/emuelec \
  -DCMAKE_INSTALL_RPATH=/opt/emuelec/lib \
  -DCMAKE_BUILD_WITH_INSTALL_RPATH=ON \
  -DPRIVATELIBDIR=/opt/emuelec/lib \
  -DENABLE_GLES2=ON -DENABLE_GLES3=OFF \
  -DCOMPILE_NPAPI_PLUGIN=OFF -DCOMPILE_PPAPI_PLUGIN=OFF \
  -DENABLE_CURL=ON -DENABLE_RTMP=OFF -DENABLE_LLVM=OFF -DENABLE_CAIRO=OFF \
  -DENABLE_LIBAVCODEC=OFF \
  -DENABLE_SSE2=OFF \
  -DENABLE_TEST_RUNNER=OFF -DENABLE_FILESYSTEM_TESTS=OFF \
  -DINSTALL_SYSTEM_CONFIGURATION=OFF \
  -DZLIB_LIBRARY="${HISTB_VENDOR_LIB}/libz.so" \
  -DZLIB_INCLUDE_DIR="${HISTB_VENDOR_INCLUDE}" \
  -DJPEG_LIBRARY="${HISTB_VENDOR_LIB}/libjpeg.so" \
  -DJPEG_INCLUDE_DIR="${HISTB_VENDOR_INCLUDE}" \
  -DPNG_LIBRARY="${HISTB_VENDOR_LIB}/libpng.so" \
  -DPNG_PNG_INCLUDE_DIR="${HISTB_VENDOR_INCLUDE}" \
  -DFREETYPE_LIBRARY="${HISTB_VENDOR_LIB}/libfreetype.so" \
  -DFREETYPE_INCLUDE_DIRS="${HISTB_VENDOR_INCLUDE}/freetype2" \
  -DCMAKE_EXE_LINKER_FLAGS="${LINK_FLAGS}" \
  -DCMAKE_SHARED_LINKER_FLAGS="${LINK_FLAGS}" \
  -DCMAKE_C_FLAGS="-O2 -fno-strict-aliasing" \
  -DCMAKE_CXX_FLAGS="-O2 -fno-strict-aliasing -Wno-deprecated-declarations -Wno-unused-local-typedefs"
"${CMAKE_BIN}" --build "${LIGHTSPARK_BUILD}" -j"${JOBS}"

LIGHTSPARK_OUT="${LIGHTSPARK_BUILD}/aarch64/Release"
[[ -x "${LIGHTSPARK_OUT}/bin/lightspark" ]] || {
  echo "Lightspark build produced no executable" >&2
  exit 1
}

# ---------------------------------------------------------------------------
# 4. Stage the runtime payload.
#
#    flashplayer is what EmulationStation launches; liblightspark.so/libCore.so
#    sit next to the other runtime libraries so the existing dependency-closure
#    audit (checks/check-runtime-deps.sh) covers them.
# ---------------------------------------------------------------------------
install -d "${RUNTIME}/bin" "${RUNTIME}/lib" "${RUNTIME}/share/licenses/lightspark"
install -m 0755 "${LIGHTSPARK_OUT}/bin/lightspark" "${RUNTIME}/bin/lightspark"
install -m 0644 "${LIGHTSPARK_OUT}/lib/liblightspark.so.0.10.0" \
  "${RUNTIME}/lib/liblightspark.so.0.10.0"
ln -sfn liblightspark.so.0.10.0 "${RUNTIME}/lib/liblightspark.so.0.10"
ln -sfn liblightspark.so.0.10 "${RUNTIME}/lib/liblightspark.so"
install -m 0755 "${LIGHTSPARK_OUT}/lib/libCore.so" "${RUNTIME}/lib/libCore.so"

# Retain the licences of everything compiled into the payload.
while IFS= read -r -d '' file; do
  relative="${file#"${LIGHTSPARK_SRC}/"}"
  install -D -m 0644 "${file}" "${RUNTIME}/share/licenses/lightspark/${relative}"
done < <(find "${LIGHTSPARK_SRC}" -type f \
  \( -iname 'license*' -o -iname 'copying*' -o -iname 'copyright*' \) -print0)
while IFS= read -r -d '' file; do
  relative="${file#"${XZ_SRC}/"}"
  install -D -m 0644 "${file}" "${RUNTIME}/share/licenses/lightspark/xz/${relative}"
done < <(find "${XZ_SRC}" -type f \
  \( -iname 'license*' -o -iname 'copying*' -o -iname 'copyright*' \) -print0)

printf '%s\n' "${LIGHTSPARK_COMMIT}" >"${RUNTIME}/share/licenses/lightspark/SOURCE-REVISION"

"${SCRIPT_DIR}/checks/check-elf-abi.sh" \
  "${RUNTIME}/bin/lightspark" \
  "${RUNTIME}/lib/liblightspark.so.0.10.0" \
  "${RUNTIME}/lib/libCore.so"

printf 'built %s (Lightspark %s, GLES2)\n' \
  "${RUNTIME}/bin/lightspark" "${LIGHTSPARK_COMMIT:0:12}"
