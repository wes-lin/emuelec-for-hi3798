#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=env.sh
source "${SCRIPT_DIR}/env.sh" >/dev/null

OVERLAY="${HISTB_WORK_ROOT}/artifacts/overlay/opt/emuelec"
RUNTIME_SOURCE="${SCRIPT_DIR}/runtime"
# Retire optional download helpers from reused application overlays. Only
# explicit files under the verified staging root may be removed.
case "${OVERLAY}" in
  "${HISTB_WORK_ROOT}/artifacts/overlay/opt/emuelec") ;;
  *) echo "unsafe runtime staging path: ${OVERLAY}" >&2; exit 1 ;;
esac
for retired_file in bin/histb-fetch bin/histb-openlist bin/batocera-store \
                    etc/histb-store.conf etc/histb-store.conf.example; do
  retired_path="${OVERLAY}/${retired_file}"
  if [[ -d "${retired_path}" && ! -L "${retired_path}" ]]; then
    echo "unexpected directory at retired helper path: ${retired_path}" >&2
    exit 1
  fi
  rm -f -- "${retired_path}"
done
EGL_ARTIFACTS="${HISTB_WORK_ROOT}/artifacts/egl-smoke"
AUTOCONFIG_REPO="${HISTB_WORK_ROOT}/cache/sources/retroarch-joypad-autoconfig.git"
AUTOCONFIG_COMMIT="033151045d378b64e712a92592467800d7924227"
CORE_INFO_COMMIT="f8c1149c628c13be63a6ea605f49f0a94fec1421"
CORE_INFO_ARCHIVE="${HISTB_WORK_ROOT}/cache/sources/libretro-core-info-${CORE_INFO_COMMIT}.tar.gz"
CORE_INFO_SHA256="0dbe5fd3a0b8a56b6c487b5c64e4258cb12a093d086c3c51220b514bf69e4344"
CORE_INFO_WORK="${HISTB_WORK_ROOT}/build/libretro-core-info"
CONTROLLER_DB_COMMIT="af76f5b56a180aabf3553a8b2b1c0bb7022a3274"
CONTROLLER_DB_ARCHIVE="${HISTB_WORK_ROOT}/cache/sources/SDL_GameControllerDB-${CONTROLLER_DB_COMMIT}.tar.gz"
CONTROLLER_DB_SHA256="b3fd72a383bf03077164ee4619d56836f91458e1df8a1675e1489b8396c74e8f"
CONTROLLER_DB_WORK="${HISTB_WORK_ROOT}/build/SDL_GameControllerDB"
# The bundled theme is pinned in env.sh so the staging gate, the package gate,
# the image audit and the tests cannot drift apart.  Upstream also ships 720p
# and 540p art sets plus two extra system-view variants; this port drops them
# because the MV200 rootfs has no budget for the duplicate art, and repoints
# the "detailed" gamelist view at the base 1080p art instead.  The change is
# recorded in the staged HISTB-CHANGES.txt, as the theme licence requires.
THEME_ARCHIVE="${HISTB_WORK_ROOT}/cache/sources/${HISTB_THEME_ARCHIVE_NAME}"
THEME_SHA256="${HISTB_THEME_SOURCE_SHA256}"
THEME_WORK="${HISTB_WORK_ROOT}/build/es-theme-Alekfull-NX"
THEME_SOURCE_NAME="Alekfull-NX-${HISTB_THEME_COMMIT}"
# Installed theme directory name comes from env.sh so the package gate and the
# image audit always inspect the very same path this script created.
THEME_DEST="${OVERLAY}/share/emulationstation/themes/${HISTB_THEME_NAME}"
CORE_NAMES=(
  fceumm gambatte gpsp mgba melonds picodrive snes9x2010 mednafen_pce_fast
  pcsx_rearmed fbneo mame2003_plus
)
if [[ "${HISTB_TARGET}" == mv200 ]]; then
  CORE_NAMES+=(flycast_naomi parallel_n64)
