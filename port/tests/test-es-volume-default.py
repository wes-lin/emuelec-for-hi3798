#!/usr/bin/env python3
"""Verify the EmuELEC frontend music/audio device defaults and volume restore.

Runs the real patch script against the real Settings.cpp and AudioManager.cpp
from the pinned EmulationStation archive:
  * MusicVolume default matches SystemVolume (not 128, which is clamped to 100)
  * AudioDevice default is "Master" (the Hi3798MV200 AIAO simple mixer name)
  * AudioManager::init() restores the saved "audio.volume" once Mix_OpenAudio
    has opened the PCM, because the AIAO driver ignores mixer writes until a
    stream is open and resets its gain to 30 on every module load.
"""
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
needed = ('es-core/src/Settings.cpp', 'es-core/src/AudioManager.cpp')


def extract(source):
    with tarfile.open(archive) as tar:
        for member in tar:
            if member.name.endswith(needed):
                target = source / member.name.partition('/')[2]
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(tar.extractfile(member).read())
    return source / 'es-core/src/Settings.cpp', source / 'es-core/src/AudioManager.cpp'


with tempfile.TemporaryDirectory() as tmp:
    source = Path(tmp) / 'source'
    settings, audio = extract(source)
    original = settings.read_text()
    system = int(re.search(r'mIntMap\["SystemVolume"\]\s*=\s*(\d+);', original).group(1))
    music = int(re.search(r'mIntMap\["MusicVolume"\]\s*=\s*(\d+);', original).group(1))
    assert music > system, (system, music)
    assert 'mStringMap["AudioDevice"] = "PCM";' in original
    audio_original = audio.read_text()
    assert 'HISTB_VOLUME_RESTORE' not in audio_original
    assert '#include "SystemConf.h"' in audio_original

    subprocess.run([sys.executable, str(patch), str(source)], check=True)

    patched = settings.read_text()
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

    restored = audio.read_text()
    assert '#include "VolumeControl.h"' in restored
    assert '#include <cstdio>' in restored
    assert 'HISTB_VOLUME_RESTORE' in restored
    assert 'SystemConf::getInstance()->get("audio.volume")' in restored
    assert 'VolumeControl::getInstance()->setVolume(value)' in restored
    # The restore must run after Mix_OpenAudio succeeded, otherwise the AIAO
    # driver drops the write.
    open_audio = restored.index('Mix_OpenAudio(')
    initialized = restored.index('LOG(LogInfo) << "SDL AUDIO Initialized";')
    restore = restored.index('HISTB_VOLUME_RESTORE')
    assert open_audio < initialized < restore, (open_audio, initialized, restore)
    # 0..100 guard keeps a malformed conf from reaching the mixer.
    assert 'value >= 0 && value <= 100' in restored

    # A second run must refuse to double-patch.
    again = subprocess.run([sys.executable, str(patch), str(source)],
                           capture_output=True, text=True)
    assert again.returncode != 0 and 'already patched' in again.stdout + again.stderr

print('PASS: EmuELEC MusicVolume/AudioDevice defaults and post-open volume restore match Hi3798MV200')
