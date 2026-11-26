#!/usr/bin/env bash
#
# Off-device contract test for emuelec-utils display handling.
#
# EMUELEC SETTINGS used to offer Amlogic mode names ("1080p60hz", "480cvbs") and
# apply them by writing /sys/class/display/mode.  This SoC has no such node: the
# HiSTB video output driver exposes its own format names through /proc/msp/disp0
# and ignores anything else.  The picker therefore changed a config value and
# left the panel untouched, and a rejected mode was indistinguishable from an
# accepted one.
#
# The driver cannot run here, so a programmable stub reproduces its documented
# behaviour: reads print the state table, writes are commands, and a rejected
# command echoes the help text.  The helper's absolute paths are rewritten in a
# throwaway copy, exactly like test-wifi-backend.sh.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HISTB_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
HELPER="${HISTB_DIR}/runtime/bin/emuelec-utils"

[[ -f "${HELPER}" ]] || { echo "helper is missing: ${HELPER}" >&2; exit 1; }

WORK="$(mktemp -d)"
cleanup() { rm -rf "${WORK}"; }
trap cleanup EXIT

pass() { echo "PASS: $1"; }

STATE="${WORK}/disp-state"
printf '1080P60' >"${STATE}"

# Stub for /proc/msp/disp0.  Mirrors DispGetFmtbyString(): the accepted set is
# fixed, a match stores the upper-case name, anything else prints help text.
cat >"${WORK}/disp0" <<'EOF'
#!/bin/sh
state=${DISP_STUB_STATE:?}
current=$(cat "${state}" 2>/dev/null || echo 1080P60)
if [ "$#" -ge 1 ] && [ "$1" = "read" ]; then
  printf -- '---------Hisilicon DISP 0 State---------\n'
  printf 'Formt/DispMode      :%s/PROGRESSIVE\n' "${current}"
  printf 'RightEyeFirst       :0\n'
  exit 0
fi
case "$*" in
  'fmt '*)
    want=${*#fmt }
    upper=$(printf '%s' "${want}" | tr '[:lower:]' '[:upper:]')
    case "${upper}" in
      1080P60|1080P50|1080P30|1080P24|720P60|720P50|576P50|480P60|PAL|NTSC)
        printf '%s' "${upper}" >"${state}"
        exit 0
        ;;
    esac
    printf 'echo help  > /proc/msp/dispX\n'
    printf 'echo fmt 1080i50/720p50/pal/ntsc/... > /proc/msp/dispX\n'
    exit 0
    ;;
esac
exit 0
EOF
chmod 0755 "${WORK}/disp0"

# Rewrite the driver accesses into the stub.  The helper reads and writes
# /proc/msp/disp0, so both call sites go through one wrapper the test owns.
python3 "${SCRIPT_DIR}/rewrite-display-paths.py" "${HELPER}" "${WORK}/emuelec-utils" "${WORK}/disp0"
chmod 0755 "${WORK}/emuelec-utils"

# Fail loudly if the rewrite did not take: a test that silently exercised the
# real paths would pass for the wrong reason.
if grep -q '/proc/msp/disp0' "${WORK}/emuelec-utils"; then
  echo "the stub rewrite left /proc/msp/disp0 in the helper under test" >&2
  grep -n '/proc/msp/disp0' "${WORK}/emuelec-utils" >&2
  exit 1
fi
grep -q 'fmt ${target}' "${WORK}/emuelec-utils" || {
  echo "the stub rewrite did not wire the write path" >&2
  exit 1
}

export DISP_STUB_STATE="${STATE}"

# ----------------------------------------------------------- resolutions -----
# The driver reports upper case; the accepted command names are lower case.  The
# helper must report what the driver says so the frontend can match it.
out="$("${WORK}/emuelec-utils" resolutions)"
[[ "${out}" = "1080P60," ]] || {
  echo "resolutions output mismatch: '${out}'" >&2
  exit 1
}
pass "resolutions reports the running format from the driver"

# No display backend at all: print nothing rather than inventing a value.
sed 's#-x '"${WORK}"'/disp0#-x '"${WORK}"'/missing-backend#' \
  "${WORK}/emuelec-utils" >"${WORK}/emuelec-utils-nodev"
chmod 0755 "${WORK}/emuelec-utils-nodev"
out="$("${WORK}/emuelec-utils-nodev" resolutions)"
[[ -z "${out}" ]] || { echo "resolutions invented '${out}' without a backend" >&2; exit 1; }
pass "resolutions is silent without a display backend"

# ---------------------------------------------------------------- setres -----
"${WORK}/emuelec-utils" setres 720p50
[[ "$(cat "${STATE}")" = "720P50" ]] || {
  echo "setres did not apply the mode: $(cat "${STATE}")" >&2
  exit 1
}
pass "setres applies an accepted mode"

# The driver echoes its help text on a rejection.  That must be a failure: the
# frontend shows a message box only when the command exits non-zero.
set +e
"${WORK}/emuelec-utils" setres 999p >/dev/null 2>&1
rc=$?
set -e
[[ "${rc}" = 1 ]] || { echo "setres accepted a rejected mode (rc=${rc})" >&2; exit 1; }
pass "setres fails when the driver rejects the mode"

# Malformed input never reaches the driver: it would be echoed into a root-owned
# procfs command word.
set +e
"${WORK}/emuelec-utils" setres 'a b;reboot' >/dev/null 2>&1
rc=$?
set -e
[[ "${rc}" = 2 ]] || { echo "setres accepted a malformed mode (rc=${rc})" >&2; exit 1; }
pass "setres rejects malformed modes before touching the driver"

# A driver that accepts the command but keeps the old mode (mode not supported by
# the attached panel) must not be reported as success either.
cat >"${WORK}/disp0-keep" <<'EOF'
#!/bin/sh
state=${DISP_STUB_STATE:?}
if [ "$1" = "read" ]; then
  printf 'Formt/DispMode      :%s/PROGRESSIVE\n' "$(cat "${state}")"
  exit 0
fi
exit 0
EOF
chmod 0755 "${WORK}/disp0-keep"
sed "s#${WORK}/disp0\"#${WORK}/disp0-keep\"#g" "${WORK}/emuelec-utils" \
  >"${WORK}/emuelec-utils-keep"
chmod 0755 "${WORK}/emuelec-utils-keep"
printf '1080P60' >"${STATE}"
set +e
"${WORK}/emuelec-utils-keep" setres 720p50 >/dev/null 2>&1
rc=$?
set -e
[[ "${rc}" = 1 ]] || { echo "setres reported success while the driver kept the old mode (rc=${rc})" >&2; exit 1; }
pass "setres verifies the read-back, not just the write"

echo "PASS: display mode contract"
