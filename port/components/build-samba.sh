#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${SCRIPT_DIR}/env.sh" >/dev/null
if ! perl -MParse::Yapp::Driver -e 'Parse::Yapp::Driver->VERSION(1.05)' 2>/dev/null; then
    echo 'Samba requires host package libparse-yapp-perl (Parse::Yapp::Driver >= 1.05).' >&2
    exit 1
fi
VERSION=4.24.9
SHA256=05e52197edd036546ea0d3d586ab54d9fd3968be441ef4228db9488c5f8c210f
ARCHIVE="${HISTB_WORK_ROOT}/cache/sources/samba-${VERSION}.tar.gz"
BASE="${HISTB_WORK_ROOT}/build/samba-${VERSION}-histb-${HISTB_TARGET}"
PREFIX="${HISTB_WORK_ROOT}/build/samba-deps-${HISTB_TARGET}/prefix"
OVERLAY="${HISTB_WORK_ROOT}/artifacts/overlay"
printf '%s  %s\n' "${SHA256}" "${ARCHIVE}" | sha256sum --check --status
mkdir -p "${BASE}"
if [[ ! -f "${BASE}/wscript" ]]; then
    tar -xzf "${ARCHIVE}" -C "${BASE}" --strip-components=1
fi
if ! grep -Fq 'defined(HAVE_LINUX_IOCTL) && defined(FICLONERANGE)' "${BASE}/lib/replace/replace.c"; then
    patch -d "${BASE}" -p1 --batch --fuzz=0 < "${SCRIPT_DIR}/patches/Samba-Old-Kernel-Headers.patch"
fi
if ! grep -Fq '# HiSTB uses a private static GnuTLS' "${BASE}/wscript_configure_system_gnutls"; then
    patch -d "${BASE}" -p1 --batch --fuzz=0 < "${SCRIPT_DIR}/patches/Samba-Static-GnuTLS.patch"
fi
if [[ ! -f "${PREFIX}/lib/libgnutls.a" ]]; then
    bash "${SCRIPT_DIR}/components/build-samba-deps.sh"
fi
cp "${SCRIPT_DIR}/components/samba-cross-answers.txt" "${BASE}/cross-answers.txt"
case "${HISTB_TARGET}" in
    mv200) machine=aarch64 ;;
    mv100) machine=arm ;;
esac
printf 'Checking uname machine type: "%s"\n' "${machine}" >>"${BASE}/cross-answers.txt"
# Vendor zlib has no .pc file. Headers/libraries remain resolved via env.sh.
cat >"${PREFIX}/lib/pkgconfig/zlib.pc" <<EOF
prefix=/opt/emuelec
Name: zlib
Description: HiSTB vendor zlib
Version: 1.2.11
Libs: -lz
Cflags:
EOF
export CFLAGS="${HISTB_ARCH_FLAGS} -O2 -fPIC -I${PREFIX}/include -I${HISTB_VENDOR_INCLUDE}"
export CPPFLAGS="--sysroot=${HISTB_SYSROOT}"
export LDFLAGS="--sysroot=${HISTB_SYSROOT} -L${PREFIX}/lib -L${HISTB_VENDOR_LIB} -Wl,-rpath-link,${HISTB_VENDOR_LIB} -Wl,--exclude-libs,ALL"
export PKG_CONFIG_LIBDIR="${PREFIX}/lib/pkgconfig" PKG_CONFIG_PATH= WAF_NO_PREFORK=1
export PKG_CONFIG='pkg-config --static'
# This Samba release builds bundled Heimdal generators with the target compiler.
# On a cross host, binfmt/qemu-user must execute those build-time tools.
export QEMU_LD_PREFIX="${HISTB_SYSROOT}"
(
    cd "${BASE}"
    ./configure --prefix=/opt/emuelec --cross-compile \
      --cross-answers=cross-answers.txt --hostcc=gcc \
      --without-ad-dc --without-ads --without-ldap --disable-python \
      --without-pam --without-systemd --without-systemd-userdb --without-json \
      --without-gpgme --without-ldb-lmdb --without-libarchive \
      --without-acl-support --without-regedit --without-winbind \
      --without-quotas --without-utmp --without-fam --without-dmapi \
      --without-cluster-support --without-libunwind --disable-cups \
      --disable-iprint --disable-avahi --disable-glusterfs --disable-cephfs \
      --disable-spotlight --disable-wsp --without-smb1-server --without-gettext \
      --disable-rpath --disable-rpath-install --disable-rpath-private-install --bundled-libraries=ALL \
      --with-shared-modules='!DEFAULT,!FORCED' --without-winexe \
      --disable-warnings-as-errors
    make -j"${HISTB_JOBS:-6}"
    PYTHONHASHSEED=1 WAF_MAKE=1 python3 ./buildtools/bin/waf install \
      --force -j"${HISTB_JOBS:-6}" --destdir="${BASE}/install"
)
PAYLOAD="${BASE}/install/opt/emuelec"
mkdir -p "${OVERLAY}/opt/emuelec/"{sbin,bin,lib/private,libexec/samba,share/licenses/samba}
for program in sbin/smbd sbin/nmbd bin/smbpasswd bin/testparm; do
    "${SCRIPT_DIR}/checks/check-elf-abi.sh" "${PAYLOAD}/${program}"
    install -m 0755 "${PAYLOAD}/${program}" "${OVERLAY}/opt/emuelec/${program}"
    "${STRIP}" "${OVERLAY}/opt/emuelec/${program}"
done
# Stage the transitive closure privately, including public Samba SONAMEs, so
# installing the service cannot alter the frontend's library resolution.
python3 "${SCRIPT_DIR}/components/stage-samba.py" "${PAYLOAD}" "${OVERLAY}/opt/emuelec"
while IFS= read -r -d '' elf; do
    if "${READELF}" -h "${elf}" >/dev/null 2>&1; then
        "${SCRIPT_DIR}/checks/check-elf-abi.sh" "${elf}"
        "${STRIP}" "${elf}"
    fi
done < <(find "${OVERLAY}/opt/emuelec/lib/private" "${OVERLAY}/opt/emuelec/libexec/samba" -type f -print0)
python3 "${SCRIPT_DIR}/checks/check-samba-symbols.py" "${OVERLAY}/opt/emuelec/lib/private"
install -m 0644 "${BASE}/COPYING" "${OVERLAY}/opt/emuelec/share/licenses/samba/COPYING"
for dep in gmp nettle gnutls; do
    depdir="${HISTB_WORK_ROOT}/build/samba-deps-${HISTB_TARGET}/${dep}"
    for license in COPYING COPYING.LESSER COPYINGv2 COPYINGv3 COPYING.LESSERv3 LICENSE; do
        if [[ -f "${depdir}/${license}" ]]; then
            install -m 0644 "${depdir}/${license}" "${OVERLAY}/opt/emuelec/share/licenses/samba/${dep}-${license}"
        fi
    done
done
printf 'samba_version=%s\nsource_sha256=%s\nminimum_protocol=SMB2_02\ndefault_enabled=0\n' \
    "${VERSION}" "${SHA256}" > "${HISTB_WORK_ROOT}/artifacts/samba-build-info.txt"
echo "Samba staged under ${OVERLAY}/opt/emuelec"
