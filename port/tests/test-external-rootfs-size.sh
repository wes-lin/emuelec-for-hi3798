#!/usr/bin/env bash
# External-media sizing must never change the fixed eMMC profile.
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
export HISTB_TARGET=mv200 HISTB_KERNEL_SERIES=6.12
check_size() (
  unset HISTB_EXTERNAL_ROOTFS_SIZE_MIB
  export HISTB_IMAGE_OUTPUTS=$1
  if [[ $2 != default ]]; then export HISTB_EXTERNAL_ROOTFS_SIZE_MIB=$2; fi
  source "$ROOT/port/env.sh" >/dev/null
  [[ $HISTB_ROOTFS_SIZE_MIB = "$3" ]]
  [[ $HISTB_ROOTFS_LOGICAL_SIZE = "$(( $3 * 1024 * 1024 ))" ]]
)
check_size 'partitions disk' default 768
check_size disk 640 640
for outputs in partitions rootfs 'partitions disk'; do
  if check_size "$outputs" 640 640 2>/dev/null; then
    echo "FAIL: accepted external size for $outputs" >&2; exit 1
  fi
done
for size in 0 511 16385 bad 0640; do
  if check_size disk "$size" 640 2>/dev/null; then
    echo "FAIL: accepted external size $size" >&2; exit 1
  fi
done
echo 'PASS: external media sizing, unchanged eMMC default and invalid-size rejection'
