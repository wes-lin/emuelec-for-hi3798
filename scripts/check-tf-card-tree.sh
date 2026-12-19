#!/usr/bin/env bash

set -euo pipefail

export LC_ALL=C
TREE="${1:-}"
PROFILE="${2:-armv7}"
usage() {
  echo "usage: $0 PATH-TO-TF-CARD-TREE [legacy-mv100|armv7|aarch64]" >&2
  exit 2
}
case "${PROFILE}" in
  legacy-mv100|armv7) SDK_ABI=armv7 ;;
  aarch64) SDK_ABI=aarch64 ;;
  *) usage ;;
esac
case "${SDK_ABI}" in
  armv7)
    EXPECTED_CLASS='Class:                             ELF32'
    EXPECTED_MACHINE='Machine:                           ARM'
    ;;
  aarch64)
    EXPECTED_CLASS='Class:                             ELF64'
    EXPECTED_MACHINE='Machine:                           AArch64'
    ;;
esac
[[ $# -le 2 && -n "${TREE}" && -d "${TREE}/EmuELEC" ]] || usage
CORE_DIR="${TREE}/EmuELEC/cores"
CONFIG_DIR="${TREE}/EmuELEC/config"
CORE_NAMES=(
  fceumm gambatte gpsp mgba picodrive snes9x2010 mednafen_pce_fast
  pcsx_rearmed fbneo mame2003_plus
)
if [[ "${PROFILE}" != legacy-mv100 ]]; then CORE_NAMES+=(melonds); fi
if [[ "${SDK_ABI}" = aarch64 ]]; then CORE_NAMES+=(flycast_naomi parallel_n64); fi

if find "${TREE}" -type d \( -iname bios -o -iname roms \) -print -quit | grep -q .; then
  echo "TF tree must not contain a BIOS/ROM directory" >&2
  exit 1
fi
if find "${TREE}" -type l -print -quit | grep -q .; then
  echo "TF tree must not contain symbolic links" >&2
  exit 1
fi
[[ -f "${TREE}/MANIFEST.sha256" ]] || { echo "TF tree manifest is missing" >&2; exit 1; }
(
  cd "${TREE}"
  # Compare actual file records, not just counts: counts alone let a repeated
  # record hide an unlisted file. All package paths are relative to the root.
  actual_manifest="$(find . -type f ! -path './MANIFEST.sha256' -print0 | \
    xargs -0r sha256sum | sort)"
  if [[ "${actual_manifest}" != "$(sort MANIFEST.sha256)" ]]; then
    echo "TF tree manifest does not match its files (hashes or inventory)" >&2
    exit 1
  fi
)
package_info="${TREE}/EmuELEC/TF-PACKAGE-INFO.txt"
[[ -f "${package_info}" && "$(sed -n 's/^core_count=//p' "${package_info}")" = "${#CORE_NAMES[@]}" ]] || {
  echo "TF package info must declare exactly ${#CORE_NAMES[@]} cores" >&2
  exit 1
}
if [[ "${PROFILE}" = legacy-mv100 ]]; then
  readme_count=ten
else
  readme_count="${#CORE_NAMES[@]}"
fi
grep -Fq "This package contains ${readme_count} " "${TREE}/README.txt" || {
  echo "TF package README must declare exactly ${#CORE_NAMES[@]} cores" >&2
  exit 1
}

[[ -f "${CORE_DIR}/cores.sha256" ]] || { echo "TF core manifest is missing" >&2; exit 1; }
(
  cd "${CORE_DIR}"
  sha256sum --check --status cores.sha256
)
[[ "$(wc -l <"${CORE_DIR}/cores.sha256" | tr -d '[:space:]')" = "${#CORE_NAMES[@]}" ]] || {
  echo "TF core manifest must contain exactly ${#CORE_NAMES[@]} records" >&2
  exit 1
}
for core in "${CORE_NAMES[@]}"; do
  binary="${CORE_DIR}/${core}_libretro.so"
  [[ -f "${binary}" ]] || { echo "TF core is missing: ${binary}" >&2; exit 1; }
  filename="${core}_libretro.so"
  expected="$(awk -v name="${filename}" '
    ($2 == name || $2 == "*" name) && length($1) == 64 && $1 !~ /[^0-9a-fA-F]/ {
      print tolower($1); count++
    }
    END { if (count != 1) exit 1 }
  ' "${CORE_DIR}/cores.sha256")" || {
    echo "TF core manifest lacks one exact record for ${filename}" >&2
    exit 1
  }
  [[ "$(sha256sum "${binary}" | awk '{print $1}')" = "${expected}" ]]
  header="$(readelf -h "${binary}")"
  grep -Fq "${EXPECTED_CLASS}" <<<"${header}"
  grep -Fq "Data:                              2's complement, little endian" <<<"${header}"
  grep -Fq "${EXPECTED_MACHINE}" <<<"${header}"
  case "${SDK_ABI}" in
    armv7)
      grep -Eq 'Flags:.*(EABI5|Version5 EABI)' <<<"${header}"
      grep -Eq 'Flags:.*soft-float ABI' <<<"${header}"
      if readelf -A "${binary}" | grep -Fq 'Tag_ABI_VFP_args: VFP registers'; then
        echo "TF core uses incompatible hard-float ABI: ${binary}" >&2
        exit 1
      fi
      ;;
    aarch64)
      # AArch64 has a single LP64 ABI; a 32-bit core here means the TF tree
      # came from the MV100 profile and must not boot on an MV200.
      if grep -Fq 'Class:                             ELF32' <<<"${header}"; then
        echo "TF core is 32-bit, expected AArch64: ${binary}" >&2
        exit 1
      fi
      ;;
  esac
  if ! find "${TREE}/EmuELEC/licenses/libretro-cores/${core}" \
      -type f -print -quit | grep -q .; then
    echo "TF core lacks license material: ${core}" >&2
    exit 1
  fi
done
core_count="$(find "${CORE_DIR}" -maxdepth 1 -type f -name '*_libretro.so' | wc -l | tr -d '[:space:]')"
[[ "${core_count}" = "${#CORE_NAMES[@]}" ]] || {
  echo "unexpected TF core count: ${core_count}" >&2
  exit 1
}

[[ -f "${CONFIG_DIR}/gamecontrollerdb.txt" && \
   -f "${CONFIG_DIR}/gamecontrollerdb.sha256" ]] || {
  echo "TF controller database or checksum is missing" >&2
  exit 1
}
(
  cd "${CONFIG_DIR}"
  sha256sum --check --status gamecontrollerdb.sha256
)
awk '
  /^[[:space:]]*($|#)/ { next }
  /^xinput,[^,]+,/ { next }
  {
    comma=index($0, ","); guid=substr($0, 1, comma - 1)
    if (comma > 1 && length(guid) == 32 && guid !~ /[^0-9a-fA-F]/ &&
        substr($0, comma + 1) ~ /^[^,]+,/) {
      mappings++; if (index($0, "platform:Linux") != 0) linux++; next
    }
  }
  { bad=1 }
  END { exit (bad || mappings == 0 || linux == 0) ? 1 : 0 }
' "${CONFIG_DIR}/gamecontrollerdb.txt"

case "${SDK_ABI}" in
  armv7) abi_label='ARMv7 softfp' ;;
  aarch64) abi_label='AArch64 LP64' ;;
esac
printf 'PASS: %s TF tree has %s %s cores, controller DB, complete hashes, and no BIOS/ROM\n' \
  "${PROFILE}" "${#CORE_NAMES[@]}" "${abi_label}"
