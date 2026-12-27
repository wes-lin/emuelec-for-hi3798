#!/usr/bin/env bash

set -euo pipefail

if [[ "$#" -ne 1 ]]; then
  echo "usage: $0 RELEASE.tar.gz" >&2
  exit 2
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../env.sh
source "${SCRIPT_DIR}/env.sh" >/dev/null
# shellcheck source=../images/rootfs-image-lib.sh
source "${SCRIPT_DIR}/images/rootfs-image-lib.sh"
histb_prepare_sparse_tools

ARCHIVE="$(readlink -m "$1")"
ROOTFS_LOGICAL_SIZE="${HISTB_ROOTFS_LOGICAL_SIZE}"
SPARSE_IMAGE="${HISTB_ROOTFS_IMAGE}"
AUDIT_ROOT="${HISTB_WORK_ROOT}/build/rootfs-image-audit"
RAW_IMAGE="${AUDIT_ROOT}/rootfs.raw.ext4"
IMAGE_DUMP_ROOT="${AUDIT_ROOT}/image"
PACKAGE_DUMP_ROOT="${AUDIT_ROOT}/package"
REPORT="${HISTB_WORK_ROOT}/artifacts/rootfs-image-audit.txt"
RELEASE_ID="$(basename "${ARCHIVE}" .tar.gz)"
MIN_ROOTFS_FREE_BYTES="${HISTB_ROOTFS_MIN_FREE_BYTES}"
ROOT_STORAGE_MARKER="${HISTB_STORAGE_MARKER}"
integration_files_verified=0
CORE_NAMES=(
  fceumm gambatte gpsp mgba melonds picodrive snes9x2010 mednafen_pce_fast
  pcsx_rearmed fbneo mame2003_plus
)
if [[ "${HISTB_TARGET}" == mv200 ]]; then CORE_NAMES+=(flycast_naomi parallel_n64); fi

case "${AUDIT_ROOT}" in "${HISTB_WORK_ROOT}/build/"*) ;; *)
  echo "unsafe rootfs audit directory: ${AUDIT_ROOT}" >&2
  exit 1
  ;;
esac
[[ -f "${ARCHIVE}" && -f "${ARCHIVE}.sha256" ]] || {
  echo "release archive or checksum is missing: ${ARCHIVE}" >&2
  exit 1
}
[[ -f "${SPARSE_IMAGE}" ]] || {
  echo "normalized sparse rootfs is missing: ${SPARSE_IMAGE}" >&2
  exit 1
}
(
  cd "$(dirname "${ARCHIVE}")"
  sha256sum -c "$(basename "${ARCHIVE}.sha256")"
)
if ! tar -tzf "${ARCHIVE}" | awk -v prefix="${RELEASE_ID}/" '
  index($0, prefix) != 1 || $0 ~ /(^|\/)\.\.($|\/)/ { bad=1 }
  END { exit bad ? 1 : 0 }
'; then
  echo "release archive contains an unsafe path" >&2
  exit 1
fi

rm -rf -- "${AUDIT_ROOT}"
mkdir -p "${IMAGE_DUMP_ROOT}" "${PACKAGE_DUMP_ROOT}"
cleanup()
{
  rm -rf -- "${AUDIT_ROOT}"
}
trap cleanup EXIT HUP INT TERM

"${HISTB_SIMG2IMG}" "${SPARSE_IMAGE}" "${RAW_IMAGE}"
[[ "$(stat -c %s "${RAW_IMAGE}")" = "${ROOTFS_LOGICAL_SIZE}" ]]
e2fsck -fn "${RAW_IMAGE}"
python3 "${SCRIPT_DIR}/checks/check-ext4-resize.py" "${RAW_IMAGE}"
[[ "$(blkid -p -s LABEL -o value "${RAW_IMAGE}")" = SYSTEM ]]

debugfs -R "rdump /opt/emuelec ${IMAGE_DUMP_ROOT}" "${RAW_IMAGE}" >/dev/null 2>&1
IMAGE_RUNTIME="${IMAGE_DUMP_ROOT}/emuelec"
# Reject retired optional download components, including broken symlinks.
for retired in bin/histb-fetch bin/histb-openlist bin/batocera-store \
               etc/histb-store.conf etc/histb-store.conf.example; do
  if [[ -e "${IMAGE_RUNTIME}/${retired}" || -L "${IMAGE_RUNTIME}/${retired}" ]]; then
    echo "retired download component in rootfs: ${retired}" >&2
    exit 1
  fi
done
for retired in /usr/bin/batocera/batocera-store /usr/bin/batocera-store \
               /emuelec/scripts/batocera/batocera-store; do
  retired_stat=$(debugfs -R "stat ${retired}" "${RAW_IMAGE}" 2>/dev/null)
  if [[ "${retired_stat}" == *"Inode:"* ]]; then
    echo "retired download backend in rootfs: ${retired}" >&2
    exit 1
  fi
