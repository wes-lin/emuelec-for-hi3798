#!/usr/bin/env bash
#
# Off-device contract test for the SSH backend.
#
# EmulationStation's "ENABLE SSH" switch used to run `systemctl start|stop sshd`
# plus a /storage/.cache/services marker.  This image boots with busybox init and
# has neither systemd nor an sshd unit, so both calls were silent no-ops: the
# switch only wrote ee_ssh.enabled while Dropbear kept listening on :22.
#
# The switch now calls `histb-ssh enable|disable`, and S82dropbear asks the same
# backend at boot.  The backend talks to absolute device paths (/etc/init.d,
# /var/run, /proc/net/tcp, /storage), so this test rewrites those definitions in
# a throwaway copy and replaces Dropbear with a stub, exactly like
# test-wifi-backend.sh.  It never runs on the device and never touches /storage.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HISTB_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
BACKEND="${HISTB_DIR}/rootfs-overlay/usr/bin/histb-ssh"
INIT="${HISTB_DIR}/rootfs-overlay/etc/init.d/S82dropbear"

[[ -x "${BACKEND}" ]] || { echo "backend is missing: ${BACKEND}" >&2; exit 1; }

WORK="$(mktemp -d)"
cleanup()
{
  for pidfile in "${WORK}"/run/*.pid; do
    [ -s "${pidfile}" ] || continue
    kill "$(cat "${pidfile}")" 2>/dev/null || true
  done
  rm -rf "${WORK}"
}
trap cleanup EXIT

mkdir -p "${WORK}/run" "${WORK}/bin" "${WORK}/ctrl" "${WORK}/tmp" \
  "${WORK}/storage/.config/emuelec/configs"

pass() { echo "PASS: $1"; }

# ---------------------------------------------------------------- stubs -------
# The Dropbear init stub records what the backend asked for and leaves a live
# process behind when starting, so the backend's pid-file probe is exercised for
# real (a stub that only wrote a file would never be "running").
cat >"${WORK}/bin/S82dropbear" <<'EOF'
#!/bin/sh
state=${DROPBEAR_STUB_STATE:?}
tcp=${DROPBEAR_STUB_TCP:?}
pidfile=${DROPBEAR_STUB_PIDFILE:?}
listener() {
  cat >"${tcp}" <<LISTEN
  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode
   0: 00000000:0016 00000000:0000 0A 00000000:00000000 00:00000000 00000000     0        0 12345
LISTEN
}
idle() {
  cat >"${tcp}" <<IDLE
  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode
   0: 0100007F:0035 00000000:0000 0A 00000000:00000000 00:00000000 00000000     0        0 99999
IDLE
}
case "${1:-start}" in
  start)
    printf 'start\n' >>"${state}/calls.log"
    [ -s "${pidfile}" ] && kill -0 "$(cat "${pidfile}")" 2>/dev/null && exit 0
    sleep 600 &
    echo $! >"${pidfile}"
    listener
    ;;
  stop)
    printf 'stop\n' >>"${state}/calls.log"
    idle
    [ -s "${pidfile}" ] || exit 0
    kill "$(cat "${pidfile}")" 2>/dev/null || true
    rm -f "${pidfile}"
    ;;
  *) exit 2 ;;
esac
exit 0
EOF
chmod 0755 "${WORK}/bin/S82dropbear"

# /proc/net/tcp is a fixture: only the Dropbear stub can create the wildcard
# :22 listener, so "running" and "listening" cannot drift apart by accident.
cat >"${WORK}/proc-net-tcp" <<'EOF'
  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode
   0: 0100007F:0035 00000000:0000 0A 00000000:00000000 00:00000000 00000000     0        0 99999
EOF

sed \
  -e "s#^CONFIG_FILE=.*#CONFIG_FILE=${WORK}/storage/.config/emuelec/configs/emuelec.conf#" \
  -e "s#^DEFAULTS=.*#DEFAULTS=${WORK}/etc-default-histb-ssh#" \
  -e "s#^DROPBEAR_CTL=.*#DROPBEAR_CTL=${WORK}/bin/S82dropbear#" \
  -e "s#^PID_FILE=.*#PID_FILE=${WORK}/run/dropbear.pid#" \
  -e "s#^PROC_TCP=.*#PROC_TCP=${WORK}/proc-net-tcp#" \
  -e "s#^LOG_FILE=.*#LOG_FILE=${WORK}/tmp/histb-ssh.log#" \
  "${BACKEND}" >"${WORK}/histb-ssh"
chmod 0755 "${WORK}/histb-ssh"

# The init script must consult the same backend definitions.
sed \
  -e "s#^SSH_BACKEND=.*#SSH_BACKEND=${WORK}/histb-ssh#" \
  -e "s#^DROPBEAR=.*#DROPBEAR=${WORK}/bin/dropbear#" \
  -e "s#^DROPBEARKEY=.*#DROPBEARKEY=${WORK}/bin/dropbearkey#" \
  -e "s#^PID_FILE=.*#PID_FILE=${WORK}/run/dropbear.pid#" \
  -e "s#/etc/default/histb-ssh#${WORK}/etc-default-histb-ssh#g" \
  -e "s#/etc/dropbear#DROPBEAR_DIR_PLACEHOLDER#g" \
  -e "s#/var/run#${WORK}/run#g" \
  -e "s#DROPBEAR_DIR_PLACEHOLDER#${WORK}/etc/dropbear#g" \
  "${INIT}" >"${WORK}/S82dropbear"
chmod 0755 "${WORK}/S82dropbear"

# Dropbear stand-in: keeps running until killed, records the arguments.
cat >"${WORK}/bin/dropbear" <<'EOF'
#!/bin/sh
state=${DROPBEAR_STUB_STATE:?}
printf '%s\n' "$*" >>"${state}/dropbear-args.log"
while [ "$#" -gt 0 ]; do
  case "$1" in
    -P) pidfile=$2; shift 2 ;;
    *) shift ;;
  esac
done
sleep 600 &
[ -n "${pidfile:-}" ] && echo $! >"${pidfile}"
exit 0
EOF
chmod 0755 "${WORK}/bin/dropbear"
# dropbearkey -t rsa -s 2048 -f KEY: the init script chmods the file it writes.
cat >"${WORK}/bin/dropbearkey" <<'EOF'
#!/bin/sh
while [ "$#" -gt 0 ]; do
  case "$1" in
    -f) keyfile=$2; shift 2 ;;
    *) shift ;;
  esac
done
[ -n "${keyfile:-}" ] && printf 'stub host key\n' >"${keyfile}"
exit 0
EOF
chmod 0755 "${WORK}/bin/dropbearkey"

export DROPBEAR_STUB_STATE="${WORK}/state"
# The backend reads its own PID_FILE; the stubs must publish the pid exactly
# there or "running" would never be observed.
export DROPBEAR_STUB_PIDFILE="${WORK}/run/dropbear.pid"
export DROPBEAR_STUB_TCP="${WORK}/proc-net-tcp"
mkdir -p "${DROPBEAR_STUB_STATE}"

conf="${WORK}/storage/.config/emuelec/configs/emuelec.conf"
defaults="${WORK}/etc-default-histb-ssh"

write_defaults() { printf '%s\n' "$@" >"${defaults}"; }
write_defaults 'HISTB_ENABLE_SSH=1' 'HISTB_SSH_BIND_ADDRESS=0.0.0.0' 'HISTB_SSH_ALLOW_PASSWORD=1'

# ------------------------------------------------- status before anything -----
# No key, nothing running: the board policy alone keeps SSH reachable, so boot
# must allow it (this is the pre-change behaviour the login documentation
# promises) while status reports the real, stopped state.
: >"${conf}"
out="$("${WORK}/histb-ssh" status || true)"
grep -qx 'state=disabled' <<<"${out}"
grep -qx 'policy=allowed' <<<"${out}"
pass "status reports a stopped dropbear as disabled"

"${WORK}/histb-ssh" boot
pass "boot allows SSH when ee_ssh.enabled is absent and the board policy allows it"

# ----------------------------------------------------------------- enable -----
"${WORK}/histb-ssh" enable
[[ -s "${WORK}/run/dropbear.pid" ]] || { echo "enable did not start dropbear" >&2; exit 1; }
grep -qx 'start' "${DROPBEAR_STUB_STATE}/calls.log"
out="$("${WORK}/histb-ssh" status)"
grep -qx 'state=enabled' <<<"${out}"
pass "enable starts dropbear and status reports enabled"

# enable must not touch the config: SystemConf owns emuelec.conf.
[[ ! -s "${conf}" ]] || { echo "enable rewrote emuelec.conf" >&2; exit 1; }
pass "enable never writes emuelec.conf"

# A pid file without a listener is the stale state an upgrade leaves behind.
kill "$(cat "${WORK}/run/dropbear.pid")" 2>/dev/null || true
if "${WORK}/histb-ssh" status >/dev/null 2>&1; then
  echo "status claimed enabled without a listening socket" >&2
  exit 1
fi
pass "status is not fooled by a stale pid file"

# ---------------------------------------------------------------- disable -----
"${WORK}/histb-ssh" enable
"${WORK}/histb-ssh" disable
[[ ! -s "${WORK}/run/dropbear.pid" ]] || { echo "disable left the pid file" >&2; exit 1; }
grep -qx 'stop' "${DROPBEAR_STUB_STATE}/calls.log"
out="$("${WORK}/histb-ssh" status || true)"
grep -qx 'state=disabled' <<<"${out}"
pass "disable stops dropbear and clears the pid file"

# ------------------------------------------------------------------- boot -----
printf 'ee_ssh.enabled=1\n' >"${conf}"
"${WORK}/histb-ssh" boot
pass "boot allows SSH when ee_ssh.enabled=1"

printf 'ee_ssh.enabled=0\n' >"${conf}"
if "${WORK}/histb-ssh" boot; then
  echo "boot ignored ee_ssh.enabled=0" >&2
  exit 1
fi
pass "boot refuses SSH when ee_ssh.enabled=0"

# -------------------------------------------------- enable outranks the key ---
# The frontend persists ee_ssh.enabled=1 and then calls enable; SystemConf
# rewrites the same file, so the key on disk may still read 0 (or the file may be
# mid-replace) when the call lands.  The explicit request must win - otherwise
# the switch bounces back to "off" while the config already says "on".
"${WORK}/histb-ssh" disable >/dev/null 2>&1 || true
write_defaults 'HISTB_ENABLE_SSH=1'
printf 'ee_ssh.enabled=0\n' >"${conf}"
"${WORK}/histb-ssh" enable
[[ -s "${WORK}/run/dropbear.pid" ]] || {
  echo "enable refused to start because the saved key still read 0" >&2
  exit 1
}
pass "enable wins over a stale ee_ssh.enabled=0"

# ------------------------------------------------------------- board policy ---
# The board setting must win over the frontend in both directions: a distro
# image that ships HISTB_ENABLE_SSH=0 cannot be reopened from the UI, and an
# explicit HISTB_ENABLE_SSH=1 still honours the player's "off".
printf 'ee_ssh.enabled=1\n' >"${conf}"
write_defaults 'HISTB_ENABLE_SSH=0'
if "${WORK}/histb-ssh" boot; then
  echo "boot ignored HISTB_ENABLE_SSH=0" >&2
  exit 1
fi
"${WORK}/histb-ssh" enable >/dev/null 2>&1 && {
  echo "enable ignored HISTB_ENABLE_SSH=0" >&2
  exit 1
}
out="$("${WORK}/histb-ssh" status || true)"
grep -qx 'policy=blocked' <<<"${out}"
pass "the board policy blocks both boot and enable"

write_defaults 'HISTB_ENABLE_SSH=1'
printf 'ee_ssh.enabled=0\n' >"${conf}"
if "${WORK}/histb-ssh" boot; then
  echo "boot ignored the player's off choice" >&2
  exit 1
fi
pass "the board policy cannot override the player's off choice"

# ------------------------------------------------------------ no backend -----
# EmulationStation probes /usr/bin/histb-ssh before offering the switch, and the
# image audit pins that path.  Guard the failure mode as well: an init script
# without the backend must keep the documented default instead of dropping SSH,
# otherwise a half-upgraded image loses its only remote login.
"${WORK}/histb-ssh" disable >/dev/null 2>&1 || true
sed -e "s#^SSH_BACKEND=.*#SSH_BACKEND=${WORK}/bin/absent-backend#" \
  "${WORK}/S82dropbear" >"${WORK}/S82dropbear-nobackend"
chmod 0755 "${WORK}/S82dropbear-nobackend"
printf 'ee_ssh.enabled=0\n' >"${conf}"
"${WORK}/S82dropbear-nobackend" start >/dev/null
[[ -s "${WORK}/run/dropbear.pid" ]] || {
  echo "init script refused to start SSH just because the backend was missing" >&2
  exit 1
}
pass "a missing backend falls back to the board policy"

echo "PASS: SSH backend contract"
