#!/bin/bash
# MV200/6.12 consumes the workspace runtime; historical profiles keep their recipe.
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$SCRIPT_DIR/env.sh" >/dev/null
if [[ "$HISTB_KERNEL_612" != 1 ]]; then
 exec bash "$SCRIPT_DIR/components/legacy/build-sdl2.sh" "$@"
fi
workspace=${HISTB_WORKSPACE_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}
export HISTB_WORKSPACE_ROOT=$workspace
bash "$workspace/packages/runtime/build.sh"
bash "$SCRIPT_DIR/integration/install-runtime.sh"