done
"${SCRIPT_DIR}/checks/check-ppsspp.sh" "${IMAGE_RUNTIME}"
[[ -x "${IMAGE_RUNTIME}/bin/emulationstation" ]]
[[ -x "${IMAGE_RUNTIME}/bin/retroarch" ]]
[[ -f "${IMAGE_RUNTIME}/BUILD-INFO" ]]
grep -qx 'kind=rootfs-runtime' "${IMAGE_RUNTIME}/BUILD-INFO"
grep -qx "target=${HISTB_TARGET_ID}" "${IMAGE_RUNTIME}/BUILD-INFO"
grep -qx "abi=${HISTB_ABI_LABEL}" "${IMAGE_RUNTIME}/BUILD-INFO"
[[ -x "${IMAGE_RUNTIME}/bin/histb-core-probe" ]]
[[ -x "${IMAGE_RUNTIME}/bin/histb-runtime-exec" ]]
[[ -x "${IMAGE_RUNTIME}/bin/histb-controller-db-select" ]]
[[ -x "${IMAGE_RUNTIME}/bin/emuelec-utils" ]]
if [[ "${HISTB_KERNEL_612:-0}" = 1 ]]; then
  [[ -x "${IMAGE_RUNTIME}/bin/histb-audio-volume" ]] || {
    echo 'rootfs is missing the saved-volume restore helper: bin/histb-audio-volume' >&2
    exit 1
  }
  grep -Fq 'histb-audio-volume' "${IMAGE_RUNTIME}/bin/run-emulationstation.sh" || {
    echo 'frontend launcher does not restore the saved system volume' >&2
    exit 1
  }
fi
[[ -f "${IMAGE_RUNTIME}/share/sdl/gamecontrollerdb.txt" ]]
grep -aFq 'HISTB_GAMECONTROLLERDB' "${IMAGE_RUNTIME}/bin/emulationstation"
grep -aFq 'SDL controller mappings from' "${IMAGE_RUNTIME}/bin/emulationstation"
[[ -f "${IMAGE_RUNTIME}/share/licenses/SDL_GameControllerDB/LICENSE" ]]
# libcurl's compiled-in CA path lives in the writable state tree, so the image
# must carry a bundle for histb-storage-init to install on first boot.
[[ -f "${IMAGE_RUNTIME}/share/certs/cacert.pem" ]] || {
  echo "rootfs is missing the CA bundle for libcurl HTTPS" >&2
  exit 1
}
grep -aq "BEGIN CERTIFICATE" "${IMAGE_RUNTIME}/share/certs/cacert.pem" || {
  echo "CA bundle in rootfs holds no certificates" >&2
  exit 1
}
for theme_system in ${HISTB_THEME_SYSTEMS}; do
  for theme_asset in "assets/logos2/${theme_system}.png" \
                     "assets/arts/${theme_system}.jpg"; do
    [[ -f "${IMAGE_RUNTIME}/share/emulationstation/themes/${HISTB_THEME_NAME}/${theme_asset}" ]] || {
      echo "rootfs is missing bundled theme asset ${theme_asset} (system ${theme_system})" >&2
      exit 1
    }
  done
done
if grep -Fq './assets/arts/540p/' \
    "${IMAGE_RUNTIME}/share/emulationstation/themes/${HISTB_THEME_NAME}/theme.xml"; then
  echo "bundled theme still references the trimmed 540p art set" >&2
  exit 1
fi
# The EmuELEC-branded splash must win over the bundled theme: a theme
# splash.xml would make EmulationStation render its own splash art instead.
if [[ -e "${IMAGE_RUNTIME}/share/emulationstation/themes/${HISTB_THEME_NAME}/splash.xml" ]]; then
  echo "bundled theme overrides the EmuELEC splash with splash.xml" >&2
  exit 1
fi
for core in "${CORE_NAMES[@]}"; do
  [[ -f "${IMAGE_RUNTIME}/lib/libretro/${core}_libretro.so" ]] || {
    echo "rootfs is missing libretro core: ${core}" >&2
    exit 1
  }
done
for core in "${CORE_NAMES[@]}"; do
  if ! find "${IMAGE_RUNTIME}/share/licenses/libretro-cores/${core}" -type f -print -quit | grep -q .; then
    echo "rootfs is missing license material for libretro core: ${core}" >&2
    exit 1
  fi
done
core_count="$(find "${IMAGE_RUNTIME}/lib/libretro" -maxdepth 1 -type f \
  -name '*_libretro.so' | wc -l)"
[[ "${core_count}" = "${#CORE_NAMES[@]}" ]] || {
  echo "unexpected libretro core count in rootfs: ${core_count}" >&2
  exit 1
}
info_count="$(find "${IMAGE_RUNTIME}/share/libretro/info" -maxdepth 1 \
  -type f -name '*_libretro.info' | wc -l)"
