#!/bin/bash
# Compatibility integration: the independent port repository owns compilation.
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$SCRIPT_DIR/env.sh" >/dev/null
[[ $HISTB_TARGET = mv200 ]] || exit 0
workspace=${HISTB_WORKSPACE_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}
export HISTB_WORKSPACE_ROOT=$workspace
repo=$(python3 "$workspace/scripts/workspace.py" path revc)
bash "$workspace/packages/runtime/build.sh"
bash "$repo/build.sh" "$@"
python3 "$SCRIPT_DIR/integration/install-port.py" revc  --package "$HISTB_WORK_ROOT/staging/ports/revc"  --runtime "$HISTB_WORK_ROOT/artifacts/overlay/opt/emuelec"
