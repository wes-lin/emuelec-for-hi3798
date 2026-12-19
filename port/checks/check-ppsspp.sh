#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$SCRIPT_DIR/env.sh" >/dev/null
[[ "$HISTB_TARGET" == mv200 ]] || exit 0
root=${1:-$HISTB_WORK_ROOT/artifacts/overlay/opt/emuelec}
for file in bin/PPSSPPSDL bin/histb-fb-alpha bin/run-ppsspp.sh etc/ppsspp/ppsspp.ini etc/ppsspp/controls.ini \
    etc/ppsspp/UCUS98737_ppsspp.ini etc/ppsspp/gamecontrollerdb.txt \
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
# God of War: Ghost of Sparta runs at its native 30 fps rhythm and skips frames;
# losing them silently drops the game back to an unplayable frame rate.
# The 30 fps flag lives in the shipped upstream compat database, so the check
# has to look there and confirm the entry is active, not commented out.
awk '
  { line = $0; sub(/\r$/, "", line) }
  /^\[GoWFramerateHack30\]/ { section = 1; next }
  section && /^\[/ { section = 0 }
  section && line == "UCUS98737 = true" { found = 1 }
  END { exit found ? 0 : 1 }
' "$root/share/ppsspp/assets/compat.ini" || {
    echo 'PPSSPP assets/compat.ini does not enable the God of War 30 fps flag' >&2
    exit 1
}
[[ ! -e "$root/etc/ppsspp/compat.ini" ]] || {
    echo 'PPSSPP must not need a user-level compat.ini override' >&2
    exit 1
}
grep -qx 'AutoFrameSkip = True' "$root/etc/ppsspp/UCUS98737_ppsspp.ini" || {
    echo 'PPSSPP God of War config lost auto frame skip' >&2
    exit 1
}
grep -qx 'FrameSkip = 1' "$root/etc/ppsspp/UCUS98737_ppsspp.ini" || {
    echo 'PPSSPP God of War config lost frame skipping' >&2
    exit 1
}
echo 'PPSSPP runtime/assets/FFmpeg/ABI gate passed'
echo 'PPSSPP God of War performance gate passed'