[[ "${info_count}" = "${#CORE_NAMES[@]}" ]] || {
  echo "unexpected libretro core-info count in rootfs: ${info_count}" >&2
  exit 1
}
[[ -z "$(find -L "${IMAGE_RUNTIME}/lib" -type l -print -quit)" ]]

tar -xzf "${ARCHIVE}" -C "${PACKAGE_DUMP_ROOT}"
PACKAGE_RUNTIME="${PACKAGE_DUMP_ROOT}/${RELEASE_ID}"
(
  cd "${PACKAGE_RUNTIME}"
  sha256sum --quiet -c MANIFEST.sha256
)
runtime_recipe_sha="$(awk -F= '$1 == "recipe_sha256" { print $2; count++ } END { if (count != 1) exit 1 }' \
  "${IMAGE_RUNTIME}/BUILD-INFO")"
package_recipe_sha="$(awk -F= '$1 == "recipe_sha256" { print $2; count++ } END { if (count != 1) exit 1 }' \
  "${PACKAGE_RUNTIME}/BUILD-INFO")"
[[ "${runtime_recipe_sha}" = "${package_recipe_sha}" ]] || {
  echo "rootfs runtime recipe differs from release recipe" >&2
  exit 1
}
for build_info in "${IMAGE_RUNTIME}/BUILD-INFO" "${PACKAGE_RUNTIME}/BUILD-INFO"; do
  grep -qx "kernel_series=${HISTB_KERNEL_SERIES}" "${build_info}" || {
    echo "${build_info} does not record kernel_series=${HISTB_KERNEL_SERIES}" >&2
    exit 1
  }
  if [[ "${HISTB_KERNEL_612}" = 1 ]]; then
    grep -qx "kernel_release=${HISTB_KERNEL_612_RELEASE}" "${build_info}" || {
      echo "${build_info} does not record kernel_release=${HISTB_KERNEL_612_RELEASE}" >&2
      exit 1
    }
  fi
done
grep -v '  \./BUILD-INFO$' "${PACKAGE_RUNTIME}/MANIFEST.sha256" \
  >"${AUDIT_ROOT}/runtime-subset.sha256"
(
  cd "${IMAGE_RUNTIME}"
  sha256sum --quiet -c "${AUDIT_ROOT}/runtime-subset.sha256"
)
while IFS= read -r -d '' package_link; do
  relative_link="${package_link#${PACKAGE_RUNTIME}/}"
  image_link="${IMAGE_RUNTIME}/${relative_link}"
  [[ -L "${image_link}" ]] || {
    echo "rootfs is missing packaged symlink: ${relative_link}" >&2
    exit 1
  }
  [[ "$(readlink "${package_link}")" = "$(readlink "${image_link}")" ]] || {
    echo "rootfs symlink differs from package: ${relative_link}" >&2
    exit 1
  }
done < <(find "${PACKAGE_RUNTIME}" -type l -print0)

rootfs_sha="$(sha256sum "${SPARSE_IMAGE}" | awk '{print $1}')"
free_blocks="$(dumpe2fs -h "${RAW_IMAGE}" 2>/dev/null |
  awk -F: '/^Free blocks:/ { gsub(/[[:space:]]/, "", $2); print $2; exit }')"
block_size="$(dumpe2fs -h "${RAW_IMAGE}" 2>/dev/null |
  awk -F: '/^Block size:/ { gsub(/[[:space:]]/, "", $2); print $2; exit }')"
[[ "${free_blocks}" =~ ^[0-9]+$ && "${block_size}" =~ ^[0-9]+$ ]]
rootfs_free_bytes=$((free_blocks * block_size))
(( rootfs_free_bytes >= MIN_ROOTFS_FREE_BYTES )) || {
  echo "rootfs free space is below ${MIN_ROOTFS_FREE_BYTES} bytes: ${rootfs_free_bytes}" >&2
  exit 1
}
grep -qx "rootfs_partition_sha256=${rootfs_sha}" "${PACKAGE_RUNTIME}/BUILD-INFO"
profile_count="$(find "${IMAGE_RUNTIME}/share/retroarch/autoconfig/sdl2" \
  -type f -name '*.cfg' | wc -l)"
expected_profile_count="$(find "${PACKAGE_RUNTIME}/share/retroarch/autoconfig/sdl2" \
  -type f -name '*.cfg' | wc -l)"
[[ "${expected_profile_count}" -gt 0 && "${profile_count}" = "${expected_profile_count}" ]] || {
  echo "unexpected SDL2 controller profile count in rootfs: ${profile_count}" >&2
  exit 1
}
diff -u \
  <(cd "${PACKAGE_RUNTIME}/share/retroarch/autoconfig/sdl2" && find . -type f -name '*.cfg' | LC_ALL=C sort) \
  <(cd "${IMAGE_RUNTIME}/share/retroarch/autoconfig/sdl2" && find . -type f -name '*.cfg' | LC_ALL=C sort)

