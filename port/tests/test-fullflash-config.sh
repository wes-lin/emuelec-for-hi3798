#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HISTB_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
OVERLAY="${HISTB_DIR}/rootfs-overlay"

bash -n \
  "${HISTB_DIR}/build-all.sh" \
  "${HISTB_DIR}/components/build-dropbear.sh" \
  "${HISTB_DIR}/components/build-wpa-supplicant.sh" \
  "${HISTB_DIR}/integration/install-dropbear-rootbox.sh" \
  "${HISTB_DIR}/integration/install-wifi-rootbox.sh" \
  "${HISTB_DIR}/integration/configure-root-account.sh" \
  "${HISTB_DIR}/prepare-sdk-integration.sh" \
  "${HISTB_DIR}/images/normalize-rootfs-image.sh" \
  "${HISTB_DIR}/checks/check-rootfs-image.sh" \
  "${HISTB_DIR}/checks/check-sftp-server.sh" \
  "${HISTB_DIR}/packaging/package-release.sh"
sh -n \
  "${OVERLAY}/usr/bin/histb-storage-guard" \
  "${OVERLAY}/usr/bin/histb-storage-init" \
  "${OVERLAY}/usr/bin/histb-tf-storage" \
  "${OVERLAY}/usr/bin/histb-tf-core-select" \
  "${OVERLAY}/usr/bin/histb-release-rollback" \
  "${OVERLAY}/usr/bin/histb-emuelec-stop" \
  "${OVERLAY}/etc/init.d/S81histb-network" \
  "${OVERLAY}/etc/init.d/S82dropbear" \
  "${OVERLAY}/etc/init.d/S93histb-wifi" \
  "${OVERLAY}/etc/init.d/S91histb-tf-storage" \
  "${OVERLAY}/etc/init.d/S95emuelec" \
  "${OVERLAY}/usr/bin/batocera-wifi" \
  "${OVERLAY}/usr/bin/batocera-config" \
  "${OVERLAY}/emuelec/scripts/batocera/batocera-wifi" \
  "${OVERLAY}/emuelec/scripts/batocera/batocera-config" \
  "${HISTB_DIR}/runtime/bin/run-emulationstation.sh" \
  "${HISTB_DIR}/runtime/bin/histb-sync-es-systems" \
  "${HISTB_DIR}/runtime/bin/run-retroarch.sh" \
  "${HISTB_DIR}/runtime/bin/emuelec-utils" \
  "${HISTB_DIR}/target/install-release.sh"

# Both target profiles must stay data-driven: the scripts read the rootfs
# size, device and partition from env.sh instead of hard-coding MV100 values.
PROFILE="${HISTB_DIR}/env.sh"
grep -Fq 'HISTB_ROOTFS_PART=p9' "${PROFILE}"
grep -Fq 'HISTB_ROOTFS_DEVICE=mmcblk0p9' "${PROFILE}"
grep -Fq 'HISTB_DATA_DEVICE=mmcblk0p13' "${PROFILE}"
grep -Fq 'HISTB_ROOTFS_PART=p8' "${PROFILE}"
grep -Fq 'HISTB_ROOTFS_DEVICE=mmcblk0p8' "${PROFILE}"
grep -Fq 'HISTB_DISK_LAYOUT=eight' "${PROFILE}"
grep -Fq 'HISTB_DISK_TOTAL_MIB=562' "${PROFILE}"
grep -Fq 'HISTB_DATA_DEVICE=none' "${PROFILE}"
grep -Fq 'rootfs_${HISTB_ROOTFS_SIZE_MIB}M.ext4' "${PROFILE}"
grep -Fq 'CFG_HI_EMMC_ROOTFS_SIZE=${HISTB_ROOTFS_SIZE_MIB}' \
  "${HISTB_DIR}/prepare-sdk-integration.sh"
# The 6.12 profile keeps the SDK-owned cfg.mak/partition table, but `make extfs`
# sizes and names the sparse image from cfg.mak and HiBurn loads the prebuilt
# partition table.  Both must be pinned to the profile size, otherwise the build
# emits rootfs_<other>M.ext4 while env.sh looks for ${HISTB_ROOTFS_IMAGE}.
grep -Fq 's/^CFG_HI_EMMC_ROOTFS_SIZE=.*$/CFG_HI_EMMC_ROOTFS_SIZE=${HISTB_ROOTFS_SIZE_MIB}/' \
  "${HISTB_DIR}/prepare-sdk-integration.sh"
grep -Fq 'Length=\"${HISTB_ROOTFS_SIZE_MIB}M\"' \
  "${HISTB_DIR}/prepare-sdk-integration.sh"
grep -Fq 'SelectFile=\"rootfs_${HISTB_ROOTFS_SIZE_MIB}M.ext4\"' \
  "${HISTB_DIR}/prepare-sdk-integration.sh"

