#!/usr/bin/env python3
"""Verify the EmuELEC launcher migrates the stale PCM mixer default to Master."""
from pathlib import Path
import subprocess
import tempfile

port = Path(__file__).resolve().parents[1]
script = port / 'runtime/bin/run-emulationstation.sh'
text = script.read_text()

assert 'name="AudioDevice" value="PCM"' in text
assert 'value=\\"Master\\"' in text or 'value="Master"' in text
# The migration must be additive and one-shot: it only rewrites the stale PCM
# value and never touches a mixer the player already chose.
assert 'grep -Fq \'name="AudioDevice" value="PCM"\'' in text

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    storage = root / 'storage'
    config = storage / 'ee/config/.emulationstation'
    config.mkdir(parents=True)
    settings = config / 'es_settings.cfg'
    settings.write_text('<?xml version="1.0"?>\n<config>\n'
                        '\t<string name="AudioCard" value="default" />\n'
                        '\t<string name="AudioDevice" value="PCM" />\n'
                        '</config>\n')
    # Extract only the migration block and run it with the same shell.
    start = text.index('# EmuELEC\'s default AudioDevice is the Raspberry Pi mixer')
    end = text.index('\nfi', text.index('if [ -f "${ES_SETTINGS}" ]', start)) + 3
    block = text[start:end]
    wrapper = root / 'run.sh'
    wrapper.write_text('#!/bin/sh\nset -eu\nSTORAGE_ROOT=%s\n' % storage +
                       'STATE_ROOT=${STORAGE_ROOT}/ee\nHOME_ROOT=${STATE_ROOT}/config\n'
                       'ES_CONFIG=${HOME_ROOT}/.emulationstation\n'
                       'ES_SETTINGS=${ES_CONFIG}/es_settings.cfg\n' + block)
    subprocess.run(['sh', str(wrapper)], check=True)
    migrated = settings.read_text()
    assert 'name="AudioDevice" value="Master"' in migrated
    assert 'name="AudioDevice" value="PCM"' not in migrated
    assert 'name="AudioCard" value="default"' in migrated
    # A second run is a no-op and keeps the chosen mixer.
    subprocess.run(['sh', str(wrapper)], check=True)
    assert settings.read_text() == migrated
    # Any other explicit mixer choice is preserved.
    settings.write_text(migrated.replace('value="Master"', 'value="Master Playback Volume"'))
    subprocess.run(['sh', str(wrapper)], check=True)
    assert 'value="Master Playback Volume"' in settings.read_text()

print('PASS: launcher migrates stale PCM mixer default to Master without touching user choices')
