#!/usr/bin/env python3
"""Offline regression coverage for the ES system information contracts."""
from pathlib import Path
import os
import re
import subprocess
import tempfile

PORT = Path(__file__).resolve().parents[1]
OVERLAY = PORT / 'rootfs-overlay'

def run(name, root, *args):
    return subprocess.run(['sh', str(OVERLAY/'usr/bin'/name), *args],
                          env={**os.environ, 'HISTB_INFO_ROOT': str(root)},
                          text=True, capture_output=True)

version = (OVERLAY/'usr/config/EE_VERSION').read_text()
assert version == '3.9\n'
assert run('batocera-version', OVERLAY).stdout == version
assert run('batocera-version', OVERLAY, '--extra').stdout == version
assert run('batocera-version', OVERLAY, '--wrong').returncode == 2
with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    assert run('batocera-info', root, '--full').stdout == ''
    assert run('batocera-info', root, '--wrong').returncode == 2
    (root/'proc/sys/kernel').mkdir(parents=True)
    (root/'proc/sys/kernel/osrelease').write_text('6.12.59-test\n')
    (root/'proc/cpuinfo').write_text('processor\t: 0\nCPU part\t: 0xd03\nprocessor\t: 1\nCPU part\t: 0xd03\n')
    (root/'proc/meminfo').write_text('MemTotal:        524288 kB\n')
    (root/'sys/firmware/devicetree/base').mkdir(parents=True)
    (root/'sys/firmware/devicetree/base/model').write_bytes(b'HiSTB test board\0')
    result = run('batocera-info', root, '--full')
    assert result.returncode == 0, result.stderr
    assert result.stdout.splitlines() == ['KERNEL: 6.12.59-test', 'CPU MODEL: ARM part 0xd03',
                                         'CPU CORES: 2', 'SYSTEM MODEL: HiSTB test board',
                                         'SYSTEM MEMORY: 512 MiB']
    assert 'GPU' not in result.stdout and '3.9' not in result.stdout
    (root/'proc/cpuinfo').write_text('Processor : ARMv7 Processor rev 1 (v7l)\nprocessor : 0\n')
    assert 'CPU MODEL: ARMv7 Processor rev 1 (v7l)' in run('batocera-info', root).stdout
    # Run the exact launch-time seed block in isolation, including no-clobber
    # protection for player files and even dangling symlinks.
    launcher = (PORT/'runtime/bin/run-emulationstation.sh').read_text()
    block = launcher[launcher.index('VERSION_SOURCE='):launcher.index('SYSTEM_CONF=')]
    runtime = root/'runtime'; (runtime/'etc').mkdir(parents=True)
    (runtime/'etc/EE_VERSION').write_text(version)
    storage = root/'storage'; (storage/'.config').mkdir(parents=True)
    dest = storage/'.config/EE_VERSION'
    env = {**os.environ, 'RUNTIME_ROOT': str(runtime), 'STORAGE_ROOT': str(storage)}
    def seed():
        subprocess.run(['sh', '-eu', '-c', block], env=env, check=True)
    seed(); assert dest.read_text() == version
    dest.write_text('player-owned\n'); seed(); assert dest.read_text() == 'player-owned\n'
    dest.unlink(); dest.symlink_to('absent'); seed(); assert dest.is_symlink()

print('System information backend and version interfaces: PASS')
