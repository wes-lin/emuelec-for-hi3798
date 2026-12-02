#!/usr/bin/env python3
"""Stage only Samba binaries and their transitive private shared libraries."""
from pathlib import Path
import re
import shutil
import subprocess
import sys

payload, runtime = map(Path, sys.argv[1:])
# SMB server and Windows named-pipe helpers (share enumeration/authentication).
programs = ['sbin/smbd', 'sbin/nmbd', 'bin/smbpasswd', 'bin/testparm']
helpers = payload/'libexec/samba'
if helpers.is_dir():
    programs.extend(str(p.relative_to(payload)) for p in helpers.iterdir()
                    if p.is_file() and (p.name == 'samba-dcerpcd' or p.name.startswith('rpcd_')))
search = [payload/'lib/private', payload/'lib']
seen = set()
queue = []
for relative in programs:
    source = payload/relative
    target = runtime/relative
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, target)
    queue.append(source)
while queue:
    source = queue.pop()
    output = subprocess.check_output(['readelf', '-d', str(source)], text=True)
    for name in re.findall(r'Shared library: \[(.*?)\]', output):
        if name in seen:
            continue
        seen.add(name)
        library = next((directory/name for directory in search if (directory/name).is_file()), None)
        if library is None:
            # Private Samba libraries must never silently fall back to the host.
            if 'private-samba' in name or name.startswith(('libsamba', 'libsmb', 'libndr', 'libdcerpc')):
                raise SystemExit(f'Missing Samba dependency: {name} required by {source}')
            # System dependencies are audited separately against composed rootbox.
            continue
        target = runtime/'lib/private'/name
        target.parent.mkdir(parents=True, exist_ok=True)
        # Copy the resolved file under its SONAME, avoiding dangling symlinks.
        shutil.copy2(library.resolve(), target)
        queue.append(library.resolve())
# Remove only stale Samba-owned libraries from this verified private directory.
private = runtime/'lib/private'
for stale in private.glob('*.so*'):
    if stale.name not in seen and ('private-samba' in stale.name or
            stale.name.startswith(('libsamba', 'libsmb', 'libndr', 'libdcerpc', 'libwbclient', 'libnetapi'))):
        resolved_parent = stale.absolute().parent
        if resolved_parent != private.absolute():
            raise SystemExit('Unsafe stale library path')
        print(f'Removing stale private Samba library: {stale.name}')
        stale.unlink()
print(f'Staged {len(programs)} Samba programs and {len(list(private.glob("*.so*")))} private libraries')
