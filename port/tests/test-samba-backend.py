#!/usr/bin/env python3
"""Off-device Samba configuration and service-policy contract tests."""
import os
from pathlib import Path
import subprocess
import tempfile

port = Path(__file__).resolve().parents[1]
backend = (port/'rootfs-overlay/usr/bin/histb-samba').read_text()
with tempfile.TemporaryDirectory(prefix='histb-samba-') as work:
    root = Path(work)
    runtime = root/'runtime'
    for sub in ['bin', 'sbin']:
        (runtime/sub).mkdir(parents=True)
    for name in ['bin/testparm', 'bin/smbpasswd', 'sbin/smbd', 'sbin/nmbd']:
        p = runtime/name
        p.write_text('#!/bin/sh\nexit 0\n')
        p.chmod(0o755)
    script = root/'histb-samba'
    script.write_text(backend.replace('RUN_ROOT=/var/run/histb-samba', f'RUN_ROOT={root}/run')
                     .replace('DEFAULTS=/etc/default/histb-samba', f'DEFAULTS={root}/defaults'))
    script.chmod(0o755)
    storage = root/'storage'
    env = dict(os.environ, HISTB_STORAGE_ROOT=str(storage), HISTB_EE_ROOT=str(runtime))
    def run(*args):
        return subprocess.run([str(script), *args], env=env, text=True, capture_output=True)
    assert run('status').returncode == 1
    assert run('boot').returncode == 0, 'fresh install must default off'
    result = run('enable')
    assert result.returncode == 1 and 'account missing' in result.stderr
    conf = (root/'run/smb.conf').read_text()
    for required in ['server min protocol = SMB2_02', 'map to guest = Never',
                     'smb ports = 445', 'follow symlinks = no', 'wide links = no',
                     'create mask = 0755', 'directory mask = 0755',
                     '[roms]', '[savefiles]', '[savestates]', '[screenshots]']:
        assert required in conf, required
    assert 'path = /\n' not in conf
    assert (storage/'ee/samba/private').stat().st_mode & 0o777 == 0o700
    assert not (storage/'.config/emuelec/configs/emuelec.conf').exists(), 'backend must not rewrite SystemConf'
    (root/'defaults').write_text('HISTB_ENABLE_SAMBA=0\n')
    assert 'blocked by board policy' in run('enable').stderr
    assert run('disable').returncode == 0
    assert run('invalid').returncode == 2
    env['HISTB_STORAGE_ROOT'] = '/'
    assert run('enable').returncode != 0

# Exercise first-use seeding without launching daemons or touching /etc.
with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    seed = root/'hash'
    seed.write_text('0123456789abcdef' * 2 + '\n')
    start = backend.index('seed_smbpasswd() {')
    end = backend.index('\nstart_service()', start)
    subprocess.run(['sh', '-eu', '-c', 'date() { echo 1700000000; }\n' +
                    backend[start:end] + '\nseed_smbpasswd'], check=True,
                   env=dict(os.environ, SAMBA_ROOT=str(root), SAMBA_ROOT_HASH_FILE=str(seed)))
    account = root/'private/smbpasswd'
    assert account.read_text().split(':')[-2] == 'LCT-6553F100'
    assert account.stat().st_mode & 0o777 == 0o600

patcher = port/'components/patch-es-samba.py'
with tempfile.TemporaryDirectory() as work:
    source = Path(work)
    menu = source/'es-app/src/guis/GuiMenu.cpp'
    menu.parent.mkdir(parents=True)
    menu.write_text('\t\ts->addWithLabel(_("ENABLE SSH"), sshd_enabled);\n')
    subprocess.run(['python3', str(patcher), str(source)], check=True)
    text = menu.read_text()
    assert 'ENABLE SAMBA FILE SHARING' in text
    assert '/usr/bin/histb-samba enable' in text
    assert text.index('if (rc != 0)') < text.index('set("ee_samba.enabled"')
    assert subprocess.run(['python3', str(patcher), str(source)], capture_output=True).returncode != 0
# Validate transitive library staging without running target code.
with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    payload, runtime = root/'payload', root/'runtime'
    (payload/'bin').mkdir(parents=True)
    (payload/'sbin').mkdir()
    for program in ['sbin/smbd', 'sbin/nmbd', 'bin/smbpasswd', 'bin/testparm']:
        subprocess.run(['cp', '/bin/true', str(payload/program)], check=True)
    subprocess.run(['python3', str(port/'components/stage-samba.py'), str(payload), str(runtime)], check=True)
    assert (runtime/'sbin/smbd').is_file()
    assert (runtime/'sbin/nmbd').is_file()
    assert (runtime/'bin/smbpasswd').is_file()
print('PASS: Samba defaults, authentication, restricted shares, policy, storage safety and frontend failure handling')
