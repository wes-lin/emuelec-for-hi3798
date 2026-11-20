#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$SCRIPT_DIR/env.sh" >/dev/null
[[ "$HISTB_TARGET" == mv200 ]] || exit 0
root=${1:-$HISTB_WORK_ROOT/artifacts/overlay/opt/emuelec}
for file in bin/PPSSPPSDL bin/histb-fb-alpha bin/run-ppsspp.sh etc/ppsspp/ppsspp.ini etc/ppsspp/controls.ini etc/ppsspp/gamecontrollerdb.txt \
    share/ppsspp/assets/ppge_atlas.zim share/ppsspp/assets/lang/zh_CN.ini \
    share/licenses/ppsspp/sources.json share/licenses/ppsspp/BUILD-INFO; do
    [[ -f "$root/$file" ]] || { echo "missing PPSSPP runtime: $root/$file" >&2; exit 1; }
done
[[ ! -L "$root/share/ppsspp" ]] || { echo 'PPSSPP assets must be packaged, not an external symlink' >&2; exit 1; }
"$SCRIPT_DIR/checks/check-elf-abi.sh" "$root/bin/PPSSPPSDL" "$root/bin/histb-fb-alpha"
# FFmpeg is static: require the actual decode implementation, not a configure flag.
grep -aq 'HISTB_PPSSPP_FBDEV' "$root/bin/PPSSPPSDL"
grep -aq 'HISTB_PPSSPP_ASSETS' "$root/bin/PPSSPPSDL"
expected=$(sed -n 's/^binary_sha256=//p' "$root/share/licenses/ppsspp/BUILD-INFO")
[[ "$expected" == "$(sha256sum "$root/bin/PPSSPPSDL" | awk '{print $1}')" ]]
grep -aq 'ff_h264_decoder' "$root/bin/PPSSPPSDL"
echo 'PPSSPP runtime/assets/FFmpeg/ABI gate passed'
