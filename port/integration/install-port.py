#!/usr/bin/env python3
"""Install a verified standalone native port package into a runtime tree."""
import argparse, json, os
from pathlib import Path
import shutil, subprocess, tempfile


def port_name(value):
    if (not value or value in ('.', '..') or value.startswith('.') or
            '/' in value or '\\' in value or any(c.isspace() for c in value)):
        raise argparse.ArgumentTypeError('port name must be a safe directory name')
    return value


p = argparse.ArgumentParser(description=__doc__)
p.add_argument('name', type=port_name)
p.add_argument('--package', type=Path, required=True)
p.add_argument('--runtime', type=Path, required=True)
a = p.parse_args()
workspace = Path(os.environ.get('HISTB_WORKSPACE_ROOT', Path(__file__).resolve().parents[3]))
subprocess.run(['python3', str(workspace / 'scripts/port-package.py'), 'verify', str(a.package)], check=True)
if not a.package.is_dir():
    raise SystemExit('Missing native port package: ' + str(a.package))
launcher = a.package / (a.name + '.sh')
if not launcher.is_file():
    raise SystemExit('Incomplete native port package: missing ' + launcher.name)
licenses_source = a.package / 'licenses'
if not licenses_source.is_dir():
    raise SystemExit('Incomplete native port package: missing licenses/')
parent = a.runtime / 'share/ports'
parent.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory(prefix='.port-install-', dir=parent) as temp:
    stage = Path(temp) / a.name
    shutil.copytree(a.package, stage, symlinks=True)
    target = parent / a.name
    previous = Path(temp) / 'previous'
    if target.exists():
        target.rename(previous)
    try:
        stage.rename(target)
    except OSError:
        if previous.exists():
            previous.rename(target)
        raise
licenses = a.runtime / 'share/licenses' / a.name
licenses.mkdir(parents=True, exist_ok=True)
for file in licenses_source.iterdir():
    if file.is_file():
        shutil.copy2(file, licenses / file.name)
print('Installed standalone port:', parent / a.name)
