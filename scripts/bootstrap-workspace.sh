#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
# shellcheck source=../WORKSPACE.lock
source "${WORKSPACE_ROOT}/WORKSPACE.lock"

HISTB_TARGET="${HISTB_TARGET:-${HISTB_TARGET_DEFAULT:-mv100}}"
case "${HISTB_TARGET}" in
  mv100)
    sdk_url="${HISTB_SDK_URL}"
    sdk_commit="${HISTB_SDK_COMMIT}"
    sdk_config_rel="${HISTB_SDK_CONFIG_REL}"
    sdk_config_sha="${HISTB_SDK_CONFIG_SHA256}"
    ;;
  mv200)
    sdk_url="${HISTB_SDK_URL_MV200}"
    sdk_commit="${HISTB_SDK_COMMIT_MV200}"
    sdk_config_rel="${HISTB_SDK_CONFIG_REL_MV200}"
    sdk_config_sha="${HISTB_SDK_CONFIG_SHA256_MV200}"
    ;;
  *)
    echo "unsupported HISTB_TARGET: ${HISTB_TARGET} (expected mv100 or mv200)" >&2
    exit 2
    ;;
esac
export HISTB_TARGET
SDK_ROOT="${HISTB_SDK_ROOT:-${WORKSPACE_ROOT}/sdk}"
export HISTB_SDK_ROOT="${SDK_ROOT}"

# The current 6.12 workspace owns SDK/kernel revisions; never clone the legacy SDK for it.
if [[ "${HISTB_KERNEL_SERIES:-4.4}" = 6.12 ]]; then
  current=${HISTB_WORKSPACE_ROOT:-$WORKSPACE_ROOT}
  while [[ ! -f "$current/workspace.lock.json" && "$current" != / ]]; do current=$(dirname "$current"); done
  [[ -f "$current/workspace.lock.json" ]] || { echo 'Set HISTB_WORKSPACE_ROOT for the 6.12 workspace' >&2; exit 1; }
  python3 "$current/scripts/workspace.py" bootstrap
  exit 0
fi

JOBS="${HISTB_JOBS:-2}"
case "${JOBS}" in
  ''|*[!0-9]*|0) echo "HISTB_JOBS must be a positive integer" >&2; exit 2 ;;
esac

for tool in git rsync sha256sum stat python3 readelf tar; do
  command -v "${tool}" >/dev/null || {
    echo "Setup cannot continue because '${tool}' is missing." >&2
    echo "On Ubuntu, install the packages shown in README, then run ./easy-build.sh again." >&2
    exit 1
  }
done

work_fs="$(stat -f -c %T "${WORKSPACE_ROOT}" 2>/dev/null || true)"
case "${work_fs}" in
  ext2/ext3|ext4) ;;
  *)
    echo "Setup cannot continue: this folder is on ${work_fs:-an unknown filesystem}, not Linux ext4: ${WORKSPACE_ROOT}" >&2
    echo "On Windows, open the Ubuntu WSL terminal and clone into your Linux home folder, for example ~/emuelec-for-hi3798mv100." >&2
    echo "Do not build below /mnt/c, /mnt/d, or /mnt/e." >&2
    exit 1
    ;;
esac

