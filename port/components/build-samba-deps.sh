#!/usr/bin/env bash
# Private, static crypto dependencies: never replace firmware-wide libraries.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${SCRIPT_DIR}/env.sh" >/dev/null
BASE="${HISTB_WORK_ROOT}/build/samba-deps-${HISTB_TARGET}"
PREFIX="${BASE}/prefix"
mkdir -p "${PREFIX}"
export CFLAGS="${HISTB_ARCH_FLAGS} -O2 -fPIC"
export CPPFLAGS="--sysroot=${HISTB_SYSROOT} -I${PREFIX}/include"
export LDFLAGS="--sysroot=${HISTB_SYSROOT} -L${PREFIX}/lib"
export PKG_CONFIG_LIBDIR="${PREFIX}/lib/pkgconfig"
export PKG_CONFIG_PATH=
export PKG_CONFIG='pkg-config --static'
JOBS=${HISTB_JOBS:-6}
unpack() {
    local archive="$1" expected="$2" dest="$3"
    printf '%s  %s\n' "${expected}" "${HISTB_WORK_ROOT}/cache/sources/${archive}" | sha256sum --check --status
    mkdir -p "${BASE}/${dest}"
    tar -xf "${HISTB_WORK_ROOT}/cache/sources/${archive}" -C "${BASE}/${dest}" --strip-components=1
}
unpack gmp-6.3.0.tar.xz a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898 gmp
(
    cd "${BASE}/gmp"
    ./configure --host="${HISTB_HOST_TRIPLET}" --prefix="${PREFIX}" --disable-shared --enable-static --disable-assembly
    make -j"${JOBS}"
    make install
)
unpack nettle-3.10.2.tar.gz fe9ff51cb1f2abb5e65a6b8c10a92da0ab5ab6eaf26e7fc2b675c45f1fb519b5 nettle
(
    cd "${BASE}/nettle"
    ./configure --host="${HISTB_HOST_TRIPLET}" --prefix="${PREFIX}" --disable-shared --enable-static --disable-documentation --disable-assembler
    make -j"${JOBS}"
    make install
)
unpack gnutls-3.8.11.tar.xz 91bd23c4a86ebc6152e81303d20cf6ceaeb97bc8f84266d0faec6e29f17baa20 gnutls
(
    cd "${BASE}/gnutls"
    patch -p1 --batch --fuzz=0 < "${SCRIPT_DIR}/patches/GnuTLS-GCC5-crau.patch"
    ./configure --host="${HISTB_HOST_TRIPLET}" --prefix="${PREFIX}" \
      --disable-shared --enable-static --with-included-libtasn1 \
      --with-included-unistring --without-p11-kit --disable-doc --disable-tools \
      --disable-tests --disable-cxx --disable-nls \
      --disable-libdane --without-tpm --without-tpm2 \
      --without-idn --without-brotli --without-zstd
    make -j"${JOBS}"
    make install
)
