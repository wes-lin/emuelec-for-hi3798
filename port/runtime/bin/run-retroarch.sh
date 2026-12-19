#!/bin/sh

set -eu

if [ "$#" -lt 1 ]; then
    echo "usage: $0 [CORE] ROM [retroarch arguments...]" >&2
    exit 2
fi

if [ -n "${HISTB_EE_ROOT:-}" ]; then
    RUNTIME_ROOT=${HISTB_EE_ROOT}
else
    SCRIPT_DIR=$(dirname "$0")
    RUNTIME_ROOT=$(cd "${SCRIPT_DIR}/.." && pwd)
fi

STORAGE_ROOT=${HISTB_STORAGE_ROOT:-/storage}
HOME_ROOT=${STORAGE_ROOT}/ee/config
case "$1" in
    fceumm|gambatte|gpsp|mgba|melonds|picodrive|snes9x2010|mednafen_pce_fast|pcsx_rearmed|fbneo|mame2003_plus|flycast_naomi|parallel_n64)
        [ "$#" -ge 2 ] || {
            echo "ROM argument is missing for core: $1" >&2
            exit 2
        }
        CORE=$1
        ROM=$2
        shift 2
        ;;
    *)
        # Preserve the original one-argument NES launcher interface.
        CORE=fceumm
        ROM=$1
        shift
        ;;
esac

# ---------------------------------------------------------------------------
# Single-instance guard (P0-1)
#
# EmulationStation can hand a second launch request to this script while a
# game is still running (double activation, a stale runcommand job, or an ES
# restart racing the previous session).  The MV200 AIAO PCM is exclusive: a
# second RetroArch opens the same card, the driver rejects the duplicate
# SndOpCreate, and the user is left with a black screen and
# "ALSA write failed (unrecoverable): Input/output error" in the log.
# Serialize launches on an flock(2)-ed lock file.  The kernel drops the lock
# when the holder exits, so a crashed session never leaves a stale lock
# behind and no PID bookkeeping is needed.
if command -v flock >/dev/null 2>&1; then
    LOCK_FILE=/var/run/histb-retroarch.lock
    LOCK_WAIT=${HISTB_RETROARCH_LOCK_WAIT:-10}
    case "${LOCK_WAIT}" in
        ''|*[!0-9]*) LOCK_WAIT=10 ;;
    esac
    # Open in append mode: a losing waiter must not truncate the holder's PID
    # out of the file.  flock() is taken on the inode, so the open mode is
    # irrelevant to the exclusion itself.
    if ! exec 9>>"${LOCK_FILE}"; then
        echo "warning: cannot open ${LOCK_FILE}; single-instance guard disabled" >&2
    else
        # BusyBox flock has no -w option, so wait by polling the non-blocking
        # form: each iteration releases nothing and keeps fd 9 open either way.
        waited=0
        while ! flock -n 9; do
            if [ "${waited}" -ge "${LOCK_WAIT}" ]; then
                holder=$(cat "${LOCK_FILE}" 2>/dev/null || true)
                echo "A game session is already running; refusing to start a second instance." >&2
                if [ -n "${holder}" ]; then
                    echo "Active launcher pid: ${holder}." >&2
                fi
                echo "Wait for the running game to exit before launching another one." >&2
                exit 3
            fi
            sleep 1
            waited=$((waited + 1))
        done
        # We own the lock now, so a truncating write is safe and keeps the file
        # to a single line for the diagnostics above.
        printf '%s\n' "$$" >"${LOCK_FILE}" || true
    fi
fi

# ---------------------------------------------------------------------------
# Audio handover guard (P0-2)
#
# The MV200 AIAO PCM exposes exactly one playback substream, so only a single
# process can own the card at a time.  EmulationStation keeps it open for the
# menu sounds and closes it right before handing a game over to this script,
# which is why a launch from the frontend always finds it free.  Two cases
# still collide with that single substream: an SSH/manual launch while the
# frontend sits in its menus, and a session that left the card open after a
# crash.  In both cases RetroArch's blocking snd_pcm_open() sleeps in
# uninterruptible D-state and the user only sees a black screen.
#
# Wait briefly for a clean handover.  If the card is still owned elsewhere,
# start the game with the null audio driver: it is silent but playable, which
# is far better than a hang that needs a power cycle.
AUDIO_DRIVER=alsa
# Keep Flycast's emulation thread from having to feed the PCM directly.
if [ "${CORE}" = flycast_naomi ]; then
    AUDIO_DRIVER=alsathread
