#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=../env.sh
source "${SCRIPT_DIR}/env.sh" >/dev/null

ALSA_VERSION="1.0.28"
ALSA_SHA256="3c074b85dde1b30e78ef4995579765833e5b693fbbd8f834c335e080cb734a6d"
ARCHIVE="${HISTB_SDK_ROOT}/third_party/open_source/alsa-lib-${ALSA_VERSION}.tar.bz2"
SOURCE_PARENT="${HISTB_WORK_ROOT}/build/alsa-lib-${ALSA_VERSION}-histb-source"
SOURCE_DIR="${SOURCE_PARENT}/alsa-lib-${ALSA_VERSION}"
BUILD_DIR="${HISTB_WORK_ROOT}/build/alsa-lib-${ALSA_VERSION}-histb-build"
STAGE_ROOT="${HISTB_WORK_ROOT}/artifacts/overlay"
JOBS="${HISTB_JOBS:-4}"

# The MV100 vendor tree already ships a 32-bit libasound.so, so this step is a
# no-op for that profile.  The MV200 64-bit vendor tree does not, and SDL2 needs
# alsa-lib headers and a matching shared library before it can be configured.
if [[ "${HISTB_ALSA_BUILD_NEEDED}" != 1 ]]; then
  echo "alsa-lib is provided by the ${HISTB_TARGET} vendor tree; nothing to build"
  exit 0
fi

if [[ ! -f "${ARCHIVE}" ]]; then
  echo "missing alsa-lib archive: ${ARCHIVE}" >&2
  echo "it is part of the pinned SDK: third_party/open_source/alsa-lib-${ALSA_VERSION}.tar.bz2" >&2
  exit 1
fi

printf '%s  %s\n' "${ALSA_SHA256}" "${ARCHIVE}" | sha256sum --check --status || {
  echo "alsa-lib archive checksum mismatch: ${ARCHIVE}" >&2
  exit 1
}

for reset_path in "${SOURCE_PARENT}" "${BUILD_DIR}" "${HISTB_ALSA_PREFIX}"; do
  case "${reset_path}" in
    "${HISTB_WORK_ROOT}/build/"*) rm -rf -- "${reset_path}" ;;
    *) echo "refusing to reset path outside build root: ${reset_path}" >&2; exit 1 ;;
  esac
done
mkdir -p "${SOURCE_PARENT}" "${BUILD_DIR}" "${STAGE_ROOT}/opt/emuelec/lib"
tar -xjf "${ARCHIVE}" -C "${SOURCE_PARENT}"
cd "${BUILD_DIR}"
# The prefix is the *runtime* layout (/opt/emuelec), which is what alsa-lib
# bakes into the shared object.  Install into the staging tree through DESTDIR
# so the host build never writes outside ${HISTB_WORK_ROOT}.  Baking a host
# prefix makes the library resolve "/cards/aliases.conf" against
# /home/.../alsa-lib-1.0.28-histb-prefix/share/alsa at run time, which does not
# exist on the device: snd_pcm_open() then fails with "Unknown PCM
# cards.pcm.default" and SDL reports "Couldn't open audio device".
ALSA_RUNTIME_PREFIX=/opt/emuelec
"${SOURCE_DIR}/configure" \
  --host="${HISTB_HOST_TRIPLET}" \
  --prefix="${ALSA_RUNTIME_PREFIX}" \
  --with-configdir="${ALSA_RUNTIME_PREFIX}/share/alsa" \
  --with-plugindir="${ALSA_RUNTIME_PREFIX}/lib/alsa-lib" \
  --enable-shared \
  --disable-static \
  --disable-python

make -j"${JOBS}"
make install DESTDIR="${HISTB_ALSA_PREFIX}"

"${STRIP}" --strip-unneeded \
  "${HISTB_ALSA_PREFIX}${ALSA_RUNTIME_PREFIX}/lib/libasound.so.2.0.0"

# Stage the shared library and its configuration next to the EmuELEC runtime:
# the MV200 vendor rootfs has neither /usr/lib/libasound.so nor /usr/share/alsa,
# and histb-runtime-exec prefers this copy when the system one is absent.
cp -a "${HISTB_ALSA_PREFIX}${ALSA_RUNTIME_PREFIX}/lib/libasound.so"* \
  "${STAGE_ROOT}/opt/emuelec/lib/"
rm -rf -- "${STAGE_ROOT}/opt/emuelec/share/alsa"
mkdir -p "${STAGE_ROOT}/opt/emuelec/share"
cp -a "${HISTB_ALSA_PREFIX}${ALSA_RUNTIME_PREFIX}/share/alsa" \
  "${STAGE_ROOT}/opt/emuelec/share/"

mapfile -t ABI_TARGETS < <(find "${STAGE_ROOT}/opt/emuelec/lib" -maxdepth 1 \
  -type f -name 'libasound.so.2*' -print)
"${SCRIPT_DIR}/checks/check-elf-abi.sh" "${ABI_TARGETS[@]}"

printf 'alsa-lib %s staged under %s/opt/emuelec\n' "${ALSA_VERSION}" "${STAGE_ROOT}"