dump_and_compare()
{
  local image_path=$1 source_path=$2 destination
  destination="${AUDIT_ROOT}/integration${image_path}"
  mkdir -p "$(dirname "${destination}")"
  debugfs -R "dump -p ${image_path} ${destination}" "${RAW_IMAGE}" >/dev/null 2>&1
  cmp "${source_path}" "${destination}"
  [[ -x "${destination}" ]] || {
    echo "rootfs integration file is not executable: ${image_path}" >&2
    return 1
  }
  integration_files_verified=$((integration_files_verified + 1))
}

dump_and_compare /etc/init.d/rcS \
  "${SCRIPT_DIR}/rootfs-overlay/etc/init.d/rcS"
dump_and_compare /etc/init.d/S01udev \
  "${SCRIPT_DIR}/rootfs-overlay/etc/init.d/S01udev"
dump_and_compare /etc/init.d/S90modules \
  "${SCRIPT_DIR}/rootfs-overlay/etc/init.d/S90modules"
dump_and_compare /etc/init.d/S94histb-fbcon \
  "${SCRIPT_DIR}/rootfs-overlay/etc/init.d/S94histb-fbcon"
dump_and_compare /etc/init.d/S80histb-hostname \
  "${SCRIPT_DIR}/rootfs-overlay/etc/init.d/S80histb-hostname"
for config in hostname hosts; do
  destination="${AUDIT_ROOT}/integration/etc/${config}"
  debugfs -R "dump -p /etc/${config} ${destination}" "${RAW_IMAGE}" >/dev/null 2>&1
  cmp "${SCRIPT_DIR}/rootfs-overlay/etc/${config}" "${destination}"
  integration_files_verified=$((integration_files_verified + 1))
done
dump_and_compare /etc/init.d/S81histb-network \
  "${SCRIPT_DIR}/rootfs-overlay/etc/init.d/S81histb-network"
dump_and_compare /etc/init.d/S82dropbear \
  "${SCRIPT_DIR}/rootfs-overlay/etc/init.d/S82dropbear"
dump_and_compare /etc/init.d/S93histb-wifi \
  "${SCRIPT_DIR}/rootfs-overlay/etc/init.d/S93histb-wifi"
dump_and_compare /etc/init.d/S91histb-tf-storage \
  "${SCRIPT_DIR}/rootfs-overlay/etc/init.d/S91histb-tf-storage"
dump_and_compare /etc/init.d/S95emuelec \
  "${SCRIPT_DIR}/rootfs-overlay/etc/init.d/S95emuelec"

# rcS runs every /etc/init.d/S[0-9][0-9]* file.  A leftover backup such as
# S01udev.bak or S05histb-resize-root.bak matches that glob and is executable,
# so it is executed on a real boot (S01udev.bak re-enabled udev-167 and its
# unreapable workers drove the load average past 250).  The hardened rcS skips
# these names, but they must not ship in the first place either.
if debugfs -R 'ls -l /etc/init.d' "${RAW_IMAGE}" 2>/dev/null |
     awk '{print $NF}' |
     grep -Eq '^S[0-9][0-9].*\.(bak|orig|rej|save|disabled)$'; then
  echo "rootfs /etc/init.d ships a backup script that rcS would execute" >&2
  exit 1
fi
# Resize helpers are swapped per target while staging, so audit the staged
# overlay instead of the checked-in one (which carries the mv200 AArch64 set).
RESIZE_OVERLAY="${HISTB_WORK_ROOT}/build/rootfs-overlay"
[[ -d "${RESIZE_OVERLAY}" ]] || RESIZE_OVERLAY="${SCRIPT_DIR}/rootfs-overlay"
dump_and_compare /etc/init.d/S05histb-resize-root \
  "${SCRIPT_DIR}/rootfs-overlay/etc/init.d/S05histb-resize-root"
dump_and_compare /usr/sbin/histb-resize-root \
  "${SCRIPT_DIR}/rootfs-overlay/usr/sbin/histb-resize-root"
dump_and_compare /usr/sbin/histb-mbr-grow \
  "${RESIZE_OVERLAY}/usr/sbin/histb-mbr-grow"
dump_and_compare /usr/sbin/resize2fs \
  "${RESIZE_OVERLAY}/usr/sbin/resize2fs"
dump_and_compare /usr/sbin/histb-deviceinfo \
  "${RESIZE_OVERLAY}/usr/sbin/histb-deviceinfo"
if [[ "${HISTB_TARGET}" = mv200 ]]; then
  "${SCRIPT_DIR}/checks/check-elf-abi.sh" "${AUDIT_ROOT}/integration/usr/sbin/histb-mbr-grow"
  "${SCRIPT_DIR}/checks/check-elf-abi.sh" "${AUDIT_ROOT}/integration/usr/sbin/resize2fs"
  "${SCRIPT_DIR}/checks/check-elf-abi.sh" "${AUDIT_ROOT}/integration/usr/sbin/histb-deviceinfo"
