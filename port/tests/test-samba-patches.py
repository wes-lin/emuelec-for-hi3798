#!/usr/bin/env python3
"""Check compatibility patches against pristine, locked release archives."""
import argparse
from pathlib import Path
import re
import subprocess
import tarfile
import tempfile

project = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--cache', type=Path, required=True)
args = parser.parse_args()
components = project / 'port/components'
samba_version = re.search(r'^VERSION=([0-9.]+)$',
                          (components / 'build-samba.sh').read_text(), re.M).group(1)
gnutls_archive = re.search(r'^unpack (gnutls-\S+) ',
                          (components / 'build-samba-deps.sh').read_text(), re.M).group(1)
cases = [(f'samba-{samba_version}.tar.gz',
          ['Samba-Old-Kernel-Headers.patch', 'Samba-Static-GnuTLS.patch']),
         (gnutls_archive, ['GnuTLS-GCC5-crau.patch'])]
for filename, names in cases:
    patches = [project / 'port/patches' / name for name in names]
    files = {name for patch in patches
             for name in re.findall(r'^\+\+\+ b/(.+)$', patch.read_text(), re.M)}
    with tempfile.TemporaryDirectory(prefix='histb-clean-patch-') as name:
        root = Path(name)
        originals = {}
        with tarfile.open(args.cache / filename) as archive:
            members = archive.getmembers()
            for relative in files:
                path = Path(relative)
                if path.is_absolute() or '..' in path.parts:
                    raise SystemExit('Unsafe patch path: ' + relative)
                member = next(m for m in members if m.name.endswith('/' + relative))
                data = archive.extractfile(member).read()
                originals[relative] = data
                output = root / relative
                output.parent.mkdir(parents=True, exist_ok=True)
                output.write_bytes(data)
        for patch in patches:
            subprocess.run(['patch', '-p1', '--batch', '--fuzz=0', '-i', str(patch)],
                           cwd=root, check=True)
        configure = root / 'wscript_configure_system_gnutls'
        if configure.is_file():
            source = configure.read_bytes()
            if not source.startswith(originals[configure.name]):
                raise SystemExit('Static linking patch changed upstream GnuTLS checks')
            compile(source, str(configure), 'exec')
print('PASS: Samba and GnuTLS patches apply to clean pinned source archives')
