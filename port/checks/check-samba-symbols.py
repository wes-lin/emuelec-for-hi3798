#!/usr/bin/env python3
"""Reject static crypto symbol leakage between Samba's private shared objects."""
from pathlib import Path
import subprocess
import sys
root = Path(sys.argv[1])
checked = 0
for library in root.glob('*.so*'):
    if not library.is_file() or library.is_symlink():
        continue
    result = subprocess.run(['nm', '-D', '--defined-only', str(library)], text=True, capture_output=True)
    if result.returncode:
        raise SystemExit(result.stderr)
    checked += 1
    for line in result.stdout.splitlines():
        name = line.split()[-1].split('@')[0]
        if (name in {'asn1_array2tree', 'asn1_check_version', 'asn1_create_element',
                     'asn1_delete_structure', 'asn1_der_decoding', 'asn1_der_coding'}
                or name.startswith(('nettle_', '_nettle_', '__gmp'))):
            raise SystemExit(f'Leaked static cryptography symbol: {library.name}: {name}')
assert checked, 'No Samba shared libraries checked'
print(f'PASS: static cryptography symbols hidden in {checked} Samba libraries')