fi
# This Flycast build uses port-owned metadata files. Other cores must come from the
# pinned archive: a missing file there is a recipe drift, not a fallback case.
CORE_INFO_OVERRIDE="${SCRIPT_DIR}/core-info"
# libcurl is pinned to --with-ca-bundle=/storage/ee/config/cacert.pem at build
# time, so the runtime needs a bundle it can install into the writable state
# tree.  Pinned here so staging, packaging and the image audit cannot drift.
CA_BUNDLE_SOURCE="${SCRIPT_DIR}/certs/cacert.pem"
CA_BUNDLE_SHA256="15c6277372c2d5818a73264405d85b6209e72760cd9499df397c79f98a0dccac"

if [[ ! -f "${CA_BUNDLE_SOURCE}" ]]; then
  echo "missing pinned CA bundle: ${CA_BUNDLE_SOURCE}" >&2
  exit 1
fi
if ! printf '%s  %s\n' "${CA_BUNDLE_SHA256}" "${CA_BUNDLE_SOURCE}" |
    sha256sum --check --status; then
  echo "CA bundle checksum mismatch: ${CA_BUNDLE_SOURCE}" >&2
  exit 1
fi
if ! grep -q "BEGIN CERTIFICATE" "${CA_BUNDLE_SOURCE}"; then
  echo "CA bundle holds no certificates: ${CA_BUNDLE_SOURCE}" >&2
  exit 1
fi

if [[ ! -d "${AUTOCONFIG_REPO}/.git" ]] ||
   ! git -C "${AUTOCONFIG_REPO}" cat-file -e "${AUTOCONFIG_COMMIT}^{commit}" 2>/dev/null; then
  echo "missing pinned RetroArch joypad profiles: ${AUTOCONFIG_REPO}@${AUTOCONFIG_COMMIT}" >&2
  exit 1
fi

for required in \
    "${OVERLAY}/bin/emulationstation" \
    "${OVERLAY}/bin/retroarch" \
    "${OVERLAY}/bin/histb-sdl2-smoke" \
    "${EGL_ARTIFACTS}/histb-egl-smoke" \
    "${EGL_ARTIFACTS}/histb-egl-gles1-smoke"; do
  if [[ ! -f "${required}" ]]; then
    echo "missing runtime input: ${required}" >&2
    exit 1
  fi
done
for core in "${CORE_NAMES[@]}"; do
  required="${OVERLAY}/lib/libretro/${core}_libretro.so"
  if [[ ! -f "${required}" ]]; then
    echo "missing runtime core: ${required}" >&2
    exit 1
  fi
done
core_count="$(find "${OVERLAY}/lib/libretro" -maxdepth 1 -type f \
  -name '*_libretro.so' | wc -l)"
[[ "${core_count}" = "${#CORE_NAMES[@]}" ]] || {
  echo "unexpected staged libretro core count: ${core_count}" >&2
  exit 1
}

[[ -f "${CORE_INFO_ARCHIVE}" ]] || {
  echo "missing pinned libretro core-info archive: ${CORE_INFO_ARCHIVE}" >&2
  exit 1
}
printf '%s  %s\n' "${CORE_INFO_SHA256}" "${CORE_INFO_ARCHIVE}" |
  sha256sum --check --status || {
    echo "libretro core-info checksum mismatch" >&2
    exit 1
  }
case "${CORE_INFO_WORK}" in
  "${HISTB_WORK_ROOT}/build/"*) rm -rf -- "${CORE_INFO_WORK}" ;;
  *) echo "unsafe core-info work path: ${CORE_INFO_WORK}" >&2; exit 1 ;;
esac
mkdir -p "${CORE_INFO_WORK}"
tar -xzf "${CORE_INFO_ARCHIVE}" -C "${CORE_INFO_WORK}"
CORE_INFO_SOURCE="${CORE_INFO_WORK}/libretro-core-info-${CORE_INFO_COMMIT}"

