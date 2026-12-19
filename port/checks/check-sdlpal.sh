#!/usr/bin/env bash
# Guard the packaged SDLPAL binary: wrong architecture, a host glibc dependency,
# or a missing patch that silently drops controller support would all launch
# but fail on the device.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$SCRIPT_DIR/env.sh" >/dev/null
[[ "$HISTB_TARGET" == mv200 ]] || exit 0
root=${1:-$HISTB_WORK_ROOT/artifacts/overlay/opt/emuelec}
[[ -x "$root/bin/sdlpal" ]] || { echo "missing SDLPAL runtime: $root/bin/sdlpal" >&2; exit 1; }
for file in bin/sdlpal bin/ports-launch.sh share/licenses/sdlpal/LICENSE share/licenses/sdlpal/BUILD-INFO; do
    [[ -f "$root/$file" ]] || { echo "missing SDLPAL runtime file: $root/$file" >&2; exit 1; }
done
"$SCRIPT_DIR/checks/check-elf-abi.sh" "$root/bin/sdlpal"
# The launcher drives both directories through the environment; the strings
# must exist in the binary or saves land in the read-only runtime.
grep -aq 'HISTB_SDLPAL_GAMEPATH' "$root/bin/sdlpal"
grep -aq 'HISTB_SDLPAL_SAVEPATH' "$root/bin/sdlpal"
grep -aq 'HISTB_GAMECONTROLLERDB' "$root/bin/sdlpal"
expected=$(sed -n 's/^binary_sha256=//p' "$root/share/licenses/sdlpal/BUILD-INFO")
[[ "$expected" == "$(sha256sum "$root/bin/sdlpal" | awk '{print $1}')" ]] || {
    echo 'SDLPAL BUILD-INFO hash does not match the staged binary' >&2
    exit 1
}
echo 'SDLPAL ABI, path and controller gate passed'
