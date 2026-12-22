#!/usr/bin/env bash
# Guard the packaged NFS3 port: the engine and its runtime libraries must ship
# together, the bundled SDL2 must carry the Mali fbdev driver, and no build-host
# path may leak into the binary.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$SCRIPT_DIR/env.sh" >/dev/null
[[ "$HISTB_TARGET" == mv200 ]] || exit 0
root=${1:-$HISTB_WORK_ROOT/artifacts/overlay/opt/emuelec}
port="$root/share/ports/nfs3"
[[ -x "$port/nfs3" ]] || { echo "missing nfs3 engine: $port/nfs3" >&2; exit 1; }
for file in nfs3.run lib/libSDL2-2.0.so.0 lib/libasound.so.2; do
    [[ -f "$port/$file" ]] || {
        echo "missing NFS3 runtime file: $port/$file" >&2
        exit 1
    }
done
[[ -f "$root/share/licenses/nfs3/BUILD-INFO" ]] || {
    echo "missing NFS3 build info: $root/share/licenses/nfs3/BUILD-INFO" >&2
    exit 1
}
"$SCRIPT_DIR/checks/check-elf-abi.sh" "$port/nfs3"

# The bundled SDL2 must be the Mali fbdev build: the plain Linux SDL2 has no
# video driver for this board.
if ! grep -aq 'Mali EGL Video Driver' "$port/lib/libSDL2-2.0.so.0"; then
    echo 'NFS3 SDL2 lacks the Mali EGL video driver' >&2
    exit 1
fi

# A build-host path in RPATH or a DT_NEEDED entry breaks on the device.
if grep -aq "${HISTB_WORK_ROOT}" "$port/nfs3" ||
   grep -aq "${HISTB_SDK_ROOT}" "$port/nfs3"; then
    echo 'nfs3 binary still names a build-host path' >&2
    exit 1
fi

# The port must copy cleanly to FAT/exFAT: no symlinks, and no second copy of a
# library under its versioned name.
if find "$port" -type l -print -quit | grep -q .; then
    echo 'NFS3 port contains symlinks; it must stay copyable to FAT/exFAT' >&2
    exit 1
fi
for versioned in libSDL2-2.0.so.0.9.0 libasound.so.2.0.0; do
    if [[ -e "$port/lib/$versioned" ]]; then
        echo "NFS3 port ships a duplicate versioned library: $versioned" >&2
        exit 1
    fi
done

expected=$(sed -n 's/^binary_sha256=//p' "$root/share/licenses/nfs3/BUILD-INFO")
[[ -n "$expected" && "$expected" == "$(sha256sum "$port/nfs3" | awk '{print $1}')" ]] || {
    echo 'NFS3 BUILD-INFO hash does not match the staged binary' >&2
    exit 1
}
echo 'NFS3 engine/libraries/SDL2/ABI gate passed'