[[ -f "${CONTROLLER_DB_ARCHIVE}" ]] || {
  echo "missing pinned SDL controller database archive: ${CONTROLLER_DB_ARCHIVE}" >&2
  exit 1
}
printf '%s  %s\n' "${CONTROLLER_DB_SHA256}" "${CONTROLLER_DB_ARCHIVE}" |
  sha256sum --check --status || {
    echo "SDL controller database checksum mismatch" >&2
    exit 1
  }
case "${CONTROLLER_DB_WORK}" in
  "${HISTB_WORK_ROOT}/build/"*) rm -rf -- "${CONTROLLER_DB_WORK}" ;;
  *) echo "unsafe controller database work path: ${CONTROLLER_DB_WORK}" >&2; exit 1 ;;
esac
mkdir -p "${CONTROLLER_DB_WORK}"
tar -xzf "${CONTROLLER_DB_ARCHIVE}" -C "${CONTROLLER_DB_WORK}"
CONTROLLER_DB_SOURCE="${CONTROLLER_DB_WORK}/mdqinc-SDL_GameControllerDB-af76f5b"
[[ -f "${CONTROLLER_DB_SOURCE}/gamecontrollerdb.txt" && \
   -f "${CONTROLLER_DB_SOURCE}/LICENSE" ]] || {
  echo "SDL controller database archive lacks data or license" >&2
  exit 1
}
awk '
  /^[[:space:]]*($|#)/ { next }
  /^xinput,[^,]+,/ { next }
  {
    comma=index($0, ","); guid=substr($0, 1, comma - 1)
    if (comma > 1 && length(guid) == 32 && guid !~ /[^0-9a-fA-F]/ &&
        substr($0, comma + 1) ~ /^[^,]+,/) {
      mappings++; if (index($0, "platform:Linux") != 0) linux++; next
    }
  }
  { bad=1 }
  END { exit (bad || mappings == 0 || linux == 0) ? 1 : 0 }
' "${CONTROLLER_DB_SOURCE}/gamecontrollerdb.txt" || {
  echo "pinned SDL controller database failed syntax validation" >&2
  exit 1
}

[[ -f "${THEME_ARCHIVE}" ]] || {
  echo "missing pinned EmulationStation theme archive: ${THEME_ARCHIVE}" >&2
  exit 1
}
printf '%s  %s\n' "${THEME_SHA256}" "${THEME_ARCHIVE}" |
  sha256sum --check --status || {
    echo "EmulationStation theme checksum mismatch" >&2
    exit 1
  }
if ! tar -tzf "${THEME_ARCHIVE}" | awk -v prefix="${THEME_SOURCE_NAME}/" '
  index($0, prefix) != 1 || $0 ~ /(^|\/)\.\.($|\/)/ { bad=1 }
  END { exit bad ? 1 : 0 }
'; then
  echo "EmulationStation theme archive contains an unsafe path" >&2
  exit 1
fi
case "${THEME_WORK}" in
  "${HISTB_WORK_ROOT}/build/"*) rm -rf -- "${THEME_WORK}" ;;
  *) echo "unsafe theme work path: ${THEME_WORK}" >&2; exit 1 ;;
esac
mkdir -p "${THEME_WORK}"
tar -xzf "${THEME_ARCHIVE}" -C "${THEME_WORK}"
THEME_SOURCE="${THEME_WORK}/${THEME_SOURCE_NAME}"
[[ -f "${THEME_SOURCE}/theme.xml" ]] || {
  echo "theme archive is missing its top-level theme.xml" >&2
  exit 1
}
# Alekfull-NX has distinct PGM2 artwork but only one IGS PGM logo.
if [[ ! -f "${THEME_SOURCE}/assets/logos2/pgm2.png" ]]; then
  install -m 0644 "${THEME_SOURCE}/assets/logos2/pgm.png" \
    "${THEME_SOURCE}/assets/logos2/pgm2.png"
