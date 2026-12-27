#!/bin/sh

set -eu

if [ -n "${HISTB_EE_ROOT:-}" ]; then
    RUNTIME_ROOT=${HISTB_EE_ROOT}
else
    SCRIPT_DIR=$(dirname "$0")
    RUNTIME_ROOT=$(cd "${SCRIPT_DIR}/.." && pwd)
fi

STORAGE_ROOT=${HISTB_STORAGE_ROOT:-/storage}
STATE_ROOT=${STORAGE_ROOT}/ee
HOME_ROOT=${STATE_ROOT}/config
ES_CONFIG=${HOME_ROOT}/.emulationstation

case "${STORAGE_ROOT}" in
    /|"") echo "refusing unsafe storage root: ${STORAGE_ROOT}" >&2; exit 1 ;;
    /*) ;;
    *) echo "storage root must be absolute: ${STORAGE_ROOT}" >&2; exit 1 ;;
esac
HISTB_STORAGE_ROOT="${STORAGE_ROOT}" \
    /usr/bin/histb-storage-guard --require-marker

mkdir -p "${ES_CONFIG}" "${STATE_ROOT}/logs" "${STATE_ROOT}/diagnostics" \
    "${STORAGE_ROOT}/.config/emuelec/configs" \
    "${STORAGE_ROOT}/.config/emuelec/logs" \
    "${STORAGE_ROOT}/.config/emuelec/scripts" \
    "${STORAGE_ROOT}/.config/emuelec/BGM" \
    "${STORAGE_ROOT}/roms/nes" "${STORAGE_ROOT}/roms/snes" \
    "${STORAGE_ROOT}/roms/gb" "${STORAGE_ROOT}/roms/gba" \
    "${STORAGE_ROOT}/roms/nds" \
    "${STORAGE_ROOT}/roms/megadrive" "${STORAGE_ROOT}/roms/pce" \
    "${STORAGE_ROOT}/roms/psp" \
    "${STORAGE_ROOT}/roms/psx" "${STORAGE_ROOT}/roms/dreamcast" \
    "${STORAGE_ROOT}/roms/naomi" "${STORAGE_ROOT}/roms/atomiswave" \
    "${STORAGE_ROOT}/roms/arcade" \
    "${STORAGE_ROOT}/roms/fbneo" "${STORAGE_ROOT}/roms/mame" \
    "${STORAGE_ROOT}/roms/pgm" "${STORAGE_ROOT}/roms/pgm2" \
    "${STORAGE_ROOT}/roms/bios" \
    "${STORAGE_ROOT}/roms/BGM" "${STORAGE_ROOT}/roms/bezels" \
    "${STORAGE_ROOT}/roms/mplayer" \
    "${STORAGE_ROOT}/savefiles" "${STORAGE_ROOT}/savestates" \
    "${STORAGE_ROOT}/screenshots" "${STORAGE_ROOT}/playlists"
if [ -f "${RUNTIME_ROOT}/lib/libretro/parallel_n64_libretro.so" ]; then
    mkdir -p "${STORAGE_ROOT}/roms/n64"
fi
# Current ES reads /storage/.config/EE_VERSION; older builds use /usr/config
# or batocera-version. Never overwrite a user-owned file or symlink here.
VERSION_SOURCE=${RUNTIME_ROOT}/etc/EE_VERSION
VERSION_DEST=${STORAGE_ROOT}/.config/EE_VERSION
if [ ! -e "${VERSION_DEST}" ] && [ ! -L "${VERSION_DEST}" ] && [ -r "${VERSION_SOURCE}" ]; then
    (set -C; cat "${VERSION_SOURCE}" >"${VERSION_DEST}") || \
        echo "warning: could not seed ${VERSION_DEST}" >&2
fi
SYSTEM_CONF=${STORAGE_ROOT}/.config/emuelec/configs/emuelec.conf
if [ ! -f "${SYSTEM_CONF}" ]; then
    SYSTEM_CONF_TMP=${SYSTEM_CONF}.new.$$
    trap 'rm -f -- "${SYSTEM_CONF_TMP}"' EXIT HUP INT TERM
    {
        printf '%s\n' 'audio.bgmusic=0'
        printf '%s\n' 'kodi.enabled=0'
        printf '%s\n' 'wifi.enabled=0'
        # Dropbear is started by S82dropbear and the login is documented, so the
        # ENABLE SSH switch must read "on" to describe the box as it really is.
        # Without this key SystemConf::get() returns "" and the switch showed
        # "off" while port 22 was open.
        printf '%s\n' 'ee_ssh.enabled=1'
        printf '%s\n' 'ee_samba.enabled=0'
        printf '%s\n' 'system.hostname=emuelec-device'
        printf '%s\n' 'system.language=zh_CN'
        printf '%s\n' 'global.retroachievements=0'
    } >"${SYSTEM_CONF_TMP}"
    chmod 0644 "${SYSTEM_CONF_TMP}"
    mv -f "${SYSTEM_CONF_TMP}" "${SYSTEM_CONF}"
    trap - EXIT HUP INT TERM
fi

# Default new/unconfigured installations to Simplified Chinese. Preserve any
# explicit user language (including English/Traditional Chinese) on upgrades.
if ! grep -q '^system\.language=' "${SYSTEM_CONF}"; then
    printf '\nsystem.language=zh_CN\n' >>"${SYSTEM_CONF}"
fi

# Existing /storage volumes predate ee_ssh.enabled.  Add the missing key once
# instead of forcing the player to toggle the switch twice; a value the player
# already set (including an explicit 0) is never touched, so a board that was
# told to stop SSH stays that way.  Append rather than rewrite the whole file:
# SystemConf owns that file and may be writing to it while the frontend runs,
# so only an atomic, additive edit is safe here.
if [ -f "${SYSTEM_CONF}" ] && ! grep -q '^ee_ssh\.enabled=' "${SYSTEM_CONF}"; then
    SYSTEM_CONF_TMP=${SYSTEM_CONF}.new.$$
    trap 'rm -f -- "${SYSTEM_CONF_TMP}"' EXIT HUP INT TERM
    cat "${SYSTEM_CONF}" >"${SYSTEM_CONF_TMP}"
    # Guarantee a newline before appending, so the key is never glued to the
    # previous line and the file stays parseable.
    [ -z "$(tail -c 1 "${SYSTEM_CONF_TMP}" 2>/dev/null)" ] || printf '\n' >>"${SYSTEM_CONF_TMP}"
    printf '%s\n' 'ee_ssh.enabled=1' >>"${SYSTEM_CONF_TMP}"
    chmod 0644 "${SYSTEM_CONF_TMP}"
    mv -f "${SYSTEM_CONF_TMP}" "${SYSTEM_CONF}"
    trap - EXIT HUP INT TERM
fi


"${RUNTIME_ROOT}/bin/histb-sync-es-systems" \
    "${RUNTIME_ROOT}/etc/emulationstation/es_systems.cfg" \
    "${ES_CONFIG}/es_systems.cfg"
if [ ! -f "${ES_CONFIG}/es_input.cfg" ]; then
    cp "${RUNTIME_ROOT}/etc/emulationstation/es_input.cfg" \
        "${ES_CONFIG}/es_input.cfg"
fi

# EmulationStation ships a five-minute idle screensaver (Settings.cpp:
# ScreenSaverTime = 5*60*1000, ScreenSaverBehavior = dim).  On a TV that reads
# as a dead console: after five minutes the frontend stops drawing and the
# panel goes black until an input event arrives.  Seed a 30 minute timeout so a
# forgotten console stays visible; HISTB_SCREENSAVER_MS overrides it (0 disables
# the screen saver).  The key is only added when it is missing, so a value the
# user picks in the settings menu is never overwritten.
ES_SETTINGS=${ES_CONFIG}/es_settings.cfg
SCREENSAVER_MS=${HISTB_SCREENSAVER_MS:-1800000}
if ! grep -Fq 'name="ScreenSaverTime"' "${ES_SETTINGS}" 2>/dev/null; then
    ES_SETTINGS_TMP=${ES_SETTINGS}.new.$$
    trap 'rm -f -- "${ES_SETTINGS_TMP}"' EXIT HUP INT TERM
    if [ -f "${ES_SETTINGS}" ] && grep -Fq '</config>' "${ES_SETTINGS}"; then
        awk -v line="\t<int name=\"ScreenSaverTime\" value=\"${SCREENSAVER_MS}\" />" '
            !inserted && /<\/config>/ { print line; inserted = 1 }
            { print }
        ' "${ES_SETTINGS}" >"${ES_SETTINGS_TMP}"
    else
        {
            printf '%s\n' '<?xml version="1.0"?>'
            printf '%s\n' '<config>'
            printf '\t<int name="ScreenSaverTime" value="%s" />\n' "${SCREENSAVER_MS}"
            printf '%s\n' '</config>'
        } >"${ES_SETTINGS_TMP}"
    fi
    chmod 0644 "${ES_SETTINGS_TMP}"
    mv -f "${ES_SETTINGS_TMP}" "${ES_SETTINGS}"
    trap - EXIT HUP INT TERM
fi

# EmuELEC's default AudioDevice is the Raspberry Pi mixer "PCM".  The
# Hi3798MV200 AIAO sound card has no such element; it exposes "Master"
# ("Master Playback Volume").  A saved "PCM" makes VolumeControl log
# "Unable to find mixer PCM" and search for an alternative on every start.
# Rewrite that stale value once; any other mixer the player chose is kept.
if [ -f "${ES_SETTINGS}" ] && grep -Fq 'name="AudioDevice" value="PCM"' "${ES_SETTINGS}"; then
    ES_SETTINGS_TMP=${ES_SETTINGS}.new.$$
    trap 'rm -f -- "${ES_SETTINGS_TMP}"' EXIT HUP INT TERM
    awk '
        /name="AudioDevice"/ && /value="PCM"/ {
            sub(/value="PCM"/, "value=\"Master\"")
        }
        { print }
    ' "${ES_SETTINGS}" >"${ES_SETTINGS_TMP}"
    chmod 0644 "${ES_SETTINGS_TMP}"
    mv -f "${ES_SETTINGS_TMP}" "${ES_SETTINGS}"
    trap - EXIT HUP INT TERM
fi

# The AIAO driver resets its software gain to 30 on every module load, and the
# frontend only writes the mixer when the slider moves.  Restore the saved
# "audio.volume" from emuelec.conf once per frontend start so the player's TV
# volume survives a reboot.  A missing/invalid value keeps the driver default.
EMUELEC_CONF=${STORAGE_ROOT}/.config/emuelec/configs/emuelec.conf
if [ -x "${RUNTIME_ROOT}/bin/histb-audio-volume" ] && [ -f "${EMUELEC_CONF}" ]; then
    saved_volume=$(awk -F= '
        $0 !~ /^[#;]/ && $1 == "audio.volume" { sub(/^[^=]*=/, ""); value = $0 }
        END { print value }
    ' "${EMUELEC_CONF}" 2>/dev/null || true)
    case "${saved_volume}" in
        ''|*[!0-9]*) ;;
        *)
            if [ "${saved_volume}" -le 100 ]; then
                ALSA_CONFIG_PATH=${ALSA_CONFIG_PATH:-${RUNTIME_ROOT}/share/alsa/alsa.conf} \
                "${RUNTIME_ROOT}/bin/histb-runtime-exec" "${RUNTIME_ROOT}" \
                    "${RUNTIME_ROOT}/bin/histb-audio-volume" set "${saved_volume}" \
                    >/dev/null 2>&1 || true
            fi
            ;;
    esac
fi

# This EmulationStation revision discovers themes only below its writable
# config directory (or /etc).  Expose every theme shipped in the selected
# built-in/A-B runtime as a managed link there, so rollback also rolls the
# theme back.  Never replace a user-created real directory at the managed path.
THEME_RUNTIME=${RUNTIME_ROOT}/share/emulationstation/themes
THEME_ROOT=${ES_CONFIG}/themes
if [ -d "${THEME_RUNTIME}" ]; then
    mkdir -p "${THEME_ROOT}"
    # Drop managed links whose runtime target disappeared, for example after the
    # bundled theme was renamed.  Real directories are user data and stay put.
    for theme_link in "${THEME_ROOT}"/*; do
        [ -L "${theme_link}" ] || continue
        [ -e "${theme_link}" ] || rm -f -- "${theme_link}"
    done
    for theme_dir in "${THEME_RUNTIME}"/*/; do
        theme_dir=${theme_dir%/}
        [ -f "${theme_dir}/theme.xml" ] || continue
        theme_name=${theme_dir##*/}
        theme_link=${THEME_ROOT}/${theme_name}
        if [ -L "${theme_link}" ]; then
            # Never mv(1) over the managed link: mv dereferences a destination
            # that is a symlink to a directory.  Replace the link in place and
            # never fail the launch if the runtime payload is read-only.
            if [ "$(readlink "${theme_link}")" != "${theme_dir}" ]; then
                if ! { rm -f -- "${theme_link}" && ln -s "${theme_dir}" "${theme_link}"; }; then
                    echo "warning: could not update theme link ${theme_link}" >&2
                fi
            fi
        elif [ ! -e "${theme_link}" ]; then
            if ! ln -s "${theme_dir}" "${theme_link}"; then
                echo "warning: could not create theme link ${theme_link}" >&2
            fi
        fi
    done
fi

# EmulationStation remembers the selected theme in es_settings.cfg.  A fresh
# settings file has no ThemeSet yet, and an upgraded image can still name the
# theme this payload replaced.  When exactly one theme is installed, seed (or
# repair) ThemeSet from it so the frontend never starts with an empty or stale
# theme name.  With several themes installed the user's choice is preserved.
if [ -d "${THEME_ROOT}" ]; then
    AVAILABLE_THEMES=
    AVAILABLE_THEME_COUNT=0
    for theme_dir in "${THEME_ROOT}"/*/; do
        [ -f "${theme_dir}theme.xml" ] || continue
        theme_dir=${theme_dir%/}
        AVAILABLE_THEMES=${theme_dir##*/}
        AVAILABLE_THEME_COUNT=$((AVAILABLE_THEME_COUNT + 1))
    done
    if [ "${AVAILABLE_THEME_COUNT}" -eq 1 ]; then
        CURRENT_THEME=
        if [ -f "${ES_SETTINGS}" ]; then
            CURRENT_THEME=$(sed -n 's/.*name="ThemeSet"[^>]*value="\([^"]*\)".*/\1/p' \
                "${ES_SETTINGS}" | sed -n '1p')
        fi
        if [ "${CURRENT_THEME}" != "${AVAILABLE_THEMES}" ]; then
            ES_SETTINGS_TMP=${ES_SETTINGS}.new.$$
            trap 'rm -f -- "${ES_SETTINGS_TMP}"' EXIT HUP INT TERM
            if [ -f "${ES_SETTINGS}" ] && grep -Fq '</config>' "${ES_SETTINGS}"; then
                awk -v theme="${AVAILABLE_THEMES}" '
                    /name="ThemeSet"/ {
                        if (!written) {
                            printf "\t<string name=\"ThemeSet\" value=\"%s\" />\n", theme
                            written = 1
                        }
                        next
                    }
                    /<\/config>/ && !written {
                        printf "\t<string name=\"ThemeSet\" value=\"%s\" />\n", theme
                        written = 1
                    }
                    { print }
                ' "${ES_SETTINGS}" >"${ES_SETTINGS_TMP}"
            else
                {
                    printf '%s\n' '<?xml version="1.0"?>'
                    printf '%s\n' '<config>'
                    printf '\t<string name="ThemeSet" value="%s" />\n' "${AVAILABLE_THEMES}"
                    printf '%s\n' '</config>'
                } >"${ES_SETTINGS_TMP}"
            fi
            chmod 0644 "${ES_SETTINGS_TMP}"
            mv -f "${ES_SETTINGS_TMP}" "${ES_SETTINGS}"
            trap - EXIT HUP INT TERM
        fi
    fi
