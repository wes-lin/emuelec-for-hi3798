#!/bin/sh
# Run a Ports menu entry.
#
# Every port is a self-contained folder: the menu entry is a small executable
# script that resolves its own directory and starts the engine next to it.  The
# dispatcher therefore only has to run the entry, which keeps ports copyable
# between devices without editing anything on the target.
set -eu

ROM=${1:-}
[ -n "$ROM" ] || { echo 'usage: ports-launch.sh ENTRY' >&2; exit 2; }

[ -f "$ROM" ] || { echo "port entry does not exist: $ROM" >&2; exit 1; }
if [ ! -x "$ROM" ]; then
    echo "port entry is not executable: $ROM" >&2
    echo "fix it with: chmod 755 '$ROM'" >&2
    exit 1
fi

# Keep the framebuffer policy and controller selection outside individual games.
STORAGE_ROOT=${HISTB_STORAGE_ROOT:-/storage}
if command -v flock >/dev/null 2>&1; then
    exec 9>>/var/run/histb-retroarch.lock
    flock -w 10 9 || { echo 'A game session is already running' >&2; exit 3; }
fi
waited=0
while [ -r /proc/asound/card0/pcm0p/sub0/status ] &&
      ! head -1 /proc/asound/card0/pcm0p/sub0/status | grep -q closed; do
    [ "$waited" -lt 8 ] || { echo 'Audio device is busy' >&2; exit 3; }
    sleep 1; waited=$((waited + 1))
done
if [ -x /opt/emuelec/bin/histb-controller-db-select ]; then
    db=$(HISTB_EE_ROOT=/opt/emuelec HISTB_STORAGE_ROOT="$STORAGE_ROOT" \
        /opt/emuelec/bin/histb-controller-db-select 2>/dev/null || true)
    if [ -n "$db" ]; then
        export HISTB_GAMECONTROLLERDB="$db" SDL_GAMECONTROLLERCONFIG_FILE="$db"
    fi
fi
FB_ALPHA=/opt/emuelec/bin/histb-fb-alpha
ALPHA=
if [ -x "$FB_ALPHA" ]; then
    ALPHA=$("$FB_ALPHA" get 2>/dev/null || true)
    if [ -n "$ALPHA" ]; then
        trap '"$FB_ALPHA" restore "$ALPHA" >/dev/null 2>&1 || true' EXIT
        "$FB_ALPHA" opaque >/dev/null 2>&1 || true
    fi
fi
# Retain the parent process so the restore trap runs after the engine exits.
"$ROM"