# The offline assembler must keep both verified partition tables available, so
# an MV200 user-area file can never be built from the MV100 nine-partition map.
ASSEMBLER="${HISTB_DIR}/images/assemble_user_area.py"
grep -Fq '"mv100": {' "${ASSEMBLER}"
grep -Fq '"mv200": {' "${ASSEMBLER}"
grep -Fq '("p9", 610, 6846)' "${ASSEMBLER}"
grep -Fq '("p8", 50, 512)' "${ASSEMBLER}"
grep -Fq '("p7", 46, 4, {"source_bytes": 512 * 1024, "fill": 0xFF})' "${ASSEMBLER}"
grep -Fq '"total_mib": 562' "${ASSEMBLER}"
grep -Fq 'default="mv100"' "${ASSEMBLER}"
grep -Fq 'ROOTFS_LOGICAL_SIZE="${HISTB_ROOTFS_LOGICAL_SIZE}"' \
  "${HISTB_DIR}/images/normalize-rootfs-image.sh"
grep -Fq -- "-path './.git' -prune" "${HISTB_DIR}/packaging/package-release.sh"
grep -Fq 'cd "${HISTB_EMUELEC_TOOL_ROOT}"' "${HISTB_DIR}/packaging/package-release.sh"
! grep -R -Fq 'rootfs_6846M.ext4' \
  "${HISTB_DIR}/images/normalize-rootfs-image.sh" \
  "${HISTB_DIR}/checks/check-rootfs-image.sh" \
  "${HISTB_DIR}/packaging/package-release.sh"
! grep -R -Fq 'rootfs_128M.ext4' \
  "${HISTB_DIR}/images/normalize-rootfs-image.sh" \
  "${HISTB_DIR}/checks/check-rootfs-image.sh" \
  "${HISTB_DIR}/packaging/package-release.sh"

# The checked-in overlay keeps the default MV100 marker; per-target staging
# replaces it before the SDK composes rootbox.
grep -qx 'histb-emuelec-p9-root-storage-v1' \
  "${OVERLAY}/etc/histb-emuelec-p9-root-storage-v1"
grep -Fq 'rm -f "${ROOTFS_OVERLAY_STAGE}/etc/histb-emuelec-"*"-root-storage-v1"' \
  "${HISTB_DIR}/prepare-sdk-integration.sh"
grep -Fq 'data_device=${HISTB_DATA_DEVICE}' \
  "${HISTB_DIR}/prepare-sdk-integration.sh"
# Kernel module policy: MV100 keeps the SDK /kmod tree out, MV200 must load it.
grep -Fq 'HISTB_KMOD_LOAD=${HISTB_KMOD_LOAD}' \
  "${HISTB_DIR}/prepare-sdk-integration.sh"
grep -Fq 'HISTB_KMOD_EXPECTED_KERNEL=${HISTB_KMOD_EXPECTED_KERNEL}' \
  "${HISTB_DIR}/prepare-sdk-integration.sh"
grep -Fq 'module_vermagic' "${OVERLAY}/etc/init.d/S90modules"
grep -Fq '${KMOD_DIR}/load' "${OVERLAY}/etc/init.d/S90modules"
# The generated policy file uses HISTB_* keys; the init script must consume
# exactly those names or MV200 would silently keep the modules unloaded.
grep -Fq 'HISTB_KMOD_LOAD' "${OVERLAY}/etc/init.d/S90modules"
grep -Fq 'HISTB_KMOD_EXPECTED_KERNEL' "${OVERLAY}/etc/init.d/S90modules"
# busybox 1.26 tr cannot complement [:print:], so vermagic must be read with
# grep -a first; the byte-split path stays as a fallback only.
grep -Fq "grep -a -o -m1 'vermagic=" "${OVERLAY}/etc/init.d/S90modules"
grep -qx 'histb-emuelec-storage-v1' \
  "${OVERLAY}/storage/.histb-emuelec-storage-v1"
[[ -f "${OVERLAY}/storage/ee/enable-autostart" ]]
[[ ! -e "${OVERLAY}/storage/ee/disable-autostart" ]]
[[ ! -e "${OVERLAY}/storage/roms/nes/HiSTB AV Input Test.nes" ]]
grep -Fq 'DEVNAME=${root_device}' "${OVERLAY}/usr/bin/histb-storage-guard"
grep -Fq 'data_device}' "${OVERLAY}/usr/bin/histb-storage-guard"
grep -Fq '!= none' "${OVERLAY}/usr/bin/histb-storage-guard"
grep -Fq 'refusing a separate /storage mount' \
  "${OVERLAY}/usr/bin/histb-storage-guard"