fi
for helper in histb-emuelec-stop histb-emuelec-supervisor \
  histb-manual-smoke histb-preflight histb-release-rollback histb-run-retroarch \
  histb-storage-init histb-storage-guard histb-tf-storage histb-tf-core-select \
  histb-ssh histb-samba batocera-info batocera-version; do
  dump_and_compare "/usr/bin/${helper}" \
    "${SCRIPT_DIR}/rootfs-overlay/usr/bin/${helper}"
done
dump_and_compare /etc/init.d/S94histb-samba \
  "${SCRIPT_DIR}/rootfs-overlay/etc/init.d/S94histb-samba"
# SMB must share the root credential instead of demanding a second password:
# the image pre-seeds Samba's NT hash so a freshly written card can enable the
# share without an interactive step.  Verify the seed shipped and that it is a
# bare 32-hex-digit NT hash (no cleartext, no extra fields).
SAMBA_SEED_DUMP="${AUDIT_ROOT}/integration/etc/samba/root-nt-hash"
mkdir -p "$(dirname "${SAMBA_SEED_DUMP}")"
if debugfs -R "dump -p /etc/samba/root-nt-hash ${SAMBA_SEED_DUMP}" \
   "${RAW_IMAGE}" >/dev/null 2>&1 && [[ -s "${SAMBA_SEED_DUMP}" ]]; then
  grep -Eq '^[0-9A-F]{32}$' "${SAMBA_SEED_DUMP}" || {
    echo "Samba NT hash seed is not a bare 32-digit uppercase hex hash" >&2; exit 1;
  }
  grep -Fq 'seed_smbpasswd' "${AUDIT_ROOT}/integration/usr/bin/histb-samba" || {
    echo 'histb-samba lost the seed_smbpasswd bootstrap path' >&2; exit 1;
  }
  grep -Fq '/etc/samba/root-nt-hash' "${AUDIT_ROOT}/integration/usr/bin/histb-samba" || {
    echo 'histb-samba does not read the Samba NT hash seed' >&2; exit 1;
  }
fi
for program in sbin/smbd sbin/nmbd bin/smbpasswd bin/testparm; do
  [[ -x "${IMAGE_RUNTIME}/${program}" ]] || {
    echo "missing Samba payload: ${program}" >&2; exit 1;
  }
  "${SCRIPT_DIR}/checks/check-elf-abi.sh" "${IMAGE_RUNTIME}/${program}"
done
# The ENABLE SSH switch runs `histb-ssh enable|disable`, and S82dropbear asks the
# same backend whether boot-time start is allowed.  EmulationStation decides to
# run it by probing /usr/bin/histb-ssh, so the path itself is part of the
# contract: a missing binary silently turns the switch into a no-op again.
grep -Fq 'histb-ssh' "${AUDIT_ROOT}/integration/etc/init.d/S82dropbear"
grep -Fq 'sshd_enabled->setState' "${SCRIPT_DIR}/patches/EmulationStation-HiSTB.patch"
grep -Fq 'histb-ssh enable' "${SCRIPT_DIR}/patches/EmulationStation-HiSTB.patch"
grep -Fq 'ee_ssh.enabled' "${IMAGE_RUNTIME}/bin/run-emulationstation.sh"
# EMUELEC SETTINGS: VIDEO MODE must go through the HiSTB procfs interface that
# actually exists, and the two switches that were wired up must stay wired.
grep -Fq 'setres' "${IMAGE_RUNTIME}/bin/emuelec-utils"
grep -Fq 'Formt/DispMode' "${IMAGE_RUNTIME}/bin/emuelec-utils"
grep -Fq 'ee_audio_device' "${IMAGE_RUNTIME}/bin/run-retroarch.sh"
grep -Fq 'fps_show' "${IMAGE_RUNTIME}/bin/run-retroarch.sh"
! grep -Fq '/sys/class/display/mode' "${IMAGE_RUNTIME}/bin/emuelec-utils" \
  || grep -Fq 'elif [ -r /proc/msp/disp0 ]' "${IMAGE_RUNTIME}/bin/emuelec-utils"
# Dropbear execs its SFTP subsystem helper from a compiled-in path; without it
# every SFTP client (MobaXterm/WinSCP/FileZilla) fails on the device while SSH
# login still works.  MV100 images are 32-bit and never stage the AArch64
# helper, so the gate only applies to the MV200 profile.
if [[ "${HISTB_TARGET}" = mv200 ]]; then
  dump_and_compare /usr/libexec/sftp-server \
    "${SCRIPT_DIR}/rootfs-overlay/usr/libexec/sftp-server"
fi

dump_and_compare /usr/bin/histb-install-release \
  "${SCRIPT_DIR}/target/install-release.sh"
dump_and_compare /emuelec/scripts/emuelec-utils \
  "${SCRIPT_DIR}/rootfs-overlay/emuelec/scripts/emuelec-utils"

