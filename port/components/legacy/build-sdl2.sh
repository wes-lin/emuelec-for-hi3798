#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=../env.sh
source "${SCRIPT_DIR}/env.sh" >/dev/null

SDL_VERSION="2.0.9"
SDL_SHA256="255186dc676ecd0c1dbf10ec8a2cc5d6869b5079d8a38194c2aecdff54b324b1"
ARCHIVE="${HISTB_WORK_ROOT}/cache/sources/SDL2-${SDL_VERSION}.tar.gz"
SOURCE_PARENT="${HISTB_WORK_ROOT}/build/sdl2-${SDL_VERSION}-histb-source"
SOURCE_DIR="${SOURCE_PARENT}/SDL2-${SDL_VERSION}"
BUILD_DIR="${HISTB_WORK_ROOT}/build/sdl2-${SDL_VERSION}-histb-build"
STAGE_ROOT="${HISTB_WORK_ROOT}/artifacts/overlay"
# Amlogic's Mali-enable patch, mirrored from the pinned EmuELEC checkout
# (packages/sx05re/tools/SDL2-git/patches/Amlogic) so the port still builds
# when the emuelec submodule has not been initialised.
MALI_ENABLE_PATCH="${SCRIPT_DIR}/patches/SDL2-git-001-enable_mali.patch"
MALI_ENABLE_PATCH_SHA256=300ba5e60ecfe878f27dc3ed93f07c6053585047577d3debbc13958883354570
# SDL 2.0.9 leaves SDL_EVDEV_Init() as "TODO: scan the devices manually" when
# built with --disable-libudev, so keyboard/mouse/remote event nodes are never
# opened and EmulationStation sits on the "NO GAMEPADS" screen forever.  This
# patch adds the missing /dev/input/event* probe.
EVDEV_SCAN_PATCH="${SCRIPT_DIR}/patches/SDL2-git-evdev-scan.patch"
EVDEV_SCAN_PATCH_SHA256=809bcb78b6f3519d936a0d0b4818120ed8cbbfa532a646d0fdb680650a2f42e9
JOBS="${HISTB_JOBS:-4}"

if [[ ! -f "${ARCHIVE}" ]]; then
  echo "missing SDL archive: ${ARCHIVE}" >&2
  echo "download https://www.libsdl.org/release/SDL2-${SDL_VERSION}.tar.gz there first" >&2
  exit 1
fi
printf '%s  %s\n' "${SDL_SHA256}" "${ARCHIVE}" | sha256sum --check --status || {
  echo "SDL archive checksum mismatch: ${ARCHIVE}" >&2
  exit 1
}

printf '%s  %s\n' "${MALI_ENABLE_PATCH_SHA256}" "${MALI_ENABLE_PATCH}" |
  sha256sum --check --status || {
  echo "SDL Mali patch checksum mismatch: ${MALI_ENABLE_PATCH}" >&2
  exit 1
}

printf '%s  %s\n' "${EVDEV_SCAN_PATCH_SHA256}" "${EVDEV_SCAN_PATCH}" |
  sha256sum --check --status || {
  echo "SDL evdev scan patch checksum mismatch: ${EVDEV_SCAN_PATCH}" >&2
  exit 1
}

for reset_path in "${SOURCE_PARENT}" "${BUILD_DIR}"; do
  case "${reset_path}" in
    "${HISTB_WORK_ROOT}/build/"*) rm -rf -- "${reset_path}" ;;
    *) echo "refusing to reset path outside build root: ${reset_path}" >&2; exit 1 ;;
  esac
done
mkdir -p "${SOURCE_PARENT}" "${BUILD_DIR}" "${STAGE_ROOT}"
tar -xzf "${ARCHIVE}" -C "${SOURCE_PARENT}"
patch -d "${SOURCE_DIR}" -p1 --forward --batch \
  < "${MALI_ENABLE_PATCH}"
patch -d "${SOURCE_DIR}" -p1 --forward --batch \
  < "${SCRIPT_DIR}/patches/SDL2-git-HiSTB.patch"