fi
# Every <theme> name used by es_systems.cfg must resolve to an independent
# asset path; arcade/fbneo/mame deliberately map to different assets.
for theme_system in ${HISTB_THEME_SYSTEMS}; do
  for theme_asset in "assets/logos2/${theme_system}.png" \
                     "assets/arts/${theme_system}.jpg"; do
    [[ -f "${THEME_SOURCE}/${theme_asset}" ]] || {
      echo "theme is missing ${theme_asset} (system ${theme_system})" >&2
      exit 1
    }
  done
done
# Shrink the payload and keep the "detailed" gamelist view functional: upstream
# points that view at the 540p art set, which this port does not ship.
grep -Fq './assets/arts/540p/${system.theme}.jpg' "${THEME_SOURCE}/theme.xml" || {
  echo "unexpected theme.xml layout: detailed view 540p path not found" >&2
  exit 1
}
sed -i 's|\./assets/arts/540p/\${system\.theme}\.jpg|./assets/arts/${system.theme}.jpg|' \
  "${THEME_SOURCE}/theme.xml"
if grep -Fq './assets/arts/540p/' "${THEME_SOURCE}/theme.xml"; then
  echo "theme.xml still references the removed 540p art set" >&2
  exit 1
fi
rm -rf -- "${THEME_SOURCE}/assets/arts/540p" \
          "${THEME_SOURCE}/assets/arts/720p" \
          "${THEME_SOURCE}/systemview/hd.xml" \
          "${THEME_SOURCE}/systemview/540p.xml"
# EmulationStation prefers a theme-provided splash.xml over its built-in
# DEFAULT_SPLASH_IMAGE.  Drop the theme splash so the EmuELEC-branded
# bin/resources/splash_emuelec.svg is used; gamesplash.xml (the in-game
# loading screen) is intentionally kept.
rm -f -- "${THEME_SOURCE}/splash.xml"
if [[ -e "${THEME_SOURCE}/splash.xml" ]]; then
  echo "failed to remove the theme splash.xml override" >&2
  exit 1
fi
cat >"${THEME_SOURCE}/HISTB-CHANGES.txt" <<'EOF'
HiSTB port changes to the upstream Alekfull-NX theme
====================================================
Upstream: https://github.com/fagnerpc/Alekfull-NX
Pinned commit: 9b4e7bea2494f0bed7075d13bf6bf1514b9d2d5f

- Removed the unused assets/arts/720p and assets/arts/540p art sets, and the
  unreferenced systemview/hd.xml and systemview/540p.xml variants.
- Repointed the "detailed" gamelist view in theme.xml from
  ./assets/arts/540p/${system.theme}.jpg to ./assets/arts/${system.theme}.jpg.
- Removed splash.xml so EmulationStation shows the built-in EmuELEC splash
  screen (bin/resources/splash_emuelec.svg) instead of the theme splash art.
  gamesplash.xml is kept for the in-game loading screen.
- Reused the IGS PGM logo for PGM2, retaining upstream's separate PGM2 background.
Everything else, including the upstream readme.txt licence, is unmodified.
EOF

install -d "${OVERLAY}/bin" "${OVERLAY}/etc/emulationstation" \
  "${OVERLAY}/share/emulationstation/diagnostics" \
  "${OVERLAY}/share/retroarch/autoconfig" \
  "${OVERLAY}/share/libretro/info" "${OVERLAY}/share/sdl" \
  "${OVERLAY}/share/licenses/SDL_GameControllerDB"
install -m 0755 "${RUNTIME_SOURCE}/bin/histb-runtime-exec" \
  "${OVERLAY}/bin/histb-runtime-exec"
install -m 0755 "${RUNTIME_SOURCE}/bin/emuelec-utils" \
  "${OVERLAY}/bin/emuelec-utils"
install -m 0755 "${RUNTIME_SOURCE}/bin/run-emulationstation.sh" \
  "${OVERLAY}/bin/run-emulationstation.sh"
