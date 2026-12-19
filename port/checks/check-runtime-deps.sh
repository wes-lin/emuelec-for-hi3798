#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../env.sh
source "${SCRIPT_DIR}/env.sh" >/dev/null

RUNTIME_ROOT="${HISTB_WORK_ROOT}/artifacts/overlay/opt/emuelec"
ROOTBOX="${HISTB_TARGET_ROOT}"
missing=0
checked=0

if [[ ! -d "${RUNTIME_ROOT}" || ! -d "${ROOTBOX}" ]]; then
  echo "runtime overlay or composed rootbox is missing" >&2
  exit 1
fi

resolve_library() {
  local name="$1"
  local directory
  for directory in \
      "${RUNTIME_ROOT}/lib" \
      "${RUNTIME_ROOT}/lib/private" \
      "${ROOTBOX}/lib" \
      "${ROOTBOX}/lib64" \
      "${ROOTBOX}/usr/lib" \
      "${ROOTBOX}/usr/lib64" \
      "${ROOTBOX}/usr/local/lib"; do
    if [[ -e "${directory}/${name}" ]]; then
      return 0
    fi
  done
  return 1
}

elf_roots=("${RUNTIME_ROOT}/bin" "${RUNTIME_ROOT}/lib")
[[ ! -d "${RUNTIME_ROOT}/sbin" ]] || elf_roots+=("${RUNTIME_ROOT}/sbin")
[[ ! -d "${RUNTIME_ROOT}/libexec" ]] || elf_roots+=("${RUNTIME_ROOT}/libexec")
while IFS= read -r elf; do
  if ! "${READELF}" -h "${elf}" >/dev/null 2>&1; then
    continue
  fi
  checked=$((checked + 1))
  while IFS= read -r needed; do
    if ! resolve_library "${needed}"; then
      echo "missing ${needed} required by ${elf}" >&2
      missing=$((missing + 1))
    fi
  done < <("${READELF}" -d "${elf}" 2>/dev/null |
    sed -n 's/.*Shared library: \[\([^]]*\)\].*/\1/p')
done < <(find "${elf_roots[@]}" -type f | sort)

if (( missing != 0 )); then
  echo "runtime dependency closure failed: ${missing} missing entries" >&2
  exit 1
fi

echo "Runtime dependency closure OK for ${checked} ${HISTB_EXPECTED_ELF_MACHINE} ELF files"

# Audio regression gate.  An SDL2 configured without ALSA headers still links
# and still starts, so nothing fails until EmulationStation logs "Audio target
# 'alsa' not available" on the device.  Equally, an alsa-lib built with a host
# --prefix resolves "/cards/aliases.conf" below that host prefix and cannot open
# any PCM.  Both halves are cheap to assert here, before the image is packed.
if [[ "${HISTB_ALSA_BUILD_NEEDED}" = 1 ]]; then
  sdl2_library="$(find "${RUNTIME_ROOT}/lib" -maxdepth 1 \
    -name 'libSDL2-2.0.so.0.*' -type f | head -n1)"
  alsa_library="${RUNTIME_ROOT}/lib/libasound.so.2.0.0"
  if [[ -z "${sdl2_library}" || ! -f "${alsa_library}" ]]; then
    echo "missing staged SDL2 or libasound under ${RUNTIME_ROOT}/lib" >&2
    exit 1
  fi
  grep -aq 'libasound\.so\.2' "${sdl2_library}" || {
    echo "SDL2 was built without the ALSA backend: ${sdl2_library}" >&2
    exit 1
  }
  # Source-path strings (__FILE__) are fine; a build-prefix configuration path
  # is not, because nothing exists there on the device.
  if grep -aq "${HISTB_ALSA_PREFIX}" "${alsa_library}"; then
    echo "libasound resolves its configuration below the build prefix: ${HISTB_ALSA_PREFIX}" >&2
    exit 1
  fi
  if [[ "${HISTB_KERNEL_612}" = 1 ]]; then
    grep -aq 'ALSA_CONFIG_DIR' "${alsa_library}" || {
      echo 'shared libasound lacks relocatable configuration support' >&2; exit 1;
    }
    grep -q 'export ALSA_CONFIG_DIR=' "${RUNTIME_ROOT}/bin/histb-runtime-exec" || {
      echo 'runtime launcher does not select the installed ALSA data directory' >&2; exit 1;
    }
  else
    grep -aq '/opt/emuelec/share/alsa' "${alsa_library}" || {
      echo 'libasound does not point at the runtime ALSA configuration' >&2; exit 1;
    }
  fi
  [[ -f "${RUNTIME_ROOT}/share/alsa/alsa.conf" ]] || {
    echo "missing staged ALSA configuration for ${HISTB_TARGET}" >&2
    exit 1
  }
  echo "Audio backend gate OK: SDL2 alsa driver + ${HISTB_TARGET} alsa configuration"
fi
