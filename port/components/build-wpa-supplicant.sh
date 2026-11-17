#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../env.sh
source "${SCRIPT_DIR}/env.sh" >/dev/null

# wpa_supplicant is the userspace half of the WiFi stack: the kernel only
# provides cfg80211/mac80211 plus the rtl8xxxu USB driver, so associating,
# scanning and the WPA2 handshake all happen here.
#
# The kernel is built without CONFIG_CFG80211_WEXT (the vendor WEXT shim is
# off), therefore wpa_supplicant's nl80211 driver is the only usable backend and
# libnl3 is a hard requirement.  libnl is linked statically so the image does
# not have to ship an extra shared library whose SONAME could clash with the
# vendor one, and so the runtime dependency closure stays libc-only.
#
# wpa_supplicant 2.10 is the last release whose nl80211 driver still builds
# against the old toolchain without any networking dependencies in libnl
# (libnl-genl is used in preference to libnl-route, which is not disabled).
LIBNL_VERSION=3.2.25
LIBNL_SHA256=8beb7590674957b931de6b7f81c530b85dc7c1ad8fbda015398bc1e8d1ce8ec5
WPA_VERSION=2.10
WPA_SHA256=20df7ae5154b3830355f8ab4269123a87affdea59fe74fe9292a91d0d7e17b2f

SOURCE_CACHE="${HISTB_WORK_ROOT}/cache/sources"
LIBNL_ARCHIVE="${SOURCE_CACHE}/libnl-${LIBNL_VERSION}.tar.gz"
WPA_ARCHIVE="${SOURCE_CACHE}/wpa_supplicant-${WPA_VERSION}.tar.gz"
BUILD_ROOT="${HISTB_WORK_ROOT}/build/wpa-supplicant-${WPA_VERSION}-histb-${HISTB_TARGET}"
LIBNL_PREFIX="${BUILD_ROOT}/libnl-prefix"
OUTPUT_ROOT="${BUILD_ROOT}/output"
REPORT="${HISTB_WORK_ROOT}/artifacts/wpa-supplicant-build-info.txt"
JOBS="${HISTB_JOBS:-8}"

case "${BUILD_ROOT}" in "${HISTB_WORK_ROOT}/build/"*) ;; *)
  echo "unsafe wpa_supplicant build root: ${BUILD_ROOT}" >&2
  exit 1
  ;;
esac

verify_source() {
  local file="$1" expected="$2" label="$3" actual
  [[ -f "${file}" ]] || {
    echo "missing pinned ${label} source archive: ${file}" >&2
    echo "  run scripts/fetch-sources.sh first" >&2
    exit 1
  }
  actual="$(sha256sum "${file}" | awk '{print $1}')"
  [[ "${actual}" = "${expected}" ]] || {
    echo "${label} source checksum mismatch: ${actual} (expected ${expected})" >&2
    exit 1
  }
}

verify_source "${LIBNL_ARCHIVE}" "${LIBNL_SHA256}" libnl
verify_source "${WPA_ARCHIVE}" "${WPA_SHA256}" wpa_supplicant

rm -rf -- "${BUILD_ROOT}"
mkdir -p "${LIBNL_PREFIX}" "${OUTPUT_ROOT}" "$(dirname "${REPORT}")"

echo "[1/3] libnl-${LIBNL_VERSION} (static)"
tar -xzf "${LIBNL_ARCHIVE}" -C "${BUILD_ROOT}"
(
  cd "${BUILD_ROOT}/libnl-${LIBNL_VERSION}"
  # --disable-cli drops the nl-* debugging tools; only the libraries that
  # wpa_supplicant links are kept.  Static only: the shared SONAME
  # libnl-3.so.200 is identical to the vendor one and must not be shipped.
  ./configure \
    --host="${HISTB_HOST_TRIPLET}" \
    --prefix="${LIBNL_PREFIX}" \
    --disable-shared \
    --enable-static \
    --disable-cli \
    --disable-debug \
    CC="${CC}" AR="${AR}" RANLIB="${RANLIB}" \
    CFLAGS="${HISTB_ARCH_FLAGS} -Os -fPIC"
  make -s -j"${JOBS}"
  make -s install
)

for archive in \
    "${LIBNL_PREFIX}/lib/libnl-3.a" \
    "${LIBNL_PREFIX}/lib/libnl-genl-3.a"; do
  [[ -f "${archive}" ]] || {
    echo "libnl static archive is missing: ${archive}" >&2
    exit 1
  }
done

echo "[2/3] wpa_supplicant-${WPA_VERSION}"
tar -xzf "${WPA_ARCHIVE}" -C "${BUILD_ROOT}"
WPA_SRC="${BUILD_ROOT}/wpa_supplicant-${WPA_VERSION}/wpa_supplicant"