install -m 0755 "${RUNTIME_SOURCE}/bin/histb-sync-es-systems" \
  "${OVERLAY}/bin/histb-sync-es-systems"
install -m 0755 "${RUNTIME_SOURCE}/bin/histb-controller-db-select" \
  "${OVERLAY}/bin/histb-controller-db-select"
install -m 0755 "${RUNTIME_SOURCE}/bin/run-retroarch.sh" \
  "${OVERLAY}/bin/run-retroarch.sh"
if [[ "${HISTB_TARGET}" == mv200 ]]; then
  # ---- PPSSPP
  for required in bin/PPSSPPSDL bin/histb-fb-alpha share/ppsspp/assets/ppge_atlas.zim share/licenses/ppsspp/sources.json; do
    [[ -f "${OVERLAY}/${required}" ]] || { echo "missing PSP runtime: ${required}" >&2; exit 1; }
  done
  install -m 0755 "${RUNTIME_SOURCE}/bin/run-ppsspp.sh" "${OVERLAY}/bin/run-ppsspp.sh"
  install -d "${OVERLAY}/etc/ppsspp"
  install -m 0644 "${RUNTIME_SOURCE}/etc/ppsspp/"* "${OVERLAY}/etc/ppsspp/"

  # ---- Ports dispatcher (shared by every Ports entry)
  [[ -f "${RUNTIME_SOURCE}/bin/ports-launch.sh" ]] || {
    echo "missing Ports dispatcher: ${OVERLAY}/bin/ports-launch.sh" >&2
    exit 1
  }
  install -m 0755 "${RUNTIME_SOURCE}/bin/ports-launch.sh" "${OVERLAY}/bin/ports-launch.sh"

  # ---- SDLPAL (Sword and Fairy)
  for required in bin/sdlpal share/licenses/sdlpal/LICENSE share/licenses/sdlpal/BUILD-INFO; do
    [[ -f "${OVERLAY}/${required}" ]] || {
      echo "missing SDLPAL runtime input: ${OVERLAY}/${required}" >&2
      echo "run components/build-sdlpal.sh first" >&2
      exit 1
    }
  done

  # ---- reVC (Grand Theft Auto: Vice City), a self-contained port folder
  for required in share/ports/revc/reVC share/ports/revc/revc.sh \
                  share/ports/revc/lib/libSDL2-2.0.so.0 \
                  share/ports/revc/lib/libopenal.so.1 \
                  share/licenses/revc/BUILD-INFO; do
    [[ -f "${OVERLAY}/${required}" ]] || {
      echo "missing reVC runtime input: ${OVERLAY}/${required}" >&2
      echo "run components/build-revc.sh first" >&2
      exit 1
    }
  done

  # ---- NFS3 (Need for Speed III: Hot Pursuit), a self-contained port folder
  for required in share/ports/nfs3/nfs3 share/ports/nfs3/nfs3.run \
                  share/ports/nfs3/lib/libSDL2-2.0.so.0 \
                  share/ports/nfs3/lib/libasound.so.2 \
                  share/licenses/nfs3/BUILD-INFO; do
    [[ -f "${OVERLAY}/${required}" ]] || {
      echo "missing NFS3 runtime input: ${OVERLAY}/${required}" >&2
      echo "run components/build-nfs3.sh first" >&2
      exit 1
    }
  done
fi
# Share the exact base version with both old and current ES file interfaces.
install -m 0644 "${SCRIPT_DIR}/rootfs-overlay/usr/config/EE_VERSION" \
  "${OVERLAY}/etc/EE_VERSION"
install -m 0644 "${SCRIPT_DIR}/retroarch-histb.cfg" \
  "${OVERLAY}/etc/retroarch.cfg"