dropbear_image="${AUDIT_ROOT}/integration/usr/sbin/dropbear"
dropbear_build="${HISTB_WORK_ROOT}/build/dropbear-2026.94/output/dropbearmulti"
mkdir -p "$(dirname "${dropbear_image}")"
debugfs -R "dump -p /usr/sbin/dropbear ${dropbear_image}" "${RAW_IMAGE}" >/dev/null 2>&1
cmp "${dropbear_build}" "${dropbear_image}"
"${SCRIPT_DIR}/checks/check-elf-abi.sh" "${dropbear_image}"
debugfs -R 'stat /usr/bin/dropbearkey' "${RAW_IMAGE}" 2>/dev/null |
  grep -Fq 'Fast link dest: "../sbin/dropbear"'

# WiFi stack.  EmulationStation only shows NETWORK SETTINGS when the backend is
# present, and the backend only works when wpa_supplicant/wpa_cli are in the
# image, so every piece is gated here: both binaries, the PATH entry points, the
# five implementation scripts, the boot-time init script and the RTL8188FU
# firmware that rtl8xxxu.ko requests.
dump_and_compare /usr/bin/batocera-wifi \
  "${SCRIPT_DIR}/rootfs-overlay/usr/bin/batocera-wifi"
dump_and_compare /usr/bin/batocera-config \
  "${SCRIPT_DIR}/rootfs-overlay/usr/bin/batocera-config"
dump_and_compare /emuelec/scripts/batocera/batocera-wifi \
  "${SCRIPT_DIR}/rootfs-overlay/emuelec/scripts/batocera/batocera-wifi"
dump_and_compare /emuelec/scripts/batocera/batocera-config \
  "${SCRIPT_DIR}/rootfs-overlay/emuelec/scripts/batocera/batocera-config"
# The boot script and its board defaults are plain files, not executables.
wifi_defaults="${AUDIT_ROOT}/integration/etc/default/histb-wifi"
mkdir -p "$(dirname "${wifi_defaults}")"
debugfs -R "dump -p /etc/default/histb-wifi ${wifi_defaults}" \
  "${RAW_IMAGE}" >/dev/null 2>&1 || true
[[ -f "${wifi_defaults}" ]] || {
  echo "rootfs is missing the WiFi board defaults: /etc/default/histb-wifi" >&2
  exit 1
}
cmp "${SCRIPT_DIR}/rootfs-overlay/etc/default/histb-wifi" "${wifi_defaults}"
for program in wpa_supplicant wpa_cli; do
  wifi_image="${AUDIT_ROOT}/integration/usr/sbin/${program}"
  wifi_build="${HISTB_WORK_ROOT}/build/wpa-supplicant-2.10-histb-${HISTB_TARGET}/output/${program}"
  mkdir -p "$(dirname "${wifi_image}")"
  debugfs -R "dump -p /usr/sbin/${program} ${wifi_image}" "${RAW_IMAGE}" >/dev/null 2>&1 || true
  [[ -f "${wifi_image}" ]] || {
    echo "rootfs is missing the WiFi supplicant binary: /usr/sbin/${program}" >&2
    exit 1
  }
  cmp "${wifi_build}" "${wifi_image}"
  "${SCRIPT_DIR}/checks/check-elf-abi.sh" "${wifi_image}"
  # libnl is static; a shipped libnl dependency would shadow the vendor SONAME.
  ! "${READELF}" -d "${wifi_image}" | grep -Fq 'Shared library: [libnl'
done
if [[ "${HISTB_KERNEL_612}" = 1 ]]; then
  # rtl8xxxu.ko loads "rtlwifi/rtl8188fufw.bin" through request_firmware(); without
  # it the interface never appears and the WiFi page stays empty.
  wifi_firmware="${AUDIT_ROOT}/integration/lib/firmware/rtlwifi/rtl8188fufw.bin"
  mkdir -p "$(dirname "${wifi_firmware}")"
  debugfs -R "dump -p /lib/firmware/rtlwifi/rtl8188fufw.bin ${wifi_firmware}" \
    "${RAW_IMAGE}" >/dev/null 2>&1 || true
  [[ -f "${wifi_firmware}" ]] || {
    echo "rootfs is missing the RTL8188FU firmware: /lib/firmware/rtlwifi/rtl8188fufw.bin" >&2
    exit 1
  }
  [[ "$(sha256sum "${wifi_firmware}" | awk '{print $1}')" = \
     "e6189d6d7032b83f0ed4284629c43db66262449a866f33fd329e611239f62e1f" ]] || {
    echo "rootfs RTL8188FU firmware does not match the pinned image" >&2
    exit 1
  }
  # The module must be in the /kmod list, otherwise S90modules never creates
  # wlan0 before EmulationStation starts.
  wifi_kmod_load="${AUDIT_ROOT}/integration/kmod/load"
  mkdir -p "$(dirname "${wifi_kmod_load}")"
  debugfs -R "dump -p /kmod/load ${wifi_kmod_load}" "${RAW_IMAGE}" >/dev/null 2>&1
  grep -Fq 'insmod rtl8xxxu.ko' "${wifi_kmod_load}"
