#!/bin/sh
# Run a Ports menu entry.
#
# Every port is a self-contained folder: the menu entry is a small executable
# wrapper that resolves its own directory and starts the launcher next to it.
# The dispatcher owns the session guards shared by every port so individual
# game launchers do not have to duplicate them:
#   - one game session at a time (flock on /var/run/histb-retroarch.lock)
#   - wait for the single MV200 playback PCM to be released
#   - select the controller database
#   - force the framebuffer alpha opaque and restore it on exit
set -eu

ROM=${1:-}
[ -n "$ROM" ] || { echo 'usage: ports-launch.sh ENTRY' >&2; exit 2; }
shift

[ -f "$ROM" ] || { echo "port entry does not exist: $ROM" >&2; exit 1; }
if [ ! -x "$ROM" ]; then
    echo "port entry is not executable: $ROM" >&2
    echo "fix it with: chmod 755 '$ROM'" >&2
    exit 1
fi

RUNTIME_ROOT=${HISTB_EE_ROOT:-/opt/emuelec}
STORAGE_ROOT=${HISTB_STORAGE_ROOT:-/storage}
export HISTB_EE_ROOT="$RUNTIME_ROOT" HISTB_STORAGE_ROOT="$STORAGE_ROOT"
# Tell the port launcher that the session guards are already owned here; it
# must skip its own flock/audio/controller/alpha fallback to avoid a second
# flock on the same lock file deadlocking until the timeout.
export HISTB_PORT_DISPATCHER=1

if command -v flock >/dev/null 2>&1; then
    LOCK_FILE=/var/run/histb-retroarch.lock
    LOCK_WAIT=${HISTB_PORT_LOCK_WAIT:-10}
    case "${LOCK_WAIT}" in
        ''|*[!0-9]*) LOCK_WAIT=10 ;;
    esac
    # Append so a losing waiter never truncates the holder's PID.  BusyBox
    # flock has no -w option, so poll the non-blocking form instead.
    if ! exec 9>>"${LOCK_FILE}"; then
        echo "warning: cannot open ${LOCK_FILE}; single-instance guard disabled" >&2
    else
        waited=0
        while ! flock -n 9; do
            if [ "${waited}" -ge "${LOCK_WAIT}" ]; then
                holder=$(cat "${LOCK_FILE}" 2>/dev/null || true)
                echo 'A game session is already running' >&2
                [ -z "${holder}" ] || echo "Active launcher pid: ${holder}." >&2
                exit 3
            fi
            sleep 1
            waited=$((waited + 1))
        done
        printf '%s\n' "$$" >"${LOCK_FILE}" || true
    fi
fi

# Wait for the exclusive MV200 AIAO PCM to be released.
AUDIO_WAIT=${HISTB_PORT_AUDIO_WAIT:-8}
case "${AUDIO_WAIT}" in
    ''|*[!0-9]*) AUDIO_WAIT=8 ;;
esac
waited=0
while [ -r /proc/asound/card0/pcm0p/sub0/status ] &&
      ! head -1 /proc/asound/card0/pcm0p/sub0/status | grep -q closed; do
    [ "$waited" -lt "${AUDIO_WAIT}" ] || { echo 'Audio device is busy' >&2; exit 3; }
    sleep 1; waited=$((waited + 1))
done

if [ -x "$RUNTIME_ROOT/bin/histb-controller-db-select" ]; then
    db=$(HISTB_EE_ROOT="$RUNTIME_ROOT" HISTB_STORAGE_ROOT="$STORAGE_ROOT" \
        "$RUNTIME_ROOT/bin/histb-controller-db-select" 2>/dev/null || true)
    if [ -n "$db" ]; then
        export HISTB_GAMECONTROLLERDB="$db" SDL_GAMECONTROLLERCONFIG_FILE="$db"
    fi
fi

FB_ALPHA=$RUNTIME_ROOT/bin/histb-fb-alpha
ALPHA=
if [ -x "$FB_ALPHA" ]; then
    ALPHA=$("$FB_ALPHA" get 2>/dev/null || true)
    if [ -n "$ALPHA" ]; then
        trap '"$FB_ALPHA" restore "$ALPHA" >/dev/null 2>&1 || true' EXIT
        "$FB_ALPHA" opaque >/dev/null 2>&1 || true
    fi
fi

# Run the entry as a child so the EXIT trap restores the framebuffer alpha once
# the game exits.  Stop signals are forwarded to the child, and we keep waiting
# until it is gone, so EmulationStation never leaves an orphaned game behind.
"$ROM" "$@" &
child=$!
trap 'kill "$child" 2>/dev/null || true' HUP INT TERM
rc=0
wait "$child" || rc=$?
while kill -0 "$child" 2>/dev/null; do
    wait "$child" || rc=$?
done
exit "$rc"