install -d "${OVERLAY}/share/certs"
install -m 0644 "${CA_BUNDLE_SOURCE}" "${OVERLAY}/share/certs/cacert.pem"
install -d "${OVERLAY}/etc/retroarch-core-defaults"
# Remove obsolete packaged 64 ms overrides when reusing a staged runtime.
# Never remove a user's /storage overrides.
rm -f -- "${OVERLAY}/etc/retroarch-core-defaults/Flycast/"{atomiswave,naomi,dreamcast}.cfg
cp -a "${RUNTIME_SOURCE}/etc/retroarch-core-defaults/." \
  "${OVERLAY}/etc/retroarch-core-defaults/"
install -m 0644 "${RUNTIME_SOURCE}/etc/emulationstation/es_systems.cfg" \
  "${OVERLAY}/etc/emulationstation/es_systems.cfg"
# Omit the MV200-only systems and core settings on MV100.
if [[ "${HISTB_TARGET}" != mv200 ]]; then
  rm -f -- "${OVERLAY}/etc/retroarch-core-defaults/ParaLLEl N64/"{"ParaLLEl N64.opt","Super Smash Bros. (USA).opt"}
  python3 - "${OVERLAY}/etc/emulationstation/es_systems.cfg" <<'PYPSP'
import sys,xml.etree.ElementTree as ET
p=sys.argv[1];tree=ET.parse(p);root=tree.getroot()
for system in list(root):
    if system.findtext('name') in ('n64','tf-n64','psp','tf-psp','dreamcast','tf-dreamcast','naomi','tf-naomi','atomiswave','tf-atomiswave'):root.remove(system)
tree.write(p,encoding='utf-8',xml_declaration=True)
PYPSP
fi
install -m 0644 "${RUNTIME_SOURCE}/etc/emulationstation/es_input.cfg" \
  "${OVERLAY}/etc/emulationstation/es_input.cfg"
install -m 0644 "${CONTROLLER_DB_SOURCE}/gamecontrollerdb.txt" \
  "${OVERLAY}/share/sdl/gamecontrollerdb.txt"
install -m 0644 "${CONTROLLER_DB_SOURCE}/LICENSE" \
  "${OVERLAY}/share/licenses/SDL_GameControllerDB/LICENSE"
install -m 0755 "${RUNTIME_SOURCE}/share/emulationstation/diagnostics/"*.sh \
  "${OVERLAY}/share/emulationstation/diagnostics/"
# The staging tree carries exactly one bundled theme.  Wipe the whole themes
# directory rather than only THEME_DEST, so renaming HISTB_THEME_NAME cannot
# leave the previous directory behind in an incremental rebuild.
THEME_ROOT_DIR="${OVERLAY}/share/emulationstation/themes"
case "${THEME_ROOT_DIR}" in
  "${OVERLAY}/share/emulationstation/themes") rm -rf -- "${THEME_ROOT_DIR}" ;;
  *) echo "unsafe staged theme root: ${THEME_ROOT_DIR}" >&2; exit 1 ;;
esac
install -d "${THEME_ROOT_DIR}"
cp -a "${THEME_SOURCE}" "${THEME_DEST}"
python3 "${SCRIPT_DIR}/components/apply-es-font.py" "${OVERLAY}"
printf '\nHiSTB: unified text fonts to Noto Sans CJK SC Regular; icon/player fonts retained.\n' >> "${THEME_DEST}/HISTB-CHANGES.txt"
install -m 0755 "${EGL_ARTIFACTS}/histb-egl-smoke" \
  "${OVERLAY}/bin/histb-egl-smoke"
install -m 0755 "${EGL_ARTIFACTS}/histb-egl-gles1-smoke" \
  "${OVERLAY}/bin/histb-egl-gles1-smoke"

