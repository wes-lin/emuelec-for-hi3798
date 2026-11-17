#!/usr/bin/env bash
#
# Off-device contract test for the WiFi backend.
#
# EmulationStation drives WiFi through four commands and parses their stdout:
#   batocera-wifi list       -> saved networks, one SSID per line
#   batocera-wifi scanlist   -> visible SSIDs, one per line
#   batocera-config wifi enable "SSID" "KEY"   -> exit 0 only on real success
#   batocera-config wifi disable               -> exit 0
# `list`/`scanlist` feed ApiSystem::executeEnumerationScript, so any extra line
# becomes a bogus menu entry; `enable`/`disable` feed ApiSystem::executeScript,
# so a wrong exit status shows "WIFI CONFIGURATION ERROR".
#
# The backend talks to absolute device paths (/usr/sbin/wpa_cli, /sys/class/net,
# /var/run).  This test rewrites those five definitions in a throwaway copy and
# replaces the tools with stubs, so the control flow can be exercised on the
# build host.  It never runs on the device and never touches the real rootfs.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HISTB_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
BACKEND="${HISTB_DIR}/rootfs-overlay/emuelec/scripts/batocera/batocera-wifi"
DISPATCHER="${HISTB_DIR}/rootfs-overlay/emuelec/scripts/batocera/batocera-config"

[[ -x "${BACKEND}" ]] || { echo "backend is missing: ${BACKEND}" >&2; exit 1; }