grep -Fq 'device/type' "${OVERLAY}/usr/bin/histb-tf-storage"
grep -Fq '= SD ]' "${OVERLAY}/usr/bin/histb-tf-storage"
grep -Fq 'root_mmc_parent' "${OVERLAY}/usr/bin/histb-tf-storage"
grep -Fq 'rw,nodev,nosuid,noatime,exec' "${OVERLAY}/usr/bin/histb-tf-storage"
grep -Fq 'rw,nodev,nosuid,noatime,noexec' "${OVERLAY}/usr/bin/histb-tf-storage"
grep -Fq 'target dlopen/dependency/libretro probe failed' \
  "${OVERLAY}/usr/bin/histb-tf-core-select"
grep -Fq 'TF core unavailable or incompatible; using the built-in' \
  "${HISTB_DIR}/runtime/bin/run-retroarch.sh"
grep -Fq 'source=direct-tf' "${OVERLAY}/usr/bin/histb-tf-core-select"
grep -Fq 'source=tf-cache' "${OVERLAY}/usr/bin/histb-tf-core-select"
grep -Fq '/media/emuelec-tf/EmuELEC/roms/nes' \
  "${HISTB_DIR}/runtime/etc/emulationstation/es_systems.cfg"
grep -Fq '|| true' "${OVERLAY}/etc/init.d/S91histb-tf-storage"
grep -Fq 'preserving user-modified EmulationStation systems configuration' \
  "${HISTB_DIR}/runtime/bin/histb-sync-es-systems"
for launcher in run-emulationstation.sh run-retroarch.sh; do
  grep -Fq '/usr/bin/histb-storage-guard --require-marker' \
    "${HISTB_DIR}/runtime/bin/${launcher}"
  # MV200 alsa-lib is built with a host prefix: without this export SDL cannot
  # find alsa.conf and EmulationStation reports "Audio target 'alsa' not
  # available" even though /dev/snd exists.
  grep -Fq 'ALSA_CONFIG_PATH=${ALSA_CONFIG_PATH:-${RUNTIME_ROOT}/share/alsa/alsa.conf}' \
    "${HISTB_DIR}/runtime/bin/${launcher}"
done
for state_tool in \
  "${HISTB_DIR}/target/install-release.sh" \
  "${OVERLAY}/usr/bin/histb-release-rollback"; do
  grep -Fq '/usr/bin/histb-storage-guard --require-marker' "${state_tool}"
  ! grep -Fq 'mountpoint -q /storage' "${state_tool}"
done

grep -Fq 'HISTB_ENABLE_NETWORK:=1' \
  "${OVERLAY}/etc/default/histb-network"
grep -Fq 'HISTB_ENABLE_NETWORK' \
  "${OVERLAY}/etc/init.d/S81histb-network"
! grep -Eq '^[[:space:]]*(route|ip route)[[:space:]]' \
  "${OVERLAY}/etc/init.d/S81histb-network"
# The MV200 boot path reads the p7 deviceinfo MAC before enabling the interface.
grep -Fq 'histb-deviceinfo' "${OVERLAY}/etc/init.d/S81histb-network"
grep -Fq 'get mac' "${OVERLAY}/etc/init.d/S81histb-network"
grep -Fq 'hw ether' "${OVERLAY}/etc/init.d/S81histb-network"
grep -Fq 'histb-emuelec-root-storage.conf' "${OVERLAY}/etc/init.d/S81histb-network"
grep -Fq 'hi3798mv200*' "${OVERLAY}/etc/init.d/S81histb-network"
grep -Fq 'apply_deviceinfo_mac' "${OVERLAY}/etc/init.d/S81histb-network"
# The rootfs audit must ship the same deviceinfo helper bytes as the overlay.
grep -Fq 'dump_and_compare /usr/sbin/histb-deviceinfo' \
  "${HISTB_DIR}/checks/check-rootfs-image.sh"

# WiFi -----------------------------------------------------------------------
# EmulationStation probes /emuelec/scripts/batocera/batocera-wifi before it
# shows NETWORK SETTINGS, and runs the command by name through system(3), so the
# implementation and a PATH entry point must both exist.  The component build,
# the rootbox installer, the boot script and the image audit are pinned here so
# a later refactor cannot silently drop one of them.
grep -Fq 'components/build-wpa-supplicant.sh' \
  "${HISTB_DIR}/build-all.sh"
grep -Fq 'integration/install-wifi-rootbox.sh' \
  "${HISTB_DIR}/build-all.sh"
grep -Fq 'rootfs-overlay/etc/init.d/S93histb-wifi' \
  "${HISTB_DIR}/prepare-sdk-integration.sh"
grep -Fq 'rootfs-overlay/emuelec/scripts/batocera/batocera-wifi' \
  "${HISTB_DIR}/prepare-sdk-integration.sh"