rm -f -- "${OVERLAY}/share/libretro/info/"*.info
for core in "${CORE_NAMES[@]}"; do
  info="${CORE_INFO_SOURCE}/${core}_libretro.info"
  if [[ -f "${CORE_INFO_OVERRIDE}/${core}_libretro.info" ]]; then
    info="${CORE_INFO_OVERRIDE}/${core}_libretro.info"
  fi
  [[ -f "${info}" ]] || {
    echo "missing pinned core metadata: ${info}" >&2
    exit 1
  }
  install -m 0644 "${info}" "${OVERLAY}/share/libretro/info/"
done

rm -rf -- "${OVERLAY}/share/retroarch/autoconfig/sdl2"
git -C "${AUTOCONFIG_REPO}" archive "${AUTOCONFIG_COMMIT}" sdl2 |
  tar -x -C "${OVERLAY}/share/retroarch/autoconfig"
install -m 0644 "${RUNTIME_SOURCE}/share/retroarch/autoconfig/sdl2/"*.cfg \
  "${OVERLAY}/share/retroarch/autoconfig/sdl2/"
if ! find "${OVERLAY}/share/retroarch/autoconfig/sdl2" -type f -name '*.cfg' \
    -print -quit | grep -q .; then
  echo "pinned SDL2 joypad profile set is empty" >&2
  exit 1
fi

# The SDK rootbox consumes this overlay directly.  Keep only target runtime
# content so headers, pkg-config metadata, libtool files, and non-deterministic
# static archives cannot leak into the rootfs partition.
rm -rf -- "${OVERLAY}/include" "${OVERLAY}/lib/pkgconfig" \
  "${OVERLAY}/share/aclocal"
rm -f -- "${OVERLAY}/bin/sdl2-config" "${OVERLAY}/lib/"*.a \
  "${OVERLAY}/lib/"*.la

broken_link="$(find -L "${OVERLAY}/lib" -maxdepth 2 -type l -print -quit)"
if [[ -n "${broken_link}" ]]; then
  echo "broken runtime library link: ${broken_link}" >&2
  exit 1
fi

for binary in \
    "${OVERLAY}/bin/emulationstation" \
    "${OVERLAY}/bin/retroarch" \
    "${OVERLAY}/bin/histb-sdl2-smoke" \
    "${OVERLAY}/bin/histb-egl-smoke" \
    "${OVERLAY}/bin/histb-egl-gles1-smoke"; do
  "${SCRIPT_DIR}/checks/check-elf-abi.sh" "${binary}"
done

for core in "${CORE_NAMES[@]}"; do
  "${SCRIPT_DIR}/checks/check-elf-abi.sh" \
    "${OVERLAY}/lib/libretro/${core}_libretro.so"
done

while IFS= read -r library; do
  "${SCRIPT_DIR}/checks/check-elf-abi.sh" "${library}"
done < <(find "${OVERLAY}/lib" -maxdepth 1 -type f \
  \( -name 'libSDL2-2.0.so*' -o -name 'libSDL2_mixer*.so*' \
     -o -name 'libogg.so*' -o -name 'libvorbis*.so*' \
     -o -name 'libfreeimage*.so*' -o -name 'libcurl.so*' \
     -o -name 'libasound.so*' \) | sort)

