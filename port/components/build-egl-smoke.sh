#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE=${1:-all}
case "$MODE" in
  -h|--help) echo "Usage: $0 [all|gles1|gles2]"; exit 0 ;;
  all|gles1|gles2) ;;
  *) echo "Unknown EGL probe: $MODE" >&2; exit 2 ;;
esac
# shellcheck source=../env.sh
source "${SCRIPT_DIR}/env.sh" >/dev/null

OUTPUT_DIR="${HISTB_WORK_ROOT}/artifacts/egl-smoke"
mkdir -p "${OUTPUT_DIR}"

for api in gles2 gles1; do
  [[ "$MODE" = all || "$MODE" = "$api" ]] || continue
  case "$api" in
    gles1) name=egl-gles1-smoke; library=GLESv1_CM ;;
    gles2) name=egl-smoke; library=GLESv2 ;;
  esac
  OUTPUT="${OUTPUT_DIR}/histb-${name}"
  "${CC}" ${CPPFLAGS} ${CFLAGS} \
  -DEGL_API_FBDEV=1 -DEGL_API_UTGARD=1 \
  -DEGL_EGLEXT_PROTOTYPES -DGL_GLEXT_PROTOTYPES \
  "${SCRIPT_DIR}/${name}.c" \
  -o "${OUTPUT}" \
  ${LDFLAGS} -Wl,--no-as-needed -lEGL "-l${library}" -ldl -lpthread -lm -lrt

  "${SCRIPT_DIR}/checks/check-elf-abi.sh" "${OUTPUT}"
  printf 'built %s\n' "${OUTPUT}"
done