fi

inittab="${AUDIT_ROOT}/integration/etc/inittab"
mkdir -p "$(dirname "${inittab}")"
debugfs -R "dump -p /etc/inittab ${inittab}" "${RAW_IMAGE}" >/dev/null 2>&1
[[ "$(grep -c '^::shutdown:/usr/bin/histb-emuelec-stop$' "${inittab}")" = 1 ]]
stop_line="$(grep -n '^::shutdown:/usr/bin/histb-emuelec-stop$' "${inittab}" | cut -d: -f1)"
umount_line="$(grep -n '^::shutdown:/bin/umount -a -r$' "${inittab}" | cut -d: -f1)"
(( stop_line < umount_line )) || {
  echo "HiSTB stop hook is not before rootfs unmount" >&2
  exit 1
}

debugfs -R "rdump /storage ${IMAGE_DUMP_ROOT}" "${RAW_IMAGE}" >/dev/null 2>&1
[[ -f "${IMAGE_DUMP_ROOT}/storage/ee/README.txt" ]]
[[ -f "${IMAGE_DUMP_ROOT}/storage/ee/enable-autostart" ]]
[[ ! -e "${IMAGE_DUMP_ROOT}/storage/ee/disable-autostart" ]]
grep -qx 'histb-emuelec-storage-v1' \
  "${IMAGE_DUMP_ROOT}/storage/.histb-emuelec-storage-v1"
grep -Fq '"${STATE_ROOT}/enable-autostart"' \
  "${AUDIT_ROOT}/integration/etc/init.d/S95emuelec"

root_marker="${AUDIT_ROOT}/integration/etc/${ROOT_STORAGE_MARKER}"
debugfs -R "dump -p /etc/${ROOT_STORAGE_MARKER} ${root_marker}" \
  "${RAW_IMAGE}" >/dev/null 2>&1
grep -qx "${ROOT_STORAGE_MARKER}" "${root_marker}"
grep -Fq 'HISTB_ENABLE_NETWORK' \
  "${AUDIT_ROOT}/integration/etc/init.d/S81histb-network"
grep -Fq 'HISTB_ENABLE_SSH' \
  "${AUDIT_ROOT}/integration/etc/init.d/S82dropbear"

# Kernel module policy decides whether /dev/fb0 and /dev/mali ever appear.
# MV100 must keep the SDK module tree out of its board kernel; MV200 must load
# it, otherwise EmuELEC cannot start and the boot logo stays on screen.
kmod_config="${AUDIT_ROOT}/integration/etc/default/histb-kmod"
mkdir -p "$(dirname "${kmod_config}")"
debugfs -R "dump -p /etc/default/histb-kmod ${kmod_config}" "${RAW_IMAGE}" >/dev/null 2>&1
grep -qx "HISTB_KMOD_LOAD=${HISTB_KMOD_LOAD}" "${kmod_config}"
grep -qx "HISTB_KMOD_EXPECTED_KERNEL=${HISTB_KMOD_EXPECTED_KERNEL}" "${kmod_config}"
if [[ "${HISTB_KMOD_LOAD}" = 1 ]]; then
  for kmod_path in /kmod/load /kmod/hi_fb.ko /kmod/mali.ko; do
    debugfs -R "stat ${kmod_path}" "${RAW_IMAGE}" 2>/dev/null | grep -Fq 'Inode:' || {
      echo "rootfs is missing kernel module input: ${kmod_path}" >&2
      exit 1
    }
  done
  if [[ "${HISTB_KERNEL_612}" = 1 ]]; then
    # The image and the modules must come from the same kernel build.  The
    # target refuses a vermagic mismatch, but catching it here keeps a bad
    # image from ever reaching the flash step.
    kmod_release_file="${AUDIT_ROOT}/integration/kmod/kernel-release.txt"
    mkdir -p "$(dirname "${kmod_release_file}")"
    debugfs -R "dump -p /kmod/kernel-release.txt ${kmod_release_file}" \
      "${RAW_IMAGE}" >/dev/null 2>&1
    [[ "$(tr -d '[:space:]' <"${kmod_release_file}")" = "${HISTB_KMOD_EXPECTED_KERNEL}" ]] || {
      echo "rootfs /kmod release does not match ${HISTB_KMOD_EXPECTED_KERNEL}" >&2
      exit 1
    }
    for kmod_name in hi_fb.ko mali.ko; do
      kmod_file="${AUDIT_ROOT}/integration/kmod/${kmod_name}"
      debugfs -R "dump -p /kmod/${kmod_name} ${kmod_file}" \
        "${RAW_IMAGE}" >/dev/null 2>&1
      vermagic="$(grep -a -o -m1 'vermagic=[^ ]*' "${kmod_file}" 2>/dev/null || true)"
      [[ "${vermagic#vermagic=}" = "${HISTB_KMOD_EXPECTED_KERNEL}" ]] || {
        echo "rootfs /kmod/${kmod_name} vermagic '${vermagic#vermagic=}' does not match ${HISTB_KMOD_EXPECTED_KERNEL}" >&2
        exit 1
      }
    done
    # rootbox_compose's vendor scripts rewrite $(HI_MODULE_DIR)/load with the
    # 4.4 list; a shipped list that names absent modules silently skips
    # display/GPU initialisation, so require every insmod target to exist.
    kmod_load_file="${AUDIT_ROOT}/integration/kmod/load"
    debugfs -R "dump -p /kmod/load ${kmod_load_file}" \
      "${RAW_IMAGE}" >/dev/null 2>&1
    grep -q '^insmod ' "${kmod_load_file}" || {
      echo "rootfs /kmod/load has no insmod lines" >&2
      exit 1
    }
    while read -r _ kmod_name _; do
      [[ -n "${kmod_name}" ]] || continue
      debugfs -R "stat /kmod/${kmod_name}" "${RAW_IMAGE}" 2>/dev/null |
        grep -Fq 'Inode:' || {
        echo "rootfs /kmod/load references missing module: /kmod/${kmod_name}" >&2
        exit 1
      }
    done < <(grep '^insmod ' "${kmod_load_file}")
  fi
  grep -Fq 'module_vermagic' \
    "${AUDIT_ROOT}/integration/etc/init.d/S90modules"
  # busybox 1.26 tr cannot complement [:print:], so vermagic must be read with
  # grep -a and only fall back to the byte split; otherwise every real module
  # looks like it has "no vermagic" and the image never loads its drivers.
  grep -Fq "grep -a -o -m1 'vermagic=" \
    "${AUDIT_ROOT}/integration/etc/init.d/S90modules"
