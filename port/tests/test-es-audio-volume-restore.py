#!/usr/bin/env python3
"""Verify the EmuELEC launcher restores audio.volume to the AIAO mixer at start."""
from pathlib import Path
import os
import subprocess
import tempfile

port = Path(__file__).resolve().parents[1]
script = (port / 'runtime/bin/run-emulationstation.sh').read_text()

start = script.index('# The AIAO driver resets its software gain to 30 on every module load')
end = script.index('\nfi', script.index('if [ -x "${RUNTIME_ROOT}/bin/histb-audio-volume"', start)) + 3
block = script[start:end]
assert 'audio.volume' in block
assert 'histb-audio-volume' in block
assert 'histb-runtime-exec' in block


def run(conf_text, has_helper=True, helper_rc=0):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        runtime = root / 'runtime'
        (runtime / 'bin').mkdir(parents=True)
        storage = root / 'storage'
        conf_dir = storage / '.config/emuelec/configs'
        conf_dir.mkdir(parents=True)
        (conf_dir / 'emuelec.conf').write_text(conf_text)
        log = root / 'calls'
        if has_helper:
            helper = runtime / 'bin/histb-audio-volume'
            helper.write_text('#!/bin/sh\necho "$@" >>"$CALL_LOG"\nexit ' + str(helper_rc) + '\n')
            helper.chmod(0o755)
        runner = runtime / 'bin/histb-runtime-exec'
        runner.write_text('#!/bin/sh\nroot=$1\nprogram=$2\nshift 2\nexec "$program" "$@"\n')
        runner.chmod(0o755)
        wrapper = root / 'run.sh'
        wrapper.write_text('#!/bin/sh\nset -eu\n'
                           'STORAGE_ROOT=%s\nRUNTIME_ROOT=%s\n'
                           'ES_SETTINGS=%s/ee/config/.emulationstation/es_settings.cfg\n' %
                           (storage, runtime, storage) + block)
        env = dict(os.environ, CALL_LOG=str(log))
        subprocess.run(['sh', str(wrapper)], check=True, env=env)
        calls = log.read_text() if log.exists() else ''
    return calls


# The saved percentage is passed to the helper once.
assert run('audio.bgmusic=0\naudio.volume=29\n') == 'set 29\n'
# Bounds and malformed values never reach the mixer and never fail the launch.
assert run('audio.volume=0\n') == 'set 0\n'
assert run('audio.volume=100\n') == 'set 100\n'
assert run('audio.volume=101\n') == ''
assert run('audio.volume=abc\n') == ''
assert run('audio.volume=\n') == ''
assert run('audio.bgmusic=0\n') == ''
# A failing helper must not abort the frontend.
assert run('audio.volume=55\n', helper_rc=1) == 'set 55\n'
# A missing helper (older runtime) is tolerated.
assert run('audio.volume=55\n', has_helper=False) == ''
# A missing config keeps the driver default.
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    (root / 'runtime/bin').mkdir(parents=True)
    (root / 'storage/.config/emuelec/configs').mkdir(parents=True)
    wrapper = root / 'run.sh'
    wrapper.write_text('#!/bin/sh\nset -eu\nSTORAGE_ROOT=%s\nRUNTIME_ROOT=%s\n' %
                       (root / 'storage', root / 'runtime') + block)
    subprocess.run(['sh', str(wrapper)], check=True)

print('PASS: launcher restores saved audio.volume to the AIAO Master mixer')
