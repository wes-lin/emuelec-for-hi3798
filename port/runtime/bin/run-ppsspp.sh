#!/bin/sh
# Standalone PSP launcher; EmulationStation resumes when this process exits.
set -eu
[ "$#" -ge 1 ] || { echo 'usage: run-ppsspp.sh ROM [PPSSPP arguments...]' >&2; exit 2; }
if [ -n "${HISTB_EE_ROOT:-}" ]; then
    RUNTIME_ROOT=$HISTB_EE_ROOT
else
    RUNTIME_ROOT=$(cd "$(dirname "$0")/.." && pwd)
fi
STORAGE_ROOT=${HISTB_STORAGE_ROOT:-/storage}
case "$STORAGE_ROOT" in /*) ;; *) echo 'storage root must be absolute' >&2; exit 2 ;; esac
[ "$STORAGE_ROOT" != / ] || exit 2
ROM=$1;shift
HISTB_STORAGE_ROOT="$STORAGE_ROOT" /usr/bin/histb-storage-guard --require-marker
[ -r "$ROM" ] || { echo "PSP game unavailable: $ROM" >&2; exit 1; }
[ -x "$RUNTIME_ROOT/bin/PPSSPPSDL" ] || { echo 'PPSSPP is unavailable for this target' >&2; exit 1; }
[ -r "$RUNTIME_ROOT/share/ppsspp/assets/ppge_atlas.zim" ] || { echo 'PPSSPP assets missing' >&2; exit 1; }
# Share RetroArch's single-instance lock: both applications use one ALSA PCM.
if command -v flock >/dev/null 2>&1; then
    exec 9>>/var/run/histb-retroarch.lock
    waited=0
    while ! flock -n 9; do
        [ "$waited" -lt 10 ] || { echo 'A game session is already running' >&2; exit 3; }
        sleep 1;waited=$((waited+1))
    done
    printf '%s\n' "$$" >/var/run/histb-retroarch.lock
fi
# Never block indefinitely on the MV200's exclusive PCM.
waited=0
while [ -r /proc/asound/card0/pcm0p/sub0/status ] &&
      ! head -1 /proc/asound/card0/pcm0p/sub0/status | grep -q closed; do
    [ "$waited" -lt 8 ] || { echo 'PSP audio device is busy; exit the current game first' >&2; exit 3; }
    sleep 1;waited=$((waited+1))
done
export HOME=$STORAGE_ROOT/ee/config
export XDG_CONFIG_HOME=$HOME/.config
CONFIG=$XDG_CONFIG_HOME/ppsspp
mkdir -p "$CONFIG/PSP/SYSTEM" "$STORAGE_ROOT/savefiles/psp" \
    "$STORAGE_ROOT/savestates/psp" "$STORAGE_ROOT/screenshots/psp"
# Fresh installs get standard storage paths; preserve existing real directories
# and custom symlinks instead of moving user data during game startup.
for pair in SAVEDATA:savefiles PPSSPP_STATE:savestates SCREENSHOT:screenshots; do
    name=${pair%:*};directory=${pair#*:}
    if [ ! -e "$CONFIG/PSP/$name" ] && [ ! -L "$CONFIG/PSP/$name" ]; then
        ln -s "$STORAGE_ROOT/$directory/psp" "$CONFIG/PSP/$name"
    fi
done
# Seed shipped defaults only when the user has no file yet; never rewrite an
# existing configuration, so hand-tuned settings always win.
for file in ppsspp.ini controls.ini UCUS98737_ppsspp.ini; do
    if [ ! -f "$CONFIG/PSP/SYSTEM/$file" ]; then
        cp "$RUNTIME_ROOT/etc/ppsspp/$file" "$CONFIG/PSP/SYSTEM/$file"
    fi
done
export SDL_VIDEODRIVER=mali SDL_AUDIODRIVER=alsa
export HISTB_PPSSPP_FBDEV=1
export HISTB_PPSSPP_ASSETS=$RUNTIME_ROOT/share/ppsspp/assets
export HISTB_PPSSPP_CONTROLLERDB=$RUNTIME_ROOT/etc/ppsspp/gamecontrollerdb.txt
export ALSA_CONFIG_PATH=$RUNTIME_ROOT/share/alsa/alsa.conf
export HISTB_GAMECONTROLLERDB=$(HISTB_EE_ROOT="$RUNTIME_ROOT" HISTB_STORAGE_ROOT="$STORAGE_ROOT" "$RUNTIME_ROOT/bin/histb-controller-db-select")
export HISTB_PPSSPP_USER_CONTROLLERDB=
case "$HISTB_GAMECONTROLLERDB" in
    ""|"$RUNTIME_ROOT/share/sdl/gamecontrollerdb.txt") ;;
    *) export HISTB_PPSSPP_USER_CONTROLLERDB=$HISTB_GAMECONTROLLERDB ;;
esac
child=
ALPHA=
cleanup() {
    if [ -n "$ALPHA" ]; then
        "$RUNTIME_ROOT/bin/histb-runtime-exec" "$RUNTIME_ROOT" "$RUNTIME_ROOT/bin/histb-fb-alpha" restore "$ALPHA" || true
    fi
}
stop_child() {
    [ -z "$child" ] || { kill "$child" 2>/dev/null || true; wait "$child" 2>/dev/null || true; }
    exit 143
}
ALPHA=$("$RUNTIME_ROOT/bin/histb-runtime-exec" "$RUNTIME_ROOT" "$RUNTIME_ROOT/bin/histb-fb-alpha" get)
trap cleanup EXIT
trap stop_child HUP INT TERM
"$RUNTIME_ROOT/bin/histb-runtime-exec" "$RUNTIME_ROOT" "$RUNTIME_ROOT/bin/histb-fb-alpha" opaque
# Fullscreen is required before SDL creates its fbdev window; ini alone is late.
"$RUNTIME_ROOT/bin/histb-runtime-exec" "$RUNTIME_ROOT" "$RUNTIME_ROOT/bin/PPSSPPSDL" \
    --fullscreen --pause-menu-exit "$ROM" "$@" &
child=$!
status=0;wait "$child" || status=$?
child=
exit "$status"