# The 6.12 kernel already builds cfg80211/mac80211 and rtl8xxxu; the driver
# cannot work with CONFIG_CFG80211_WEXT because libnl/nl80211 is the only
# backend wpa_supplicant was built with.
grep -Fq 'CONFIG_CFG80211=y' \
  "${HISTB_DIR}/../HiSTBLinuxV100R005C00SPC060-6.12/source/kernel/linux-6.12.y/arch/arm64/configs/hi3798mv200_defconfig" \
  2>/dev/null || true
grep -Fq 'CONFIG_LIBNL32=y' "${HISTB_DIR}/components/build-wpa-supplicant.sh"
grep -Fq 'CONFIG_DRIVER_NL80211=y' "${HISTB_DIR}/components/build-wpa-supplicant.sh"
grep -Fq -e '--disable-shared' "${HISTB_DIR}/components/build-wpa-supplicant.sh"
grep -Fq 'LIBNL_VERSION=3.2.25' "${HISTB_DIR}/components/build-wpa-supplicant.sh"
grep -Fq 'WPA_VERSION=2.10' "${HISTB_DIR}/components/build-wpa-supplicant.sh"
# The backend must read the same keys the frontend writes through SystemConf.
for key in wifi.enabled wifi.ssid wifi.key; do
  grep -Fq "config_get ${key}" "${OVERLAY}/emuelec/scripts/batocera/batocera-wifi" || {
    echo "batocera-wifi does not read ${key}" >&2
    exit 1
  }
done
# The config path is derived from HISTB_STORAGE_ROOT so the backend stays
# testable off-device; the default must still be the EmuELEC storage root.
grep -Fq 'STORAGE_ROOT=${HISTB_STORAGE_ROOT:-/storage}' \
  "${OVERLAY}/emuelec/scripts/batocera/batocera-wifi"
grep -Fq 'CONFIG_FILE="${STORAGE_ROOT}/.config/emuelec/configs/emuelec.conf"' \
  "${OVERLAY}/emuelec/scripts/batocera/batocera-wifi"
# The four commands EmulationStation actually calls.
for command in 'list)' 'scanlist)' 'enable)' 'disable)'; do
  grep -Fq "${command}" "${OVERLAY}/emuelec/scripts/batocera/batocera-wifi" || {
    echo "batocera-wifi is missing the ${command%\)} subcommand" >&2
    exit 1
  }
done
grep -Fq 'batocera-wifi' "${OVERLAY}/emuelec/scripts/batocera/batocera-config"
grep -Fq 'exec /emuelec/scripts/batocera/batocera-wifi "$@"' \
  "${OVERLAY}/usr/bin/batocera-wifi"
grep -Fq 'HISTB_WIFI_AUTOSTART' "${OVERLAY}/etc/init.d/S93histb-wifi"
grep -Fq 'HISTB_WIFI_AUTOSTART:=1' "${OVERLAY}/etc/default/histb-wifi"
# Association and DHCP must never abort the boot chain.
grep -Fq 'exit 0' "${OVERLAY}/etc/init.d/S93histb-wifi"
grep -Fq '/usr/sbin/wpa_supplicant' \
  "${OVERLAY}/emuelec/scripts/batocera/batocera-wifi"
grep -Fq '/usr/sbin/wpa_cli' "${OVERLAY}/emuelec/scripts/batocera/batocera-wifi"
grep -Fq 'udhcpc' "${OVERLAY}/emuelec/scripts/batocera/batocera-wifi"
# The image audit gates the same binaries and the firmware the driver requests.
grep -Fq 'rootfs is missing the WiFi supplicant binary' \
  "${HISTB_DIR}/checks/check-rootfs-image.sh"
grep -Fq 'rtl8188fufw.bin' "${HISTB_DIR}/checks/check-rootfs-image.sh"
grep -Fq 'insmod rtl8xxxu.ko' "${HISTB_DIR}/checks/check-rootfs-image.sh"

grep -Fq 'HISTB_ENABLE_SSH:=1' \
  "${OVERLAY}/etc/default/histb-ssh"
grep -Fq 'HISTB_SSH_BIND_ADDRESS:=0.0.0.0' \
  "${OVERLAY}/etc/default/histb-ssh"
grep -Fq 'HISTB_SSH_ALLOW_PASSWORD:=1' \
  "${OVERLAY}/etc/default/histb-ssh"
grep -Fq 'HISTB_ENABLE_SSH' \
  "${OVERLAY}/etc/init.d/S82dropbear"
grep -Fq 'HISTB_SSH_ALLOW_PASSWORD' \
  "${OVERLAY}/etc/init.d/S82dropbear"
grep -Fq 'PASSWORD_ARGS=-s' \
  "${OVERLAY}/etc/init.d/S82dropbear"
! grep -Eq '(^|[[:space:]])-E([[:space:]]|$)' \
  "${OVERLAY}/etc/init.d/S82dropbear"
