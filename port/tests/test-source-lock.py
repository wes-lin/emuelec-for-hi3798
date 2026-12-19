#!/usr/bin/env python3
"""Network component sources must be fetchable without a populated local cache."""
from pathlib import Path
import re

project = Path(__file__).resolve().parents[2]
locked = {}
for line in (project / 'SOURCES.lock').read_text().splitlines():
    if line and not line.startswith('#'):
        name, checksum, url = line.split('|', 2)
        if name in locked:
            raise SystemExit('Duplicate locked source: ' + name)
        locked[name] = checksum

required = {}
components = project / 'port/components'
for name in ('dropbear', 'wpa-supplicant', 'samba'):
    script = (components / ('build-' + name + '.sh')).read_text()
    values = dict(re.findall(r'^([A-Z][A-Z0-9_]*)="?([a-zA-Z0-9._-]+)"?$', script, re.M))
    archives = re.findall(
        r'^[A-Z_]*ARCHIVE="\$\{[^}]+\}(?:/cache/sources)?/([^"\n]+)"$', script, re.M)
    for template in archives:
        variables = re.findall(r'\$\{([^}]+)\}', template)
        if len(variables) != 1:
            raise SystemExit('Cannot identify component source: ' + template)
        version = variables[0]
        checksum = 'SHA256' if version == 'VERSION' else version.removesuffix('_VERSION') + '_SHA256'
        filename = template.replace('${' + version + '}', values[version])
        required[filename] = values[checksum]

script = (components / 'build-samba-deps.sh').read_text()
required.update(re.findall(r'^unpack (\S+) ([0-9a-f]{64}) \S+$', script, re.M))
if len(required) < 7:
    raise SystemExit('Network source coverage is incomplete')
for filename, checksum in required.items():
    if locked.get(filename) != checksum:
        raise SystemExit('Component source is missing or differs from SOURCES.lock: ' + filename)
print('PASS: network component source versions and checksums are present in SOURCES.lock')