fi

TEST_ROM_ROOT="${IMAGE_DUMP_ROOT}/storage/roms/nes"
TEST_ROM="${TEST_ROM_ROOT}/240p Test Mini v0.23.nes"
TEST_ROM_LICENSE="${TEST_ROM_ROOT}/240p Test Mini v0.23.LICENSE.txt"
TEST_ROM_SOURCE="${TEST_ROM_ROOT}/240p Test Mini v0.23.SOURCE.txt"
if [[ -f "${TEST_ROM}" ]]; then
  [[ -f "${TEST_ROM_LICENSE}" && -f "${TEST_ROM_SOURCE}" ]] || {
    echo "bundled test ROM is missing its license or source record" >&2
    exit 1
  }
  bundled_test_rom="240p-test-mini-v0.23@$(sha256sum "${TEST_ROM}" | awk '{print $1}')"
  bundled_test_rom_license="gpl-v2@$(sha256sum "${TEST_ROM_LICENSE}" | awk '{print $1}')"
  bundled_test_rom_source="240p-test-mini-v0.23@$(sha256sum "${TEST_ROM_SOURCE}" | awk '{print $1}')"
else
  [[ ! -e "${TEST_ROM_LICENSE}" && ! -e "${TEST_ROM_SOURCE}" ]] || {
    echo "test ROM metadata is present without the ROM payload" >&2
    exit 1
  }
  bundled_test_rom=none
  bundled_test_rom_license=none
  bundled_test_rom_source=none
fi

manifest_entries="$(grep -vc '  \./BUILD-INFO$' "${PACKAGE_RUNTIME}/MANIFEST.sha256")"
cat >"${REPORT}.new" <<EOF
release_id=${RELEASE_ID}
rootfs_sparse_sha256=${rootfs_sha}
rootfs_sparse_size=$(stat -c %s "${SPARSE_IMAGE}")
rootfs_logical_size=${ROOTFS_LOGICAL_SIZE}
filesystem_check=clean
raw_sparse_round_trip=verified-by-normalizer
packaged_runtime_entries_verified=${manifest_entries}
packaged_symlinks_verified=yes
controller_profiles=${profile_count}
bundled_test_rom=${bundled_test_rom}
bundled_test_rom_license=${bundled_test_rom_license}
bundled_test_rom_source=${bundled_test_rom_source}
libretro_cores=${core_count}
libretro_core_info_files=${info_count}
emulationstation_theme=${HISTB_THEME_NAME}@${HISTB_THEME_COMMIT}
rootfs_free_bytes=${rootfs_free_bytes}
rootfs_minimum_free_bytes=${MIN_ROOTFS_FREE_BYTES}
integration_files_verified=${integration_files_verified}
shutdown_stop_before_umount=yes
autostart_default=enabled
storage_layout=${HISTB_ROOTFS_PART}-root-ext4
storage_marker_default=present
root_partition_guard=/dev/${HISTB_ROOTFS_DEVICE}-via-sysfs
dropbear_ssh=opt-in-configured-address
result=PASS
EOF
mv -f "${REPORT}.new" "${REPORT}"

echo "Final sparse rootfs payload audit: PASS"
echo "Audit report: ${REPORT}"