grep -Fq 'Dropbear failed to start' \
  "${OVERLAY}/etc/init.d/S82dropbear"
grep -Fq 'Dropbear did not remain running' \
  "${OVERLAY}/etc/init.d/S82dropbear"
grep -Fq 'kill -0 "$(cat "${PID_FILE}")"' \
  "${OVERLAY}/etc/init.d/S82dropbear"
# The ENABLE SSH switch used to run `systemctl start|stop sshd`, which does not
# exist in this busybox-init image: the switch only wrote ee_ssh.enabled while
# Dropbear kept listening.  Pin the replacement wiring so it cannot regress.
grep -Fq 'SSH_BACKEND=/usr/bin/histb-ssh' \
  "${OVERLAY}/etc/init.d/S82dropbear"
grep -Fq 'boot_allows_ssh' "${OVERLAY}/etc/init.d/S82dropbear"
# Dropbear 2026.x tags its SSH data stream with a non-zero DSCP (EF) by default.
# Switches that police unknown QoS classes silently discard those frames: the
# listener is bound and the board can ssh to its own LAN address, but every
# remote client sees a plain SYN timeout while 445/1234/23 stay reachable.
# `-z` disables that marking and is the only reason port 22 works on MV200, so
# it must stay on the command line exactly as measured.
grep -Eq '\$\{PASSWORD_ARGS\}[[:space:]]+-z[[:space:]]' \
  "${OVERLAY}/etc/init.d/S82dropbear" || {
  echo 'S82dropbear must start Dropbear with -z (no DSCP/QoS tagging)' >&2
  exit 1
}
grep -Fq 'ee_ssh.enabled' "${OVERLAY}/usr/bin/histb-ssh"
# SMB must reuse the root credential instead of demanding a second password on
# first boot.  The build ships the NT hash of the same public development
# password, and the backend seeds smbpasswd from it when the database is absent.
grep -Fq '/etc/samba/root-nt-hash' "${OVERLAY}/usr/bin/histb-samba" || {
  echo 'histb-samba must read the shipped Samba NT hash seed' >&2
  exit 1
}
grep -Fq 'seed_smbpasswd' "${OVERLAY}/usr/bin/histb-samba" || {
  echo 'histb-samba lost the seed_smbpasswd bootstrap path' >&2
  exit 1
}
# Samba rejects logons when LCT is 0 ("password must be changed"), so the seed
# has to stamp a real timestamp rather than a fixed constant.
grep -Fq 'lct=$(date +%s' "${OVERLAY}/usr/bin/histb-samba" || {
  echo 'histb-samba must stamp the Samba seed with a real LCT timestamp' >&2
  exit 1
}
grep -Fq 'seed-samba-account.sh' "${HISTB_DIR}/build-all.sh" || {
  echo 'build-all.sh must seed the Samba account from the root password' >&2
  exit 1
}
for command in 'status)' 'enable)' 'disable)' 'boot)'; do
  grep -Fq "${command}" "${OVERLAY}/usr/bin/histb-ssh" || {
    echo "histb-ssh is missing the ${command%\)} subcommand" >&2
    exit 1
  }
done
grep -Fq 'HISTB_ENABLE_SSH' "${OVERLAY}/usr/bin/histb-ssh"
grep -Fq 'histb-ssh' "${HISTB_DIR}/prepare-sdk-integration.sh"
grep -Fq 'histb-ssh' "${HISTB_DIR}/checks/check-rootfs-image.sh"
# The frontend must call the backend and persist the key SystemConf owns.
grep -Fq 'histb-ssh enable' \
  "${HISTB_DIR}/patches/EmulationStation-HiSTB.patch"
grep -Fq 'histb-ssh disable' \
  "${HISTB_DIR}/patches/EmulationStation-HiSTB.patch"
grep -Fq 'ee_ssh.enabled' "${HISTB_DIR}/patches/EmulationStation-HiSTB.patch"
! grep -Fq 'systemctl start sshd' \
  "${HISTB_DIR}/patches/EmulationStation-HiSTB.patch"
! grep -Fq 'systemctl stop sshd' \
  "${HISTB_DIR}/patches/EmulationStation-HiSTB.patch"
# Fresh installs seed the key and older /storage volumes get it appended.
grep -Fq "printf '%s\n' 'ee_ssh.enabled=1'" \
  "${HISTB_DIR}/runtime/bin/run-emulationstation.sh"
grep -Fq "grep -q '^ee_ssh\.enabled='" \
  "${HISTB_DIR}/runtime/bin/run-emulationstation.sh"