# Minimal but complete station configuration:
#   * nl80211 is the only driver backend the 6.12 kernel offers.
#   * IEEE8021X_EAPOL carries the WPA2-PSK four-way handshake.
#   * CONFIG_TLS=internal avoids depending on OpenSSL headers, which the HiSTB
#     sysroot does not ship; only EAP-MD5 is enabled because every TLS-based EAP
#     method would drag in a full TLS stack for a consumer handheld.
#   * WPS/P2P/hostapd/hs20 are deliberately absent; they cost several hundred
#     KiB and this image only needs a client.
cat >"${WPA_SRC}/.config" <<EOF
CONFIG_BACKEND=file
CONFIG_CTRL_IFACE=y
CONFIG_DRIVER_NL80211=y
CONFIG_LIBNL32=y
CONFIG_IEEE8021X_EAPOL=y
CONFIG_EAP_MD5=y
CONFIG_TLS=internal
CONFIG_INTERNAL_LIBTOMMATH=y
CFLAGS += -I${LIBNL_PREFIX}/include/libnl3 ${HISTB_ARCH_FLAGS} -Os
LIBS += -L${LIBNL_PREFIX}/lib
LIBS_p += -L${LIBNL_PREFIX}/lib
LIBS += -lpthread
LIBS_p += -lpthread
EOF

(
  cd "${WPA_SRC}"
  # CONFIG_LIBNL32 is resolved through pkg-config, which must see only the
  # freshly built static prefix.  PKG_CONFIG_LIBDIR replaces the host search
  # path entirely so a host libnl can never be picked up.
  make -s -j"${JOBS}" \
    PKG_CONFIG_PATH="${LIBNL_PREFIX}/lib/pkgconfig" \
    PKG_CONFIG_LIBDIR="${LIBNL_PREFIX}/lib/pkgconfig" \
    wpa_supplicant wpa_cli
)

echo "[3/3] Verify and stage"
for program in wpa_supplicant wpa_cli; do
  install -m 0755 "${WPA_SRC}/${program}" "${OUTPUT_ROOT}/${program}"
  "${STRIP}" -o "${OUTPUT_ROOT}/${program}.stripped" "${OUTPUT_ROOT}/${program}"
  mv -f "${OUTPUT_ROOT}/${program}.stripped" "${OUTPUT_ROOT}/${program}"
  "${SCRIPT_DIR}/checks/check-elf-abi.sh" "${OUTPUT_ROOT}/${program}"
  # A host build path baked into the binary would be dead weight on the device
  # and is the classic sign of an accidental host-toolchain build.
  if strings "${OUTPUT_ROOT}/${program}" | grep -Fq "${BUILD_ROOT}"; then
    echo "${program} still references its build root: ${BUILD_ROOT}" >&2
    exit 1
  fi
  ! "${READELF}" -d "${OUTPUT_ROOT}/${program}" |
    grep -Fq 'Shared library: [libnl'
done

"${READELF}" -d "${OUTPUT_ROOT}/wpa_supplicant" | grep -Fq 'Shared library: [libc.so.6]'
"${READELF}" -d "${OUTPUT_ROOT}/wpa_supplicant" | grep -Fq 'Shared library: [libpthread.so.0]'

supplicant_sha="$(sha256sum "${OUTPUT_ROOT}/wpa_supplicant" | awk '{print $1}')"
cli_sha="$(sha256sum "${OUTPUT_ROOT}/wpa_cli" | awk '{print $1}')"
cat >"${REPORT}.new" <<EOF
wpa_supplicant_version=${WPA_VERSION}
wpa_supplicant_source_sha256=${WPA_SHA256}
libnl_version=${LIBNL_VERSION}
libnl_source_sha256=${LIBNL_SHA256}
libnl_link=static
wpa_supplicant_sha256=${supplicant_sha}
wpa_cli_sha256=${cli_sha}
wpa_supplicant_size=$(stat -c %s "${OUTPUT_ROOT}/wpa_supplicant")
wpa_cli_size=$(stat -c %s "${OUTPUT_ROOT}/wpa_cli")
programs=wpa_supplicant,wpa_cli
drivers=nl80211
abi=${HISTB_ABI_TOKEN}
interpreter=${HISTB_EXPECTED_INTERPRETER}
result=PASS
EOF
mv -f "${REPORT}.new" "${REPORT}"

echo "wpa_supplicant target build: ${OUTPUT_ROOT}/wpa_supplicant (${supplicant_sha})"
echo "wpa_cli target build:        ${OUTPUT_ROOT}/wpa_cli (${cli_sha})"
