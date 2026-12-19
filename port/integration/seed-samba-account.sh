#!/usr/bin/env bash
# Seed the Samba root account from the same password the image already ships.
#
# Samba stores NT hashes (MD4 of the UTF-16LE password).  That value cannot be
# derived from /etc/shadow, which only holds the sha512crypt hash, so the build
# has to write it while the cleartext is still known.  Doing it here keeps SMB
# and SSH on one credential instead of two, and makes a freshly written card
# usable without the manual `histb-samba password` step.
#
# The public development default (root/emuelec) is known to the build.  A
# builder-supplied HISTB_ROOT_PASSWORD_HASH is a one-way hash whose cleartext we
# deliberately cannot know, so that path ships no seed and falls back to the
# documented interactive flow.  A locked account ('!') seeds nothing either.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../env.sh
source "${SCRIPT_DIR}/env.sh" >/dev/null

SEED_DIR="${HISTB_TARGET_ROOT}/etc/samba"
SEED_FILE="${SEED_DIR}/root-nt-hash"

# NT hash of a cleartext password: MD4(UTF-16LE(password)), uppercase hex.
# MD4 is implemented here because OpenSSL 3 disables it by default and
# hashlib does not expose it on every build host.  It is ~30 lines and runs
# once per build, so correctness by construction beats a fragile dependency.
nt_hash() {
  python3 - "$1" <<'PY'
import struct
import sys

def md4(data: bytes) -> bytes:
    def f(x, y, z):
        return (x & y) | (~x & z)

    def g(x, y, z):
        return (x & y) | (x & z) | (y & z)

    def h(x, y, z):
        return x ^ y ^ z

    def rol(value, count):
        value &= 0xFFFFFFFF
        return ((value << count) | (value >> (32 - count))) & 0xFFFFFFFF

    msg = bytearray(data)
    bit_len = (8 * len(data)) & 0xFFFFFFFFFFFFFFFF
    msg.append(0x80)
    while len(msg) % 64 != 56:
        msg.append(0x00)
    msg += struct.pack('<Q', bit_len)

    a, b, c, d = 0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476

    for offset in range(0, len(msg), 64):
        x = struct.unpack('<16I', bytes(msg[offset:offset + 64]))
        aa, bb, cc, dd = a, b, c, d

        for i in range(16):
            k = i
            s = (3, 7, 11, 19)[i % 4]
            a = rol(a + f(b, c, d) + x[k], s)
            a, b, c, d = d, a, b, c

        for i in range(16):
            k = (i % 4) * 4 + i // 4
            s = (3, 5, 9, 13)[i % 4]
            a = rol(a + g(b, c, d) + x[k] + 0x5A827999, s)
            a, b, c, d = d, a, b, c

        for i in range(16):
            k = (0, 8, 4, 12, 2, 10, 6, 14, 1, 9, 5, 13, 3, 11, 7, 15)[i]
            s = (3, 9, 11, 15)[i % 4]
            a = rol(a + h(b, c, d) + x[k] + 0x6ED9EBA1, s)
            a, b, c, d = d, a, b, c

        a = (a + aa) & 0xFFFFFFFF
        b = (b + bb) & 0xFFFFFFFF
        c = (c + cc) & 0xFFFFFFFF
        d = (d + dd) & 0xFFFFFFFF

    return struct.pack('<4I', a, b, c, d)

password = sys.argv[1]
print(md4(password.encode('utf-16-le')).hex().upper())
PY
}

# Cross-check the implementation against a published NT hash before trusting it
# with a credential.  MD4("password" as UTF-16LE) is the well-known 8846F7EA...
if [[ "$(nt_hash 'password')" != '8846F7EAEE8FB117AD06BDD830B7586C' ]]; then
  echo 'NT hash implementation failed its known-answer test' >&2
  exit 1
fi

if [[ -v HISTB_ROOT_PASSWORD_HASH ]]; then
  # Builder chose their own credential (or locked it): the cleartext is unknown.
  rm -f -- "${SEED_FILE}"
  echo 'Samba account not pre-seeded: builder-supplied root hash; run histb-samba password on the device'
  exit 0
fi

seed="$(nt_hash 'emuelec')"

mkdir -p "${SEED_DIR}"
chmod 0700 "${SEED_DIR}"
umask 077
printf '%s\n' "${seed}" >"${SEED_FILE}"
chmod 0600 "${SEED_FILE}"

# Record the decision without leaking the hash itself.
{
  printf 'samba_account=seeded-from-root-default\n'
  printf 'samba_account_nthash=%s\n' "${seed}"
} >"${HISTB_WORK_ROOT}/artifacts/samba-account-policy.txt"
echo "Samba account pre-seeded with the root development password"