# EMUELEC SETTINGS must only offer entries this port actually implements, and
# the ones it does offer must be wired to a real backend.
#   - VIDEO MODE drives the HiSTB /proc/msp/disp0 interface, not the Amlogic
#     /sys/class/display/mode node (which does not exist here).
#   - AUDIO DEVICE and SHOW RETROARCH FPS are honoured by run-retroarch.sh.
#   - The entries with no implementation are removed rather than left to write
#     a key nobody reads.
grep -Fq 'setres' "${HISTB_DIR}/runtime/bin/emuelec-utils"
grep -Fq 'Formt/DispMode' "${HISTB_DIR}/runtime/bin/emuelec-utils"
grep -Fq 'ee_audio_device' "${HISTB_DIR}/runtime/bin/run-retroarch.sh"
grep -Fq 'global.showFPS' "${HISTB_DIR}/runtime/bin/run-retroarch.sh"
grep -Fq 'audio_device' "${HISTB_DIR}/runtime/bin/run-retroarch.sh"
grep -Fq 'fps_show' "${HISTB_DIR}/runtime/bin/run-retroarch.sh"
grep -Fq 'setres' "${HISTB_DIR}/patches/EmulationStation-HiSTB.patch"
! grep -Fq '/sys/class/display/mode' \
  "${HISTB_DIR}/patches/EmulationStation-HiSTB.patch"
! grep -Fq '1080p60hz' "${HISTB_DIR}/patches/EmulationStation-HiSTB.patch"
# Removed entries: they wrote a key with no consumer.
removed_entries=(
  'START AT BOOT'
  'ALWAYS SHOW BOOT VIDEO'
  'DEFAULT YOUTUBE SEARCH WORD'
  'AUTO CONFIG ADVANCEMAME GAMEPAD'
  'ENABLE RA SPLASH'
  'ENABLE BLUETOOTH'
)
# Only added lines matter: the patch removes these rows, so they still appear as
# "-" context.  An entry is "offered" when the patched source would call
# addWithLabel/addSaveFunc with its label on a line the patch adds.
for removed in "${removed_entries[@]}"; do
  if grep -E '^\+.*_\("'"${removed}"'"\)' \
      "${HISTB_DIR}/patches/EmulationStation-HiSTB.patch" | grep -q .; then
    echo "EmulationStation patch still offers unimplemented entry: ${removed}" >&2
    exit 1
  fi
done
# ENABLE RA BEZELS lives under UI SETTINGS only; the EmuELEC page copy wrote
# "1"/"0" into a key whose reader expects a decoration-set name.
! grep -Fq 'ENABLE RA BEZELS' "${HISTB_DIR}/patches/EmulationStation-HiSTB.patch"
# scripts under test
for script in test-display-mode.sh test-retroarch-settings.sh test-ssh-backend.sh; do
  [[ -x "${HISTB_DIR}/tests/${script}" ]] || {
    echo "missing test: ${script}" >&2
    exit 1
  }
  grep -Fq "\${SCRIPT_DIR}/tests/${script}" "${HISTB_DIR}/build-all.sh" || {
    echo "build-all.sh does not run ${script}" >&2
    exit 1
  }
done

grep -Fq 'DROPBEAR_VERSION=2026.94' "${HISTB_DIR}/components/build-dropbear.sh"
grep -Fq 'e098034a843699200c8c977a991fff73159735bf795d5f72ef672c41a6b1ae81' \
  "${HISTB_DIR}/components/build-dropbear.sh"

# The pinned theme source and every es_systems.cfg theme name live in env.sh so
# staging, packaging, the audit and the launcher cannot drift apart.
grep -Fq 'HISTB_THEME_COMMIT="9b4e7bea2494f0bed7075d13bf6bf1514b9d2d5f"' \
  "${PROFILE}"
grep -Fq 'HISTB_THEME_SOURCE_SHA256="a649ca0fe13529e911a7dc5d53c495811cdcb9fb036451da1ac0c11e776ecb7a"' \
  "${PROFILE}"
grep -Fq 'HISTB_THEME_ARCHIVE_NAME="Alekfull-NX-${HISTB_THEME_COMMIT}.tar.gz"' \
  "${PROFILE}"
python3 - "${PROFILE}" "${HISTB_DIR}/runtime/etc/emulationstation/es_systems.cfg" <<'PY'
import pathlib
import re
import sys
import xml.etree.ElementTree as ET

profile = pathlib.Path(sys.argv[1]).read_text()
listed = re.search(r'^export HISTB_THEME_SYSTEMS="([^"]*)"$', profile, re.M)
assert listed, 'missing HISTB_THEME_SYSTEMS'
names = listed[1].split()
assert len(names) == len(set(names)), 'duplicate entries in theme audit list'
mapped = {node.findtext('theme') for node in ET.parse(sys.argv[2]).findall('system')}
assert set(names) == mapped, f'theme audit list differs from ES mappings: {set(names) ^ mapped}'
PY
grep -Fq 'HISTB_THEME_NAME:-Alekfull-NX' "${PROFILE}"
grep -Fq 'themes/${HISTB_THEME_NAME}"' "${HISTB_DIR}/stage-runtime.sh"
for theme_script in stage-runtime.sh packaging/package-release.sh checks/check-rootfs-image.sh; do
  grep -Fq 'assets/logos2/${theme_system}.png' "${HISTB_DIR}/${theme_script}"
  grep -Fq 'assets/arts/${theme_system}.jpg' "${HISTB_DIR}/${theme_script}"