fi

# Diagnostics remain available over SSH; never seed test programs into the
# player's game library. Existing user files in the directory are preserved.

export HISTB_EE_ROOT=${RUNTIME_ROOT}
export HISTB_STORAGE_ROOT=${STORAGE_ROOT}
export HOME=${HOME_ROOT}
export XDG_CONFIG_HOME=${HOME_ROOT}/.config
export PATH=${RUNTIME_ROOT}/bin:${PATH}
export LD_LIBRARY_PATH=${RUNTIME_ROOT}/lib${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}
# The MV200 alsa-lib is built with a host prefix, so its compiled-in config
# path does not exist on the target.  Point ALSA at the staged configuration,
# otherwise SDL's alsa backend fails and EmulationStation logs "Audio target
# 'alsa' not available".
if [ -f "${RUNTIME_ROOT}/share/alsa/alsa.conf" ]; then
    export ALSA_CONFIG_PATH=${ALSA_CONFIG_PATH:-${RUNTIME_ROOT}/share/alsa/alsa.conf}
fi
export SDL_VIDEODRIVER=${SDL_VIDEODRIVER:-mali}
export SDL_AUDIODRIVER=${SDL_AUDIODRIVER:-alsa}
export HISTB_LOG_ROOT=${STATE_ROOT}/logs
HISTB_GAMECONTROLLERDB=$(HISTB_EE_ROOT="${RUNTIME_ROOT}" \
    "${RUNTIME_ROOT}/bin/histb-controller-db-select")