# Keep an identity record inside the rootfs itself.  The release package adds
# the final sparse-image checksum later, but that checksum cannot be embedded
# in the filesystem it hashes.  This deterministic subset is enough for live
# target tooling to bind evidence to the exact public recipe and core set.
SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(git -C "${HISTB_GIT_ROOT}" show -s --format=%ct HEAD)}"
RUNTIME_RECIPE_SHA256="$(
  (
    cd "${HISTB_EMUELEC_TOOL_ROOT}"
    find . -path './.git' -prune -o -name '__pycache__' -prune \
      -o -type f -print0 |
      LC_ALL=C sort -z | xargs -0 sha256sum
  ) | sha256sum | awk '{print $1}'
)"
cat >"${OVERLAY}/BUILD-INFO" <<EOF
kind=rootfs-runtime
source_date_epoch=${SOURCE_DATE_EPOCH}
recipe_sha256=${RUNTIME_RECIPE_SHA256}
target=${HISTB_TARGET_ID}
abi=${HISTB_ABI_LABEL}
fceumm=236ccdfc911e84c60fea6b9d0699c2d440a8de14
gambatte=d9d6cd06382d1ced30de34d56d3609452323dab1
gpsp=8d268a6bb2cd799f8f2791ebb544a7ef550cfc6f
mgba=c65e8a3d4666b0ea68a01578232452f31b185332
picodrive=733c711a477a642fd2006d5a7a581b2790ec36b4
snes9x2010=7db129b1ecdccb38cb4d7184bcbed39beed79656
mednafen_pce_fast=2f623abd033257b969370b73d9da982dcb0c3fdd
pcsx_rearmed=ba61a4fdee1f789e8012f205f1b63826667644fa
fbneo=26f11fa9e43227a04953e20e8c7e4bf322cd53cb
mame2003_plus=21256d24120b04916c5197d95b757635ca880fd9
melonds=66b5d2634cd0a79030562811e6e05f5532f800ba
flycast_naomi=4c293f306bc16a265c2d768af5d0cea138426054
sdl_gamecontrollerdb=af76f5b56a180aabf3553a8b2b1c0bb7022a3274
EOF
{
  printf 'kernel_series=%s\n' "${HISTB_KERNEL_SERIES}"
  if [[ "${HISTB_TARGET}" = mv200 ]]; then
    printf 'parallel_n64=df52ac47ba39cc9708ce493cd046950d8a51c886\n'
  fi
  if [[ "${HISTB_KERNEL_612}" = 1 ]]; then
    printf 'kernel_release=%s\n' "${HISTB_KERNEL_612_RELEASE}"
    if [[ -f "${HISTB_KERNEL_612_IMAGE}" ]]; then
      printf 'kernel_image_sha256=%s\n' \
        "$(sha256sum "${HISTB_KERNEL_612_IMAGE}" | awk '{print $1}')"
    fi
  fi
} >>"${OVERLAY}/BUILD-INFO"

if [[ "${HISTB_TARGET}" == mv200 ]]; then
  cat > "${OVERLAY}/share/licenses/ppsspp/BUILD-INFO" <<PSPINFO
version=1.13.2
revision=9fe6338e3bf397f8a009a51a282c139dfa180eb6
ffmpeg_revision=3ad7ddb9eb2af898dce8c4b5e9a28b77b3f7ddd7
renderer=GLES2-SDL-Mali-fbdev
binary_sha256=$(sha256sum "${OVERLAY}/bin/PPSSPPSDL" | awk '{print $1}')
PSPINFO
  printf 'ppsspp=1.13.2@9fe6338e3bf397f8a009a51a282c139dfa180eb6\n' >> "${OVERLAY}/BUILD-INFO"
  printf 'revc=%s@%s\n' \
    "$(sed -n 's/^version=//p' "${OVERLAY}/share/licenses/revc/BUILD-INFO")" \
    "$(sed -n 's/^revision=//p' "${OVERLAY}/share/licenses/revc/BUILD-INFO")" \
    >> "${OVERLAY}/BUILD-INFO"
  printf 'sdlpal=%s@%s\n' \
    "$(sed -n 's/^version=//p' "${OVERLAY}/share/licenses/sdlpal/BUILD-INFO")" \
    "$(sed -n 's/^revision=//p' "${OVERLAY}/share/licenses/sdlpal/BUILD-INFO")" \
    >> "${OVERLAY}/BUILD-INFO"
  printf 'nfs3=%s@%s\n' \
    "$(sed -n 's/^version=//p' "${OVERLAY}/share/licenses/nfs3/BUILD-INFO")" \
    "$(sed -n 's/^revision=//p' "${OVERLAY}/share/licenses/nfs3/BUILD-INFO")" \
    >> "${OVERLAY}/BUILD-INFO"
fi

echo "Runtime launchers and minimum configuration staged at ${OVERLAY}"
