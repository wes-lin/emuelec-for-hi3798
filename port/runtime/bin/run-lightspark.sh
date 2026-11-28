#!/bin/sh
# Standalone Flash (SWF) launcher; EmulationStation resumes when this exits.
#
# Lightspark is an MV200-only component: it needs the AArch64 GLES2 runtime.
# The player draws through the vendor EGL/fbdev EGL surface, so it uses the
# same histb-runtime-exec wrapper (and therefore the same loader, libMali and
# ALSA configuration) as PPSSPP.
set -eu
[ "$#" -ge 1 ] || { echo 'usage: run-lightspark.sh ROM [Lightspark arguments...]' >&2; exit 2; }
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
[ -r "$ROM" ] || { echo "Flash movie unavailable: $ROM" >&2; exit 1; }
[ -x "$RUNTIME_ROOT/bin/lightspark" ] || { echo 'Lightspark is unavailable for this target' >&2; exit 1; }
[ -e "$RUNTIME_ROOT/lib/liblightspark.so.0.10" ] || { echo 'Lightspark runtime library missing' >&2; exit 1; }
# Share RetroArch's single-instance lock: all players use the one ALSA PCM.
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
    [ "$waited" -lt 8 ] || { echo 'Flash audio device is busy; exit the current game first' >&2; exit 3; }
    sleep 1;waited=$((waited+1))
done

# Lightspark resolves its configuration, shared objects (.sol) and cache
# through XDG variables, so keep all of it on the persistent storage partition
# instead of the read-only rootfs.
export HOME=$STORAGE_ROOT/ee/config
export XDG_CONFIG_HOME=$HOME/.config
export XDG_DATA_HOME=$HOME/.local/share
export XDG_CACHE_HOME=$HOME/.cache
mkdir -p "$XDG_CONFIG_HOME/lightspark" "$XDG_DATA_HOME" "$XDG_CACHE_HOME" \
    "$STORAGE_ROOT/savefiles/flash" "$STORAGE_ROOT/savestates/flash" \
    "$STORAGE_ROOT/screenshots/flash"
# Shared objects are Flash's save data; keep them with the other save files so
# they survive a rootfs update together with the rest of /storage.
if [ ! -e "$XDG_DATA_HOME/lightspark" ] && [ ! -L "$XDG_DATA_HOME/lightspark" ]; then
    ln -s "$STORAGE_ROOT/savefiles/flash" "$XDG_DATA_HOME/lightspark"
fi

export SDL_VIDEODRIVER=mali SDL_AUDIODRIVER=alsa
export ALSA_CONFIG_PATH=${ALSA_CONFIG_PATH:-$RUNTIME_ROOT/share/alsa/alsa.conf}
export HISTB_GAMECONTROLLERDB=$(HISTB_EE_ROOT="$RUNTIME_ROOT" HISTB_STORAGE_ROOT="$STORAGE_ROOT" "$RUNTIME_ROOT/bin/histb-controller-db-select")

# Flash content is mouse-and-keyboard: Lightspark only consumes SDL keyboard
# and pointer events.  Pads arrive as game controllers, which the player never
# reads, so point users at the log instead of failing silently.
if [ -n "${HISTB_GAMECONTROLLERDB:-}" ] && [ -z "${HISTB_FLASH_NO_PAD_NOTE:-}" ]; then
    echo 'note: Flash games expect mouse and keyboard; a gamepad is not mapped' >&2
fi

# -fs: the Mali fbdev driver always sizes the window to the panel, so there is
# no mode to choose, only the fullscreen request.
#
# The log level must be passed as two arguments.  Lightspark's hand-written
# option parser compares argv[i] against "--log-level" and then reads argv[i+1];
# a combined "--log-level=3" is not recognised, so it falls through to the
# positional branch, gets taken as the movie name and pushes the player into the
# imgui launcher window, which then dies with "Failed to initialize OpenGL
# loader!" because the Mali fbdev EGL surface has no such loader.
if [ "${HISTB_FLASH_LOWRES:-1}" = 1 ] && command -v fbset >/dev/null 2>&1; then
    flash_fb_device=${HISTB_FLASH_FB_DEVICE:-/dev/fb0}
    if [ -c "$flash_fb_device" ] && [ -w "$flash_fb_device" ]; then
        # HiFB resets the layer on its last close. Keep it open across fbset
        # and SDL/EGL initialization so SDL actually sees the smaller mode.
        exec 8<>"$flash_fb_device"
        flash_fb_geometry=$(fbset -fb "$flash_fb_device" | awk '/geometry/ { print $2, $3, $4, $5, $6; exit }')
        case "$flash_fb_geometry" in
            ''|*[!0-9\ ]*) exec 8>&- ;;
            *)
                read -r flash_fb_width flash_fb_height flash_fb_vwidth flash_fb_vheight flash_fb_bpp <<EOF
$flash_fb_geometry
EOF
                if [ -n "$flash_fb_bpp" ] && [ "$flash_fb_width" -gt 960 ] && [ "$flash_fb_height" -gt 540 ] &&
                   fbset -fb "$flash_fb_device" -g 960 540 960 1080 "$flash_fb_bpp"; then
                    restore_flash_fb() {
                        fbset -fb "$flash_fb_device" -g "$flash_fb_width" "$flash_fb_height" \
                            "$flash_fb_vwidth" "$flash_fb_vheight" "$flash_fb_bpp" || :
                        exec 8>&-
                    }
                    trap restore_flash_fb EXIT
                    "$RUNTIME_ROOT/bin/histb-runtime-exec" "$RUNTIME_ROOT" \
                        "$RUNTIME_ROOT/bin/lightspark" --fullscreen --log-level 1 "$ROM" "$@" &
                    flash_player_pid=$!
                    stop_flash_player() {
                        kill -TERM "$flash_player_pid" 2>/dev/null || :
                        # A busy AVM1 VM can stall shutdown. Keep the parent
                        # alive to restore the mode even if the child needs
                        # forced termination; the watchdog must not hold locks.
                        (sleep 8; kill -KILL "$flash_player_pid" 2>/dev/null || :) 8>&- 9>&- &
                        flash_watchdog_pid=$!
                        wait "$flash_player_pid" 2>/dev/null || :
                        kill "$flash_watchdog_pid" 2>/dev/null || :
                        exit 143
                    }
                    trap stop_flash_player HUP INT TERM
                    set +e
                    wait "$flash_player_pid"
                    flash_status=$?
                    set -e
                    trap - HUP INT TERM
                    exit "$flash_status"
                fi
                exec 8>&-
                ;;
        esac
    fi
fi
exec "$RUNTIME_ROOT/bin/histb-runtime-exec" "$RUNTIME_ROOT" \
    "$RUNTIME_ROOT/bin/lightspark" --fullscreen --log-level 1 "$ROM" "$@"