export HISTB_GAMECONTROLLERDB
case "${HISTB_GAMECONTROLLERDB}" in
    /media/*|/mnt/*) CONTROLLER_DB_SOURCE=tf ;;
    *) CONTROLLER_DB_SOURCE=builtin ;;
esac
echo "HiSTB controller database source=${CONTROLLER_DB_SOURCE} path=${HISTB_GAMECONTROLLERDB}" >&2

# ES splash is enabled by default; set HISTB_ES_SPLASH=0 (or no/off/false)
# to start EmulationStation with --no-splash.
ES_SPLASH_ARGS=
case "${HISTB_ES_SPLASH:-1}" in
    0|no|off|false|NO|OFF|FALSE) ES_SPLASH_ARGS=--no-splash ;;
esac

cd "${RUNTIME_ROOT}/bin"
# The supervisor is responsible for stopping this frontend, but a supervisor
# killed with SIGKILL cannot run its cleanup trap.  This process would then be
# reparented to init while still holding /dev/fb0 and the board's single ALSA
# PCM, so the next launch sees a second frontend that cannot draw and logs
# "ALSA: Couldn't open audio device: Device or resource busy" - the visible
# symptom is a black screen.  Watch the supervisor from a detached helper and
# stop the frontend as soon as it disappears.
#
# exec below replaces this shell, so $$ is the PID that will become the
# frontend and $PPID is the supervisor.  Both are captured before the exec.
if [ "${HISTB_FRONTEND_WATCHDOG:-1}" != 0 ]; then
    watchdog_supervisor_pid=${PPID}
    watchdog_frontend_pid=$$
    (
        while kill -0 "${watchdog_supervisor_pid}" 2>/dev/null &&
              kill -0 "${watchdog_frontend_pid}" 2>/dev/null; do
            sleep 2
        done
        # Exit quietly when the frontend ended on its own and the supervisor is
        # still supervising: that is the normal quit/restart path.
        kill -0 "${watchdog_frontend_pid}" 2>/dev/null || exit 0
        kill -0 "${watchdog_supervisor_pid}" 2>/dev/null && exit 0
        kill "${watchdog_frontend_pid}" 2>/dev/null || true
        sleep 5
        kill -9 "${watchdog_frontend_pid}" 2>/dev/null || true
    ) &
fi

# ES_SPLASH_ARGS is intentionally unquoted: empty means "no extra argument".
# shellcheck disable=SC2086
exec "${RUNTIME_ROOT}/bin/histb-runtime-exec" "${RUNTIME_ROOT}" \
    "${RUNTIME_ROOT}/bin/emulationstation" \
    --home "${HOME_ROOT}" ${ES_SPLASH_ARGS} --log-path "${STATE_ROOT}/logs" "$@"
