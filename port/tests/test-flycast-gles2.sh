#!/usr/bin/env bash
# Host-side checks of the GLES2 changes, using the patched Flycast source.
set -euo pipefail
tests=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
[[ $# = 1 && -f "$1/core/rend/gles/glcache.h" && -f "$1/core/rend/gles/gles.cpp" ]] || {
  echo "usage: bash $0 PATCHED_FLYCAST_SOURCE" >&2
  exit 2
}
render=$(cd -- "$1/core/rend/gles" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
"${CXX:-g++}" -std=c++11 -O2 -I"$render" "$tests/flycast-texture-cache.cpp" -o "$tmp/test"
"$tmp/test"
EGL_PLATFORM=${EGL_PLATFORM:-surfaceless} python3 -B "$tests/test-flycast-shader-equivalence.py" "$render/gles.cpp"