clone_locked_checkout() {
  local name="$1" url="$2" branch="$3" path="$4" commit="$5"
  if [[ ! -d "${path}/.git" && ! -f "${path}/.git" ]]; then
    if [[ -e "${path}" && -n "$(find "${path}" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]]; then
      echo "refusing to replace non-Git ${name} directory: ${path}" >&2
      exit 1
    fi
    rm -d "${path}" 2>/dev/null || true
    git clone --depth 1 --single-branch --branch "${branch}" "${url}" "${path}"
  fi
  if ! git -C "${path}" cat-file -e "${commit}^{commit}" 2>/dev/null; then
    git -C "${path}" fetch --depth 1 origin "${commit}" >/dev/null 2>&1 || true
  fi
  git -C "${path}" checkout --detach "${commit}"
}

# The SDK tree may be a submodule checkout, a plain git checkout at another
# path (HISTB_SDK_ROOT), or an extracted release directory without git
# metadata (for example HiSTBLinuxV100R005C00SPC060-4.4).  Only the board
# configuration checksum is required for the build to be reproducible.
prepare_sdk_checkout() {
  if [[ -f "${SDK_ROOT}/scripts/kernel612/build/common-profile.py" ]]; then
    echo "The 6.12 shared SDK is managed by histb-workspace; this legacy bootstrap will not switch its revision." >&2
    echo "Use the workspace build.sh or make emuelec for MV200 / 6.12." >&2
    return 1
  fi
  if [[ -d "${SDK_ROOT}/.git" ]]; then
    if ! git -C "${SDK_ROOT}" cat-file -e "${sdk_commit}^{commit}" 2>/dev/null; then
      git -C "${SDK_ROOT}" fetch --depth 1 origin "${sdk_commit}" >/dev/null 2>&1 || true
    fi
    if git -C "${SDK_ROOT}" cat-file -e "${sdk_commit}^{commit}" 2>/dev/null; then
      git -C "${SDK_ROOT}" checkout --detach "${sdk_commit}"
    else
      echo "using existing SDK checkout as-is: ${SDK_ROOT}" >&2
    fi
  elif [[ -n "$(find "${SDK_ROOT}" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]]; then
    echo "using existing SDK tree without git metadata: ${SDK_ROOT}" >&2
  else
    mkdir -p "$(dirname "${SDK_ROOT}")"
    clone_locked_checkout SDK "${sdk_url}" master "${SDK_ROOT}" "${sdk_commit}"
  fi
}

if git -C "${WORKSPACE_ROOT}" rev-parse --git-dir >/dev/null 2>&1; then
  git -C "${WORKSPACE_ROOT}" submodule sync --recursive
  git -C "${WORKSPACE_ROOT}" submodule update \
    --init --recursive --jobs "${JOBS}" --depth 1 -- emuelec
  if [[ "${SDK_ROOT}" = "${WORKSPACE_ROOT}/sdk" ]]; then
    git -C "${WORKSPACE_ROOT}" submodule update \
      --init --recursive --jobs "${JOBS}" --depth 1 -- sdk
  else
    prepare_sdk_checkout
  fi
else
  # GitHub source archives do not contain submodule worktrees.  Keep the same
  # one-command setup by cloning the exact locked tips ourselves.
  prepare_sdk_checkout
  clone_locked_checkout EmuELEC "${HISTB_EMUELEC_URL}" master_32bit \
    "${WORKSPACE_ROOT}/emuelec" "${HISTB_EMUELEC_COMMIT}"
fi

verify_checkout() {
  local name="$1" path="$2" expected="$3" actual
  actual="$(git -C "${path}" rev-parse HEAD)"
  if [[ "${actual}" != "${expected}" ]]; then
    echo "${name} checkout mismatch: expected ${expected}, got ${actual}" >&2
    exit 1
  fi
}

if git -C "${SDK_ROOT}" rev-parse --git-dir >/dev/null 2>&1; then
  verify_checkout SDK "${SDK_ROOT}" "${sdk_commit}"
fi
verify_checkout EmuELEC "${WORKSPACE_ROOT}/emuelec" "${HISTB_EMUELEC_COMMIT}"

sdk_config="${SDK_ROOT}/${sdk_config_rel}"
[[ -f "${sdk_config}" ]] || {
  echo "selected SDK does not provide ${sdk_config_rel}: ${sdk_config}" >&2
  echo "  target: ${HISTB_TARGET}" >&2
  exit 1
}
actual_config_sha="$(sha256sum "${sdk_config}" | awk '{print $1}')"
if [[ "${actual_config_sha}" != "${sdk_config_sha}" ]]; then
  echo "SDK board config mismatch: ${actual_config_sha}" >&2
  exit 1
fi

port_source="${WORKSPACE_ROOT}/port"
port_target="${WORKSPACE_ROOT}/emuelec/tools/histb"
managed_marker="${port_target}/.histb-workspace-managed"
if [[ -e "${port_target}" && ! -f "${managed_marker}" ]]; then
  if [[ -n "$(find "${port_target}" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]]; then
    echo "refusing to overwrite unmanaged EmuELEC tools/histb: ${port_target}" >&2
    exit 1
  fi
fi
mkdir -p "${port_target}"
rsync -a --delete --exclude='.histb-workspace-managed' \
  "${port_source}/" "${port_target}/"
printf '%s\n' "managed-by=${WORKSPACE_ROOT}" >"${managed_marker}"

python3 "${port_target}/tests/test-es-command-argv.py" \
  "${port_target}/runtime/etc/emulationstation/es_systems.cfg"
"${port_target}/tests/test-fullflash-config.sh"
"${port_target}/tests/test-runtime-exec.sh"
"${port_target}/tests/test-es-systems-upgrade.sh"
"${port_target}/tests/test-supervisor-state.sh"
"${port_target}/tests/test-tf-storage.sh"
"${port_target}/tests/test-controller-db.sh"

# The shipped TF snapshot is historical MV100 content, not a package for the
# selected target. In a checkout, ignore local additions (e.g. licensed ROMs)
# by validating only the tracked snapshot from HEAD; never modify tf-card/.
if [[ "$(git -C "${WORKSPACE_ROOT}" rev-parse --show-toplevel 2>/dev/null || true)" = "${WORKSPACE_ROOT}" ]]; then
  (
    archive_dir="$(mktemp -d)"
    trap 'rm -rf -- "${archive_dir}"' EXIT
    git -C "${WORKSPACE_ROOT}" archive HEAD tf-card | tar -x -C "${archive_dir}"
    "${WORKSPACE_ROOT}/scripts/check-tf-card-tree.sh" "${archive_dir}/tf-card" legacy-mv100
  )
else
  "${WORKSPACE_ROOT}/scripts/check-tf-card-tree.sh" "${WORKSPACE_ROOT}/tf-card" legacy-mv100
fi

cat <<EOF
Workspace ready.
  Target:   ${HISTB_TARGET}
  SDK:      ${sdk_commit}
  SDK tree: ${SDK_ROOT}
  EmuELEC:  ${HISTB_EMUELEC_COMMIT}
  Port:     ${port_target}

Build everything with:
  HISTB_TARGET=${HISTB_TARGET} ./scripts/build-workspace.sh
EOF
