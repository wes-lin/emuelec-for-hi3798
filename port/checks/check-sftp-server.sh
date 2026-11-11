#!/usr/bin/env bash
#
# Verify the pinned SFTP subsystem helper that ships in the rootfs overlay.
#
# Dropbear implements SSH login and the "subsystem sftp" request, but it does
# not implement the SFTP protocol itself.  It execs the helper path compiled
# into the binary (2026.94 uses "/usr/libexec/sftp-server").  The EmuELEC
# rootfs never provided that helper, so SSH login worked while every SFTP
# client (MobaXterm, WinSCP, FileZilla) failed on the device with:
#
#   sh: /usr/libexec/sftp-server: not found
#   Connection closed.
#
# The helper is therefore checked in as a pinned prebuilt binary taken from the
# fixed HiSTB SDK Debian rootfs.  Pinning the checksum keeps the overlay from
# silently drifting, and the ABI assertions keep an ELF64 payload out of a
# 32-bit MV100 rootfs.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../env.sh
source "${SCRIPT_DIR}/env.sh" >/dev/null

SFTP_SERVER="${1:-${SCRIPT_DIR}/rootfs-overlay/usr/libexec/sftp-server}"
EXPECTED_SHA256=621e0f8b6aaaedddbbd1e31dd01b2bae551b70af11d508b7fee66a491348f76e
EXPECTED_SIZE=85176
# The helper is copied verbatim from the SDK tree; it must stay AArch64 even
# when this script is run with HISTB_TARGET=mv100.
EXPECTED_ELF_CLASS=ELF64
EXPECTED_ELF_MACHINE=AArch64
EXPECTED_INTERPRETER=/lib/ld-linux-aarch64.so.1

[[ -f "${SFTP_SERVER}" ]] || {
  echo "missing pinned sftp-server: ${SFTP_SERVER}" >&2
  exit 1
}
[[ -x "${SFTP_SERVER}" ]] || {
  echo "sftp-server is not executable: ${SFTP_SERVER}" >&2
  exit 1
}

actual_size="$(stat -c %s "${SFTP_SERVER}")"
[[ "${actual_size}" = "${EXPECTED_SIZE}" ]] || {
  echo "sftp-server size mismatch: got ${actual_size}, expected ${EXPECTED_SIZE}" >&2
  exit 1
}

actual_sha="$(sha256sum "${SFTP_SERVER}" | awk '{print $1}')"
[[ "${actual_sha}" = "${EXPECTED_SHA256}" ]] || {
  echo "sftp-server checksum mismatch: got ${actual_sha}, expected ${EXPECTED_SHA256}" >&2
  echo "re-derive the pin only after re-verifying the helper on a device" >&2
  exit 1
}

header="$(${READELF} -h "${SFTP_SERVER}" 2>/dev/null)" || {
  echo "sftp-server is not an ELF file: ${SFTP_SERVER}" >&2
  exit 1
}
class="$(sed -n 's/^[[:space:]]*Class:[[:space:]]*//p' <<<"${header}")"
machine="$(sed -n 's/^[[:space:]]*Machine:[[:space:]]*//p' <<<"${header}")"
if [[ "${class}" != "${EXPECTED_ELF_CLASS}" || "${machine}" != "${EXPECTED_ELF_MACHINE}" ]]; then
  echo "sftp-server ABI mismatch: got ${class}/${machine}, expected ${EXPECTED_ELF_CLASS}/${EXPECTED_ELF_MACHINE}" >&2
  exit 1
fi

interpreter="$(${READELF} -l "${SFTP_SERVER}" 2>/dev/null |
  sed -n 's/.*Requesting program interpreter: \(.*\)]/\1/p')"
if [[ "${interpreter}" != "${EXPECTED_INTERPRETER}" ]]; then
  echo "sftp-server interpreter mismatch: got ${interpreter:-none}, expected ${EXPECTED_INTERPRETER}" >&2
  exit 1
fi

# The SDK helper needs GLIBC_2.17 only; assert it against the target ceiling so
# a future replacement cannot quietly raise the requirement.
max_glibc="$(${READELF} --version-info "${SFTP_SERVER}" 2>/dev/null |
  grep -oE 'GLIBC_[0-9]+([.][0-9]+)*' | sed 's/^GLIBC_//' | sort -Vu | tail -n 1 || true)"
if [[ -n "${max_glibc}" ]]; then
  highest="$(printf '%s\n%s\n' "${max_glibc}" "${HISTB_MAX_GLIBC}" | sort -V | tail -n 1)"
  if [[ "${highest}" != "${HISTB_MAX_GLIBC}" ]]; then
    echo "sftp-server requires GLIBC_${max_glibc}, target is glibc ${HISTB_MAX_GLIBC}" >&2
    exit 1
  fi
fi

# Reuse the shared ABI gate when the selected profile is the 64-bit one so the
# helper is held to the same interpreter/RPATH rules as our own binaries.
if [[ "${HISTB_TARGET}" = mv200 ]]; then
  "${SCRIPT_DIR}/checks/check-elf-abi.sh" "${SFTP_SERVER}" >/dev/null
fi

echo "[OK] sftp-server: ${class} ${machine}, ${interpreter}${max_glibc:+, GLIBC_${max_glibc}}, sha256 ${actual_sha}"
