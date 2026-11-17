#!/usr/bin/env bash

set -euo pipefail

if [[ "${HISTB_KERNEL_SERIES:-4.4}" = 6.12 ]]; then
  project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
  exec bash "$project/build.sh" "$@"
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

"${SCRIPT_DIR}/easy-build.sh"

WORK_ROOT="$(readlink -m "${HISTB_WORK_ROOT:-${SCRIPT_DIR}}")"
# The 6.12 series already exec'd into build.sh above, so everything below this
# point is the 4.4/MV100 path only.  A second 6.12 branch here would be dead code.
FLASH_ROOT="${WORK_ROOT}/artifacts/flash"
TF_PACKAGE="${WORK_ROOT}/artifacts/tf-card"
[[ -f "${FLASH_ROOT}/FLASH-INSTRUCTIONS.txt" ]] || {
  echo "full build completed without the gated flash instructions" >&2
  exit 1
}
mapfile -t images < <(find "${FLASH_ROOT}" -maxdepth 1 -type f -name '*-rootfs.img' -print)
[[ "${#images[@]}" = 1 ]] || {
  echo "expected one gated rootfs image, found ${#images[@]}" >&2
  exit 1
}
image="${images[0]}"
[[ -f "${image}.sha256" && -f "${TF_PACKAGE}/MANIFEST.sha256" ]] || {
  echo "flash image or TF package checksum is missing" >&2
  exit 1
}
(
  cd "${FLASH_ROOT}"
  sha256sum --check --status "$(basename "${image}").sha256"
)
(
  cd "${TF_PACKAGE}"
  sha256sum --check --status MANIFEST.sha256
)

printf '\nEverything required for an almost ready-to-play installation is present.\n'
printf '  burnable rootfs image: %s\n' "${image}"
printf '  copy-ready TF directory: %s\n' "${TF_PACKAGE}"
printf '  add your licensed BIOS and ROM files below TF/EmuELEC before use.\n'