patch -d "${SOURCE_DIR}" -p1 --forward --batch \
  < "${EVDEV_SCAN_PATCH}"

cd "${BUILD_DIR}"

export CPPFLAGS="${CPPFLAGS} -DEGL_API_FBDEV=1 -DEGL_API_UTGARD=1"
export CFLAGS="${CFLAGS} -O2"
ALSA_LIB_DIR="$(dirname "${HISTB_ALSA_LIBRARY}")"
# SDL2 2.0.9 probes for <alsa/asoundlib.h> with the compiler's own CPPFLAGS and
# then links with LDFLAGS; the ALSA_CFLAGS/ALSA_LIBS variables below only feed
# the pkg-config style lookups, which are disabled (PKG_CONFIG=false).  Without
# these explicit paths the probe fails, configure leaves ALSA out, and SDL2 is
# built with no audio backend at all -- which surfaces on the target as
# EmulationStation's "Audio target 'alsa' not available".
export CPPFLAGS="${CPPFLAGS} -I${HISTB_ALSA_INCLUDE}"
export LDFLAGS="${LDFLAGS} -L${ALSA_LIB_DIR} -Wl,-rpath-link,${ALSA_LIB_DIR}"
export ALSA_CFLAGS="-I${HISTB_ALSA_INCLUDE} -I${HISTB_ALSA_INCLUDE}/alsa"
export ALSA_LIBS="-L${ALSA_LIB_DIR} -lasound"
export PKG_CONFIG=false

"${SOURCE_DIR}/configure" \
  --host="${HISTB_HOST_TRIPLET}" \
  --prefix=/opt/emuelec \
  --enable-shared \
  --disable-static \
  --enable-threads \
  --enable-alsa \
  --enable-alsa-shared \
  --disable-oss \
  --disable-diskaudio \
  --disable-dummyaudio \
  --disable-pulseaudio \
  --disable-jack \
  --disable-esd \
  --disable-arts \
  --disable-nas \
  --disable-sndio \
  --disable-dbus \
  --disable-ime \
  --disable-libudev \
  --disable-ibus \
  --disable-fcitx \
  --disable-video-x11 \
  --disable-video-wayland \
  --disable-video-mir \
  --disable-video-directfb \
  --disable-video-kmsdrm \
  --disable-video-vivante \
  --disable-video-vulkan \
  --disable-video-opengles1 \
  --enable-video-opengles2 \
  --enable-video-opengles \
  --enable-video-mali \
  --enable-joystick \
  --disable-haptic \
  --disable-sensor \
  --disable-rpath

make -j"${JOBS}"
make DESTDIR="${STAGE_ROOT}" install

"${STRIP}" --strip-unneeded \
  "${STAGE_ROOT}/opt/emuelec/lib/libSDL2-2.0.so.0.9.0"

mkdir -p "${STAGE_ROOT}/opt/emuelec/bin"
"${CC}" ${CPPFLAGS} ${CFLAGS} \
  -I"${STAGE_ROOT}/opt/emuelec/include/SDL2" -D_REENTRANT \
  "${SCRIPT_DIR}/sdl2-smoke.c" \
  -o "${STAGE_ROOT}/opt/emuelec/bin/histb-sdl2-smoke" \
  ${LDFLAGS} -L"${STAGE_ROOT}/opt/emuelec/lib" \
  -Wl,-rpath,/opt/emuelec/lib -lSDL2 -lEGL -lGLESv2 -ldl -lpthread -lm -lrt

mapfile -t ABI_TARGETS < <(find "${STAGE_ROOT}/opt/emuelec/lib" -maxdepth 1 \
  -type f -name 'libSDL2-*.so.*' -print)
ABI_TARGETS+=("${STAGE_ROOT}/opt/emuelec/bin/histb-sdl2-smoke")
"${SCRIPT_DIR}/checks/check-elf-abi.sh" "${ABI_TARGETS[@]}"

printf 'SDL2 staged under %s/opt/emuelec\n' "${STAGE_ROOT}"
