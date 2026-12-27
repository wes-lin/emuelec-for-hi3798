#!/usr/bin/env python3
"""Verify the EmuELEC frontend music/audio device defaults for Hi3798MV200."""
from pathlib import Path
import os
import re
import subprocess
import sys
import tarfile
import tempfile

port = Path(__file__).resolve().parents[1]
work = Path(os.environ.get('HISTB_WORK_ROOT', port.parents[1]))
archive = work / 'cache/sources/emuelec-emulationstation-2afe6efec4e09176882d98323bda5d3f664870a7.tar.gz'
patch = port / 'components' / 'patch-es-volume.py'

# Run the real patch script against the real Settings.cpp from the pinned ES archive.
with tempfile.TemporaryDirectory() as tmp:
    source = Path(tmp) / 'source'
    with tarfile.open(archive) as tar:
        member = next(m for m in tar if m.name.endswith('es-core/src/Settings.cpp'))
        target = source / 'es-core/src/Settings.cpp'
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(tar.extractfile(member).read())
    original = target.read_text()
    system = int(re.search(r'mIntMap\["SystemVolume"\]\s*=\s*(\d+);', original).group(1))
    music = int(re.search(r'mIntMap\["MusicVolume"\]\s*=\s*(\d+);', original).group(1))
    assert music > system, (system, music)
    assert 'mStringMap["AudioDevice"] = "PCM";' in original
    subprocess.run([sys.executable, str(patch), str(source)], check=True)
    patched = target.read_text()
    assert 'HISTB_MUSIC_DEFAULT' in patched
    # Only the default changes; the saved key name stays "MusicVolume", so a
    # value the player already chose in es_settings.cfg still wins.
    assert f'mIntMap["MusicVolume"] = {system};' in patched
    assert f'mIntMap["SystemVolume"] = {system};' in patched
    assert 'mIntMap["MusicVolume"] = 128;' not in patched
    # AIAO exposes "Master Playback Volume"; default the mixer name to Master.
    assert 'HISTB_AUDIO_DEVICE' in patched
    assert 'mStringMap["AudioDevice"] = "Master";' in patched
    assert 'mStringMap["AudioDevice"] = "PCM";' not in patched
    # A second run must refuse to double-patch.
    again = subprocess.run([sys.executable, str(patch), str(source)],
                           capture_output=True, text=True)
    assert again.returncode != 0 and 'already patched' in again.stdout + again.stderr

print('PASS: EmuELEC MusicVolume/AudioDevice defaults match Hi3798MV200')
