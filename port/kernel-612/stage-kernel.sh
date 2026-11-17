#!/usr/bin/env bash
# Consume the SDK's single kernel/module package; never rebuild an EmuELEC fork.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../env.sh" >/dev/null
[[ "${HISTB_KERNEL_612}" = 1 ]] || exit 0
SDK="${HISTB_KERNEL_612_SDK}"
export HISTB_PLATFORM_WORK="${HISTB_PLATFORM_WORK:-${SDK}/out/hi3798mv200_6.12/platform}"
CANDIDATE="${HISTB_PLATFORM_WORK}/bookworm/kernel-candidate"
# Only consume the package already built once by the SDK dependency.
python3 "${SDK}/scripts/kernel612/build/common-profile.py" check --candidate "${CANDIDATE}"
release="$(cat "${CANDIDATE}/kernel-release.txt")"
[[ "$release" =~ ^6\.12\.0-[0-9]{8}$ ]] || {
  echo "EmuELEC must use the common SDK release with the SDK date suffix" >&2
  exit 1
}
mkdir -p "${HISTB_KERNEL_612_WORK}"
for artifact in hi_kernel.bin uImage Image hi3798mv200-hisielec.dtb; do
  install -m 0644 "${CANDIDATE}/${artifact}" "${HISTB_KERNEL_612_WORK}/${artifact}"
done
cp "${CANDIDATE}/candidate.json" "${HISTB_KERNEL_612_WORK}/kernel-info.json"
printf 'release=%s\nkernel_candidate=%s\nprofile=histb-common-v1\n' "$release" "$CANDIDATE" >"${HISTB_KERNEL_612_WORK}/kernel-info.txt"
echo "PASS: EmuELEC consumes the SDK common kernel and module package"