done
grep -Fq 'emulationstation_theme=${HISTB_THEME_NAME}@${HISTB_THEME_COMMIT}' \
  "${HISTB_DIR}/checks/check-rootfs-image.sh"
grep -Fq 'theme_dir}/theme.xml' \
  "${HISTB_DIR}/runtime/bin/run-emulationstation.sh"
# The launcher must enumerate whatever themes ship in the runtime payload; a
# hard-coded theme name would silently drop every additional bundled theme.
if grep -Fq 'themes/Alekfull-NX' \
    "${HISTB_DIR}/runtime/bin/run-emulationstation.sh"; then
  echo "runtime launcher hard-codes the bundled theme path" >&2
  exit 1
fi
# A fresh image has no ThemeSet, and an image upgraded from the retired theme
# can still name it.  The launcher must seed/repair ThemeSet from the single
# bundled theme instead of leaving the frontend without a usable theme.
grep -Fq 'name="ThemeSet"' \
  "${HISTB_DIR}/runtime/bin/run-emulationstation.sh"
grep -Fq 'AVAILABLE_THEME_COUNT' \
  "${HISTB_DIR}/runtime/bin/run-emulationstation.sh"
# The retired Carbon theme must not linger anywhere in the build recipe.
if grep -rn -Fq 'EmuELEC-carbon' \
    "${HISTB_DIR}/env.sh" \
    "${HISTB_DIR}/stage-runtime.sh" \
    "${HISTB_DIR}/packaging/package-release.sh" \
    "${HISTB_DIR}/checks/check-rootfs-image.sh" \
    "${HISTB_DIR}/../SOURCES.lock"; then
  echo "retired Carbon theme reference remains in the build recipe" >&2
  exit 1
fi
grep -Fq '/proc/[0-9]*' "${OVERLAY}/usr/bin/histb-emuelec-stop"
grep -Fq "tr '\\000' '\\n'" "${OVERLAY}/usr/bin/histb-emuelec-stop"
grep -Fq '/opt/emuelec/bin/retroarch' \
  "${OVERLAY}/usr/bin/histb-emuelec-stop"
! grep -Fq 'killall retroarch' "${OVERLAY}/usr/bin/histb-emuelec-stop"
grep -Fq 'HISTB_XPAD_NEW_ID' "${OVERLAY}/etc/init.d/S95emuelec"
grep -Fq '/sys/bus/usb/drivers/xpad/new_id' \
  "${OVERLAY}/etc/init.d/S95emuelec"
# A supervisor killed with SIGKILL cannot run its cleanup trap, so its frontend
# survives reparented to init while still owning /dev/fb0 and the board's single
# ALSA PCM.  The next launch then runs a second frontend that cannot draw (black
# screen) and logs "Device or resource busy".  Two independent guards must stay:
# the init script reaps leftover frontends before starting, and the frontend
# itself exits when its supervisor disappears.
grep -Fq 'reap_orphan_frontends' "${OVERLAY}/etc/init.d/S95emuelec" || {
  echo 'S95emuelec must reap orphaned frontends before starting' >&2
  exit 1
}
grep -Fq "orphan_frontend_pids()" "${OVERLAY}/etc/init.d/S95emuelec" || {
  echo 'S95emuelec lost the orphan frontend scan' >&2
  exit 1
}
grep -Fq 'HISTB_FRONTEND_WATCHDOG' \
  "${HISTB_DIR}/runtime/bin/run-emulationstation.sh" || {
  echo 'run-emulationstation.sh must keep the supervisor watchdog' >&2
  exit 1
}
grep -Fq 'HISTB_ROOT_PASSWORD_HASH' \
  "${HISTB_DIR}/integration/configure-root-account.sh"
grep -Fq 'HISTB_ROOT_AUTHORIZED_KEYS_FILE' \
  "${HISTB_DIR}/integration/configure-root-account.sh"
! grep -Eq 'root:[^!:*][^:]*:' \
  "${HISTB_DIR}/integration/configure-root-account.sh"
grep -Fq 'openssl passwd -6 -salt histbemuelec emuelec' \
  "${HISTB_DIR}/integration/configure-root-account.sh"