WORK="$(mktemp -d)"
cleanup()
{
  # Stop the stub supplicant sleepers before removing the tree.
  for pidfile in "${WORK}"/run/*.pid; do
    [ -s "${pidfile}" ] || continue
    kill "$(cat "${pidfile}")" 2>/dev/null || true
  done
  rm -rf "${WORK}"
}
trap cleanup EXIT

mkdir -p "${WORK}/sys/net/wlan0" "${WORK}/bin" "${WORK}/run/wpa_supplicant" \
         "${WORK}/storage/.config/emuelec/configs" "${WORK}/tmp"

# ---------------------------------------------------------------- stubs -------
cat >"${WORK}/bin/wpa_cli" <<'EOF'
#!/bin/sh
# Minimal wpa_cli stub.  State is kept in $WPA_STUB_STATE so successive calls
# inside one backend invocation observe each other.
state="${WPA_STUB_STATE:?}"
# Skip the -i IFACE / -p DIR option pairs; the first remaining word is the
# command, exactly like the real wpa_cli.
cmd=
while [ "$#" -gt 0 ]; do
  case "$1" in
    -i|-p) shift 2 ;;
    -*) shift ;;
    *) cmd=$1; break ;;
  esac
done
case "${cmd}" in
  add_network)
    echo 0
    : >"${state}/networks"
    ;;
  set_network)
    echo "$*" >>"${state}/set_network.log"
    # Remember the SSID so a later list_networks reports it back.
    case "$*" in
      *ssid*) printf '%s\n' "$*" | sed -e 's/.*ssid "//' -e 's/"$//' >"${state}/ssid" ;;
    esac
    ;;
  list_networks)
    [ -f "${state}/networks" ] || exit 0
    printf 'network id / ssid / bssid / flags\n'
    printf '0\t%s\tany\t[CURRENT]\n' "$(cat "${state}/ssid")"
    ;;
  scan_results)
    printf 'bssid / frequency / signal level / flags / ssid\n'
    printf '00:11:22:33:44:55\t2412\t-40\t[WPA2-PSK-CCMP][ESS]\tHomeNet\n'
    printf '66:77:88:99:aa:bb\t2437\t-70\t[ESS]\tCafe Wifi\n'
    printf '66:77:88:99:aa:bb\t2437\t-68\t[ESS]\tCafe Wifi\n'
    printf '00:11:22:33:44:55\t2412\t-40\t[WPA2-PSK-CCMP][ESS]\t\n'
    ;;
  status)
    echo 'wpa_state=COMPLETED'
    ;;
  *) : ;;
esac
exit 0
EOF

cat >"${WORK}/bin/wpa_supplicant" <<'EOF'
#!/bin/sh
# -B -D nl80211 -i IFACE -c CONF -P PIDFILE
pidfile=
iface=
conf=
while [ "$#" -gt 0 ]; do
  case "$1" in
    -i) iface=$2; shift 2 ;;
    -c) conf=$2; shift 2 ;;
    -P) pidfile=$2; shift 2 ;;
    *) shift ;;
  esac
done
# The real daemon creates the control socket named by ctrl_interface in its
# configuration; supplicant_running() checks exactly that path.
ctrl=$(sed -n 's/^ctrl_interface=//p' "${conf}")
mkdir -p "${ctrl}"
python3 - "${ctrl}/${iface}" <<'PY'
import socket, sys
sock = socket.socket(socket.AF_UNIX)
sock.bind(sys.argv[1])
PY
# The daemon must stay alive: supplicant_running() does `kill -0` on the pid
# file, so record a background sleeper and let `disable` terminate it.
sleep 600 &
echo $! >"${pidfile}"
exit 0
EOF

printf '#!/bin/sh\nexit 0\n' >"${WORK}/bin/ifconfig"
# udhcpc must report a lease at once so `enable` does not wait 15 seconds.
printf '#!/bin/sh\nexit 0\n' >"${WORK}/bin/udhcpc"
printf '#!/bin/sh\nexit 0\n' >"${WORK}/bin/ip"
chmod 0755 "${WORK}/bin/"*

# `ip -4 addr show dev wlan0` is what start_dhcp greps for a lease.
cat >"${WORK}/bin/ip" <<'EOF'
#!/bin/sh
echo '2: wlan0    inet 192.168.1.50/24 brd 192.168.1.255 scope global wlan0'
exit 0
EOF
chmod 0755 "${WORK}/bin/ip"

# ------------------------------------------------------- rewritten backend ----
# Rewrite only whole-line assignments and the sysfs prefix, so the logic under
# test stays byte-identical to what ships in the image.
sed \
  -e "s#^STORAGE_ROOT=.*#STORAGE_ROOT=${WORK}/storage#" \
  -e "s#^CTRL_DIR=.*#CTRL_DIR=${WORK}/run/wpa_supplicant#" \
  -e "s#^SUPPLICANT_CONF=.*#SUPPLICANT_CONF=${WORK}/tmp/histb-wpa-supplicant.conf#" \
  -e "s#^SUPPLICANT_PID=.*#SUPPLICANT_PID=${WORK}/run/wpa_supplicant.pid#" \
  -e "s#^DHCP_PID=.*#DHCP_PID=${WORK}/run/udhcpc.wlan.pid#" \
  -e "s#^LOG_FILE=.*#LOG_FILE=${WORK}/tmp/histb-wifi.log#" \
  -e "s#^WPA_SUPPLICANT=.*#WPA_SUPPLICANT=${WORK}/bin/wpa_supplicant#" \
  -e "s#^WPA_CLI=.*#WPA_CLI=${WORK}/bin/wpa_cli#" \
  -e "s#^UDHCPC=.*#UDHCPC=${WORK}/bin/udhcpc#" \
  -e "s#/sys/class/net#${WORK}/sys/net#g" \
  -e "s#^ifconfig #${WORK}/bin/ifconfig #" \
  -e "s#^    ifconfig #    ${WORK}/bin/ifconfig #" \
  -e "s#ip -4 addr show dev#${WORK}/bin/ip -4 addr show dev#" \
  "${BACKEND}" >"${WORK}/batocera-wifi"
chmod 0755 "${WORK}/batocera-wifi"

# batocera-config must resolve batocera-wifi next to itself.
sed -e "s#^SCRIPT_DIR=.*#SCRIPT_DIR=${WORK}#" "${DISPATCHER}" \
  >"${WORK}/batocera-config"
chmod 0755 "${WORK}/batocera-config"

export WPA_STUB_STATE="${WORK}/state"
mkdir -p "${WPA_STUB_STATE}"
export HISTB_WIFI_INTERFACE=wlan0
export PATH="${WORK}/bin:${PATH}"

pass() { echo "PASS: $1"; }

# ------------------------------------------------------------- list (empty) ---
# No supplicant yet: GuiWifi shows its empty state and falls back to a scan, so
# stdout must be completely empty and the exit status must be 0.
out="$("${WORK}/batocera-wifi" list)"
[[ -z "${out}" ]] || { echo "list printed output without a supplicant: '${out}'" >&2; exit 1; }
pass "list is silent before the first association"

# ---------------------------------------------------------------- scanlist ----
out="$("${WORK}/batocera-wifi" scanlist)"
expected=$'HomeNet\nCafe Wifi'
[[ "${out}" = "${expected}" ]] || {
  echo "scanlist output mismatch: '${out}'" >&2
  echo "expected: '${expected}'" >&2
  exit 1
}
pass "scanlist prints one deduplicated SSID per line, no header"

# ----------------------------------------------------------------- enable -----
"${WORK}/batocera-config" wifi enable "HomeNet" "sup3rSecretKey" >/dev/null
[[ "$(${WORK}/bin/wpa_cli -i wlan0 -p "${WORK}/run/wpa_supplicant" status)" = \
   'wpa_state=COMPLETED' ]]
grep -Fq 'ssid "HomeNet"' "${WPA_STUB_STATE}/set_network.log"
grep -Fq 'psk "sup3rSecretKey"' "${WPA_STUB_STATE}/set_network.log"
pass "batocera-config wifi enable configures SSID and PSK"

# The key must never reach the log file.
! grep -Fq 'sup3rSecretKey' "${WORK}/tmp/histb-wifi.log" || {
  echo "the WPA key was written to the WiFi log" >&2
  exit 1
}
pass "the WPA key is never logged"

# ------------------------------------------------------------- list (saved) ---
out="$("${WORK}/batocera-wifi" list)"
[[ "${out}" = "HomeNet" ]] || { echo "list output mismatch: '${out}'" >&2; exit 1; }
pass "list reports the associated network"

# ---------------------------------------------------------------- disable -----
"${WORK}/batocera-config" wifi disable >/dev/null
[[ ! -s "${WORK}/run/wpa_supplicant.pid" ]] || {
  echo "disable left the supplicant pid file behind" >&2
  exit 1
}
[[ ! -e "${WORK}/run/wpa_supplicant/wlan0" ]] || {
  echo "disable left the control socket behind" >&2
  exit 1
}
pass "disable stops the supplicant and clears its socket"

# ------------------------------------------------------------------- boot -----
# boot must honour emuelec.conf, the file SystemConf writes, and do nothing when
# the player left WiFi disabled.
CONFIG="${WORK}/storage/.config/emuelec/configs/emuelec.conf"
printf 'wifi.enabled=0\nwifi.ssid=HomeNet\nwifi.key=sup3rSecretKey\n' >"${CONFIG}"
: >"${WORK}/tmp/histb-wifi.log"
"${WORK}/batocera-wifi" boot
grep -Fq 'wifi disabled in' "${WORK}/tmp/histb-wifi.log" || {
  echo "boot ignored wifi.enabled=0" >&2
  exit 1
}
pass "boot does nothing while wifi.enabled=0"

printf 'wifi.enabled=1\nwifi.ssid=HomeNet\nwifi.key=sup3rSecretKey\n' >"${CONFIG}"
"${WORK}/batocera-wifi" boot
grep -Fq "configuring SSID 'HomeNet'" "${WORK}/tmp/histb-wifi.log" || {
  echo "boot did not connect with the stored credentials" >&2
  exit 1
}
pass "boot connects with the credentials SystemConf stored"

# --------------------------------------------------------------- failures -----
# A missing SSID is a configuration error: the frontend must show the error box
# instead of "WIFI ENABLED", so the exit status has to be non-zero.
if "${WORK}/batocera-wifi" enable "" "" >/dev/null 2>&1; then
  echo "enable accepted an empty SSID" >&2
  exit 1
fi
pass "enable rejects an empty SSID"

# ------------------------------------------------------------- dispatcher -----
if "${WORK}/batocera-config" overscan >/dev/null 2>&1; then
  echo "batocera-config faked success for an unimplemented command" >&2
  exit 1
fi
pass "batocera-config reports unimplemented subcommands"

echo "PASS: WiFi backend honours the EmulationStation command contract"