fi
AUDIO_STATUS=/proc/asound/card0/pcm0p/sub0/status
AUDIO_WAIT=${HISTB_AUDIO_WAIT:-8}
case "${AUDIO_WAIT}" in
    ''|*[!0-9]*) AUDIO_WAIT=8 ;;
esac
audio_owned_elsewhere()
{
    # The status node only exists while the PCM is open; it reads "closed"
    # once the last owner released the substream.
    [ -r "${AUDIO_STATUS}" ] || return 1
    head -n 1 "${AUDIO_STATUS}" 2>/dev/null | grep -q 'closed' && return 1
    return 0
}
if audio_owned_elsewhere; then
    waited=0
    while audio_owned_elsewhere; do
        if [ "${waited}" -ge "${AUDIO_WAIT}" ]; then
            echo "warning: the audio card is still owned by another process;" \
                "starting ${CORE} with the null audio driver (no sound)" >&2
            echo "warning: exit the frontend game session or wait for" \
                "/dev/snd/pcmC0D0p to be released to get sound back" >&2
            AUDIO_DRIVER=null
            break
        fi
        sleep 1
        waited=$((waited + 1))
    done
fi

CORE_FILE=${RUNTIME_ROOT}/lib/libretro/${CORE}_libretro.so
CORE_SOURCE=builtin
TF_STATE=/var/run/histb-tf-storage.env
TF_MOUNT=/media/emuelec-tf
if [ -r "${TF_STATE}" ]; then
    state_mount=$(awk -F= '$1 == "mount" { sub(/^[^=]*=/, ""); print; exit }' "${TF_STATE}")
    case "${state_mount}" in /media/*|/mnt/*) TF_MOUNT=${state_mount} ;; esac
fi

case "${STORAGE_ROOT}" in
    /|"") echo "refusing unsafe storage root: ${STORAGE_ROOT}" >&2; exit 1 ;;
    /*) ;;
    *) echo "storage root must be absolute: ${STORAGE_ROOT}" >&2; exit 1 ;;
esac
case "${RUNTIME_ROOT}" in
    /*) ;;
    *) echo "runtime root must be absolute: ${RUNTIME_ROOT}" >&2; exit 1 ;;
esac
HISTB_STORAGE_ROOT="${STORAGE_ROOT}" \
    /usr/bin/histb-storage-guard --require-marker
if [ ! -r "${ROM}" ]; then
    case "${ROM}" in
        "${TF_MOUNT}"/*) echo "TF card game is unavailable. Reinsert the card, rescan storage, and restart EmulationStation: ${ROM}" >&2 ;;
        *) echo "ROM is not readable: ${ROM}" >&2 ;;
    esac
    exit 1
fi
case "${ROM}" in
    "${TF_MOUNT}"/EmuELEC/roms/*) ROM_SOURCE=tf ;;
    *) ROM_SOURCE=internal ;;
esac
if [ -x /usr/bin/histb-tf-core-select ]; then
    if selected_core=$(HISTB_EE_ROOT="${RUNTIME_ROOT}" HISTB_STORAGE_ROOT="${STORAGE_ROOT}" \
        /usr/bin/histb-tf-core-select "${CORE}"); then
        CORE_FILE=${selected_core}
        case "${CORE_FILE}" in
            "${TF_MOUNT}"/*) CORE_SOURCE=direct-tf ;;
            "${STORAGE_ROOT}"/ee/core-cache/*) CORE_SOURCE=tf-cache ;;
        esac
    else
        echo "TF core unavailable or incompatible; using the built-in ${CORE} core" >&2
    fi
fi
# NAOMI audio compatibility selection. Preserve the existing arcade save paths.
# Explicit TF cores retain their validated selection and save behavior.
if [ "${CORE}" = flycast_naomi ] && [ "${CORE_SOURCE}" = builtin ]; then
    case "${ROM}" in
        "${STORAGE_ROOT}"/roms/naomi/*|"${TF_MOUNT}"/EmuELEC/roms/naomi/*|"${STORAGE_ROOT}"/roms/atomiswave/*|"${TF_MOUNT}"/EmuELEC/roms/atomiswave/*)
            CORE_SOURCE=builtin-naomi-audio
            ;;
    esac
fi
# End NAOMI audio compatibility selection.
if [ ! -r "${CORE_FILE}" ]; then
    echo "libretro core is not readable: ${CORE_FILE}" >&2
    exit 1
fi

mkdir -p "${HOME_ROOT}" "${STORAGE_ROOT}/roms/bios" \
    "${STORAGE_ROOT}/savefiles" "${STORAGE_ROOT}/savestates" \
    "${STORAGE_ROOT}/screenshots" "${STORAGE_ROOT}/playlists"

BIOS_ROOT=${STORAGE_ROOT}/roms/bios
if [ "${ROM_SOURCE}" = tf ] && [ -d "${TF_MOUNT}/EmuELEC/bios" ]; then
    BIOS_ROOT=${TF_MOUNT}/EmuELEC/bios
fi
if [ "${CORE_SOURCE}" = builtin-naomi-audio ]; then
    mkdir -p "${STORAGE_ROOT}/savefiles/naomi-audio" "${STORAGE_ROOT}/savestates/naomi-audio"
fi
FLYCAST_DC=false
if [ "${CORE}" = flycast_naomi ]; then
    case "${ROM}" in
        "${STORAGE_ROOT}"/roms/dreamcast/*|"${TF_MOUNT}"/EmuELEC/roms/dreamcast/*)
            FLYCAST_DC=true
            mkdir -p "${STORAGE_ROOT}/savefiles/dreamcast-flycast" "${STORAGE_ROOT}/savestates/dreamcast-flycast"
            ;;
    esac
fi
BASE_CONFIG=${RUNTIME_ROOT}/etc/retroarch.cfg
RUNTIME_CONFIG=${HOME_ROOT}/retroarch-histb-runtime.cfg
CORE_CONFIG_ROOT=${HOME_ROOT}/.config/retroarch/config
if [ ! -f "${BASE_CONFIG}" ] || [ ! -r "${BASE_CONFIG}" ]; then
    echo "RetroArch base config is not readable: ${BASE_CONFIG}" >&2
    exit 1
fi
if [ -d "${RUNTIME_CONFIG}" ]; then
    echo "RetroArch runtime config path is a directory: ${RUNTIME_CONFIG}" >&2
    exit 1
fi
# The pinned parser cannot escape double quotes or newlines in config values.
# ROM filenames are unaffected: they go directly to RetroArch as an argument.
for config_path in "${RUNTIME_ROOT}" "${STORAGE_ROOT}" "${BIOS_ROOT}"; do
    case "${config_path}" in
        *'"'*|*'
'*) echo "path cannot be represented in RetroArch config: ${config_path}" >&2; exit 1 ;;
    esac
done
mkdir -p "${CORE_CONFIG_ROOT}"

# --------------------------------------------------------------- frontend keys --
# EMUELEC SETTINGS writes two keys that only RetroArch can honour.  Before this
# was wired up the switches wrote emuelec.conf and nothing read it, so the UI
# claimed a change the emulator never made.
#
#   ee_audio_device   "auto" or "CARD,DEVICE" mapped to RetroArch's audio_device,
#                     which is an ALSA device name, not a card index pair.
#   global.showFPS    1 sets fps_show = "true".
#
# The config file is owned by SystemConf and may be rewritten while a game
# starts, so every read is tolerant: a missing or malformed value falls back to
# the previous behaviour instead of breaking the launch.
EMUELEC_CONF=${STORAGE_ROOT}/.config/emuelec/configs/emuelec.conf

# conf_get prints one key from emuelec.conf, or nothing when it is absent.
conf_get()
{
    [ -f "${EMUELEC_CONF}" ] || return 0
    awk -F= -v wanted="$1" '
        $0 !~ /^[#;]/ && $1 == wanted {
            sub(/^[^=]*=/, "")
            value=$0
        }
        END { if (value != "") print value }
    ' "${EMUELEC_CONF}" 2>/dev/null || true
}

# The frontend offers card,device index pairs; RetroArch wants an ALSA PCM name.
# "auto" keeps RetroArch's own default device so the existing handover logic
# (which probes card0/pcm0p) still applies.
AUDIO_DEVICE=
audio_setting=$(conf_get ee_audio_device)
case "${audio_setting}" in
    ''|auto) ;;
    *,*)
        audio_card=${audio_setting%%,*}
        audio_pcm=${audio_setting#*,}
        # Both halves must be non-empty digits: "0,0" is valid, ",", "0," and
        # "a,b" are hand-edited garbage. Check empty fields separately.
        case "${audio_card}" in
            ''|*[!0-9]*) ;;
            *)
                case "${audio_pcm}" in
                    ''|*[!0-9]*) ;;
                    *) AUDIO_DEVICE="hw:${audio_card},${audio_pcm}" ;;
                esac
                ;;
        esac
        ;;
esac
# A pinned device only makes sense while the driver handed the card over; when
# the handover failed this run uses the null driver, where any device name is
# ignored but still misleading in the log.
if [ "${AUDIO_DRIVER}" = null ]; then
    AUDIO_DEVICE=
fi

SHOW_FPS=false
if [ "$(conf_get global.showFPS)" = "1" ]; then
    SHOW_FPS=true
fi

# RetroArch replaces --appendconfig when it reloads core, content-directory,
# or game overrides. Put launch defaults in the primary config instead. The
# pinned parser takes the first occurrence of a setting, so include the base
# last; an include also keeps any nested includes relative to the base file.
# Real RetroArch overrides still take precedence over these launch defaults.
write_retroarch_config()
{
    printf 'rgui_config_directory = "%s"\n' "${CORE_CONFIG_ROOT}"
    # Preserve the global options fallback from the previous main config path.
    printf 'core_options_path = "%s/etc/retroarch-core-options.cfg"\n' "${RUNTIME_ROOT}"
    printf 'joypad_autoconfig_dir = "%s/share/retroarch/autoconfig"\n' "${RUNTIME_ROOT}"
    printf 'libretro_directory = "%s/lib/libretro"\n' "${RUNTIME_ROOT}"
    printf 'libretro_info_path = "%s/share/libretro/info"\n' "${RUNTIME_ROOT}"
    printf 'system_directory = "%s"\n' "${BIOS_ROOT}"
    if [ "${CORE_SOURCE}" = builtin-naomi-audio ]; then
        printf 'savefile_directory = "%s/savefiles/naomi-audio"\n' "${STORAGE_ROOT}"
        printf 'savestate_directory = "%s/savestates/naomi-audio"\n' "${STORAGE_ROOT}"
    elif [ "${FLYCAST_DC:-false}" = true ]; then
        printf 'savefile_directory = "%s/savefiles/dreamcast-flycast"\n' "${STORAGE_ROOT}"
        printf 'savestate_directory = "%s/savestates/dreamcast-flycast"\n' "${STORAGE_ROOT}"
    else
        printf 'savefile_directory = "%s/savefiles"\n' "${STORAGE_ROOT}"
        printf 'savestate_directory = "%s/savestates"\n' "${STORAGE_ROOT}"
    fi
    printf 'screenshot_directory = "%s/screenshots"\n' "${STORAGE_ROOT}"
    printf 'playlist_directory = "%s/playlists"\n' "${STORAGE_ROOT}"
    printf 'content_history_path = "%s/playlists/content_history.lpl"\n' "${STORAGE_ROOT}"
    printf 'content_music_history_path = "%s/playlists/content_music_history.lpl"\n' "${STORAGE_ROOT}"
    printf 'content_video_history_path = "%s/playlists/content_video_history.lpl"\n' "${STORAGE_ROOT}"
    printf 'content_image_history_path = "%s/playlists/content_image_history.lpl"\n' "${STORAGE_ROOT}"
    printf 'content_favorites_path = "%s/playlists/content_favorites.lpl"\n' "${STORAGE_ROOT}"
    printf 'audio_driver = "%s"\n' "${AUDIO_DRIVER}"
    [ -z "${AUDIO_DEVICE}" ] || printf 'audio_device = "%s"\n' "${AUDIO_DEVICE}"
    printf 'fps_show = "%s"\n' "${SHOW_FPS}"
    printf '#include "%s"\n' "${BASE_CONFIG}"
}

# Keep the published config intact if generation fails. Stage in the same
# directory so the final rename is atomic, even when /storage is a mount.
(
    config_temp=$(mktemp "${RUNTIME_CONFIG}.XXXXXX")
    trap 'rm -f "${config_temp}"' EXIT
    trap 'exit 1' HUP INT TERM
    write_retroarch_config >"${config_temp}"
    mv -f "${config_temp}" "${RUNTIME_CONFIG}"
)

# Seed per-core RetroArch defaults on first use.  /storage is user data that
# survives upgrades, so only missing files are copied and user edits win.
# melonDS has no usable GL renderer on the MV200 GPU (Mali-450 is GLES 2.0
# while the core's GL path needs GL 3.1/GLES 3.0), so it runs the software
# renderer; the threaded software renderer plus RetroArch threaded video keeps
# the tested DS title at full speed (~57-61 fps, 0 dropped frames over 30 s).
CORE_CONFIG_NAME=
case "${CORE}" in
    melonds) CORE_CONFIG_NAME=melonDS ;;
    flycast_naomi) CORE_CONFIG_NAME=Flycast ;;
    parallel_n64) CORE_CONFIG_NAME='ParaLLEl N64' ;;
esac
if [ -n "${CORE_CONFIG_NAME}" ]; then
    CORE_DEFAULTS=${RUNTIME_ROOT}/etc/retroarch-core-defaults/${CORE_CONFIG_NAME}
    CORE_CONFIG_DIR=${CORE_CONFIG_ROOT}/${CORE_CONFIG_NAME}
    if [ -d "${CORE_DEFAULTS}" ]; then
        mkdir -p "${CORE_CONFIG_DIR}"
        for defaults_file in "${CORE_DEFAULTS}"/*; do
            [ -f "${defaults_file}" ] || continue
            defaults_dest=${CORE_CONFIG_DIR}/$(basename "${defaults_file}")
            [ -e "${defaults_dest}" ] || cp -f "${defaults_file}" "${defaults_dest}"
        done
    fi
fi

export HISTB_EE_ROOT=${RUNTIME_ROOT}
export HISTB_STORAGE_ROOT=${STORAGE_ROOT}
export HOME=${HOME_ROOT}
export XDG_CONFIG_HOME=${HOME_ROOT}/.config
export LD_LIBRARY_PATH=${RUNTIME_ROOT}/lib${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}
# Keep ALSA pointed at the staged configuration; the MV200 alsa-lib was built
# with a host prefix and cannot find its own alsa.conf on the target.
if [ -f "${RUNTIME_ROOT}/share/alsa/alsa.conf" ]; then
    export ALSA_CONFIG_PATH=${ALSA_CONFIG_PATH:-${RUNTIME_ROOT}/share/alsa/alsa.conf}
fi
export SDL_VIDEODRIVER=${SDL_VIDEODRIVER:-mali}
export SDL_AUDIODRIVER=${SDL_AUDIODRIVER:-alsa}
export HISTB_LOG_ROOT=${STORAGE_ROOT}/ee/logs
HISTB_GAMECONTROLLERDB=$(HISTB_EE_ROOT="${RUNTIME_ROOT}" \
    "${RUNTIME_ROOT}/bin/histb-controller-db-select")
export HISTB_GAMECONTROLLERDB

echo "HiSTB launch ROM source=${ROM_SOURCE} path=${ROM}" >&2
echo "HiSTB launch core source=${CORE_SOURCE} path=${CORE_FILE}" >&2
echo "HiSTB launch BIOS path=${BIOS_ROOT}" >&2
echo "HiSTB controller database path=${HISTB_GAMECONTROLLERDB}" >&2

"${RUNTIME_ROOT}/bin/histb-runtime-exec" "${RUNTIME_ROOT}" \
    "${RUNTIME_ROOT}/bin/retroarch" \
    --config "${RUNTIME_CONFIG}" \
    -L "${CORE_FILE}" \
    "$ROM" "$@" &
retroarch_pid=$!
trap 'kill "${retroarch_pid}" 2>/dev/null || true' HUP INT TERM
set +e
wait "${retroarch_pid}"
status=$?
set -e
trap - HUP INT TERM
if [ "${ROM_SOURCE}" = tf ] && ! mountpoint -q "${TF_MOUNT}"; then
    echo "TF card was removed while the game was running. The internal system is intact; reinsert the card and restart EmulationStation." >&2
fi
exit "${status}"