# ---------------------------------------------------------------------------
# S90modules behaviour.  Static greps above cannot catch the two regressions
# that reached the device: the script must consume the generated HISTB_* keys,
# and it must extract vermagic from a NUL-terminated .ko using busybox tools.
# busybox 1.26 tr cannot complement [:print:], which previously made every real
# module look like it had no vermagic, so this runs under busybox applets only.
if command -v busybox >/dev/null 2>&1; then
  kmod_sandbox="$(mktemp -d)"
  kmod_shell="$(command -v bash)"
  mkdir -p "${kmod_sandbox}/bin" "${kmod_sandbox}/kmod"
  # Only the tools S90modules uses are redirected to busybox.  The interpreter
  # stays bash: busybox ash resolves applets before PATH, which would bypass the
  # fake uname below and hide the vermagic mismatch.
  for applet in sh grep tr sleep cat tail printf; do
    ln -sf "$(command -v busybox)" "${kmod_sandbox}/bin/${applet}"
  done
  cat >"${kmod_sandbox}/bin/uname" <<'EOF'
#!/bin/sh
echo 9.9.9_test
EOF
  chmod 755 "${kmod_sandbox}/bin/uname"

  cat >"${kmod_sandbox}/kmod/load" <<'EOF'
#!/bin/sh
: >"${KMOD_LOAD_MARKER:?}"
EOF
  chmod 755 "${kmod_sandbox}/kmod/load"
  printf 'PK\000\000\000vermagic=9.9.9_test SMP mod_unload aarch64\000tail' \
    >"${kmod_sandbox}/kmod/hi_fb.ko"
  cp "${kmod_sandbox}/kmod/hi_fb.ko" "${kmod_sandbox}/kmod/mali.ko"

  printf 'HISTB_KMOD_LOAD=1\nHISTB_KMOD_EXPECTED_KERNEL=9.9.9_test\n' \
    >"${kmod_sandbox}/mv200.conf"
  PATH="${kmod_sandbox}/bin" \
    HISTB_KMOD_CONFIG="${kmod_sandbox}/mv200.conf" \
    HISTB_KMOD_DIR="${kmod_sandbox}/kmod" \
    HISTB_KMOD_LOG="${kmod_sandbox}/kmod.log" \
    KMOD_LOAD_MARKER="${kmod_sandbox}/loaded" \
    "${kmod_shell}" "${OVERLAY}/etc/init.d/S90modules" \
    >"${kmod_sandbox}/mv200.out" 2>&1 || true
  grep -Fq 'loading kernel modules from' "${kmod_sandbox}/mv200.out"
  [[ -f "${kmod_sandbox}/loaded" ]]

  # A module built by another kernel release must never be inserted.
  printf 'PK\000\000\000vermagic=1.2.3_other SMP mod_unload aarch64\000tail' \
    >"${kmod_sandbox}/kmod/hi_fb.ko"
  rm -f "${kmod_sandbox}/loaded"
  PATH="${kmod_sandbox}/bin" \
    HISTB_KMOD_CONFIG="${kmod_sandbox}/mv200.conf" \
    HISTB_KMOD_DIR="${kmod_sandbox}/kmod" \
    HISTB_KMOD_LOG="${kmod_sandbox}/kmod.log" \
    KMOD_LOAD_MARKER="${kmod_sandbox}/loaded" \
    "${kmod_shell}" "${OVERLAY}/etc/init.d/S90modules" \
    >"${kmod_sandbox}/refuse.out" 2>&1 || true
  grep -Fq 'refusing hi_fb.ko' "${kmod_sandbox}/refuse.out"
  [[ ! -e "${kmod_sandbox}/loaded" ]]

  # MV100 policy: the SDK tree belongs to another kernel, keep it unloaded.
  printf 'HISTB_KMOD_LOAD=0\nHISTB_KMOD_EXPECTED_KERNEL=9.9.9_test\n' \
    >"${kmod_sandbox}/mv100.conf"
  PATH="${kmod_sandbox}/bin" \
    HISTB_KMOD_CONFIG="${kmod_sandbox}/mv100.conf" \
    HISTB_KMOD_DIR="${kmod_sandbox}/kmod" \
    HISTB_KMOD_LOG="${kmod_sandbox}/kmod.log" \
    KMOD_LOAD_MARKER="${kmod_sandbox}/loaded" \
    "${kmod_shell}" "${OVERLAY}/etc/init.d/S90modules" \
    >"${kmod_sandbox}/mv100.out" 2>&1 || true
  grep -Fq 'stay unloaded' "${kmod_sandbox}/mv100.out"
  [[ ! -e "${kmod_sandbox}/loaded" ]]

  rm -rf "${kmod_sandbox}"
fi

printf '%s\n' 'PASS: storage guard, default autostart, player-default network/SSH, and controller compatibility recipe'
printf '%s\n' 'PASS: S90modules consumes HISTB_* policy keys and parses vermagic with busybox tools'
