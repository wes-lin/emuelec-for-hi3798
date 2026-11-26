#!/usr/bin/env bash
#
# Load a real SWF with the *target* Lightspark build under qemu-user.
#
# The board itself is the only place where the Mali EGL surface can be tested,
# but everything above the GL context (SWF parser, AVM1/AVM2 bootstrap, thread
# startup, XDG path handling) can be exercised on the build host.  This is what
# catches a player that links cleanly and then aborts on the device.
#
# Skips without qemu-aarch64-static so an ordinary `make` never depends on it.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../env.sh
source "${SCRIPT_DIR}/env.sh" >/dev/null

[[ "${HISTB_TARGET}" == mv200 ]] || { echo "Lightspark smoke: skipped for ${HISTB_TARGET}"; exit 0; }

QEMU=
for candidate in qemu-aarch64-static qemu-aarch64; do
  if command -v "${candidate}" >/dev/null 2>&1; then
    QEMU=${candidate}
    break
  fi
done
if [[ -z "${QEMU}" ]]; then
  echo 'Lightspark smoke: skipped (no qemu-aarch64)'
  exit 0
fi

PLAYER="${HISTB_WORK_ROOT}/artifacts/overlay/opt/emuelec/bin/lightspark"
[[ -x "${PLAYER}" ]] || { echo "Lightspark smoke: ${PLAYER} is missing" >&2; exit 1; }

SWF="${HISTB_WORK_ROOT}/cache/sources/lightspark-smoke.swf"
if [[ ! -s "${SWF}" ]]; then
  # Extract one upstream AVM1 regression movie from the pinned archive.  It is
  # part of the Ruffle test corpus, so it exercises the SWF loader without
  # pulling a game (or a copyrighted asset) into the repository.
  ARCHIVE="${HISTB_WORK_ROOT}/cache/sources/lightspark-597425a2b8cd.tar.gz"
  [[ -f "${ARCHIVE}" ]] || { echo "Lightspark smoke: ${ARCHIVE} is missing" >&2; exit 1; }
  tar -xzf "${ARCHIVE}" -C "$(dirname "${SWF}")" --strip-components=7 -O \
    "lightspark-597425a2b8cd79cdeebed0a5f5a4d49cfdee12e6/tests/test-runner/swfs/ruffle/avm1/__framework__/test.swf" \
    >"${SWF}"
fi
[[ -s "${SWF}" ]] || { echo "Lightspark smoke: could not extract a test SWF" >&2; exit 1; }

# A glibc-2.22 sysroot plus the runtime libraries the player links against.
TOOLCHAIN_LIB="${HISTB_TOOLCHAIN_ROOT}/aarch64-gcc51_glibc222-linux-gnu/lib64"
LIBRARY_PATH="${HISTB_WORK_ROOT}/artifacts/overlay/opt/emuelec/lib"
LIBRARY_PATH+=":${TOOLCHAIN_LIB}"
LIBRARY_PATH+=":${HISTB_TARGET_ROOT}/usr/lib64"
export HOME
HOME="$(mktemp -d)"
trap 'rm -rf -- "${HOME}"' EXIT HUP INT TERM

# --disable-rendering keeps the run headless: there is no /dev/fb0 or EGL
# surface off the board.  A successful parse plus a live main loop is the
# signal we want, so the timeout itself is the pass condition.
LOG="${HOME}/lightspark.log"
set +e
timeout 60 "${QEMU}" -L "${HISTB_SYSROOT}" \
  -E "LD_LIBRARY_PATH=${LIBRARY_PATH}" -E "HOME=${HOME}" \
  "${PLAYER}" --disable-rendering -l 4 "${SWF}" >"${LOG}" 2>&1
status=$?
set -e

case "${status}" in
  124) ;;
  0) ;;
  *)
    echo "Lightspark smoke: player exited with ${status}" >&2
    tail -25 "${LOG}" >&2
    exit 1
    ;;
esac
grep -Fq 'End of parsing' "${LOG}" || {
  echo 'Lightspark smoke: the player never finished parsing the SWF' >&2
  tail -25 "${LOG}" >&2
  exit 1
}
if grep -Eq '^(ERROR|FATAL):' "${LOG}"; then
  echo 'Lightspark smoke: the player logged an error while loading a known-good SWF' >&2
  grep -E '^(ERROR|FATAL):' "${LOG}" >&2
  exit 1
fi

echo 'Lightspark smoke: SWF parsed and the player ran to its event loop'
