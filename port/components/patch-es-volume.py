#!/usr/bin/env python3
"""Lower the EmuELEC frontend music default and use the board's mixer name.

Settings::setDefaults() sets SystemVolume to 95 and MusicVolume to 128 while
the sound slider clamps to 100%, so a fresh profile starts with the theme/BGM
music louder than games and TV audio.  Align the default with the system
volume default; only the default changes, so a value the player saved in
es_settings.cfg keeps winning.

The same defaults select the ALSA mixer name "PCM", which the Hi3798MV200
AIAO sound card does not export; it exposes "Master Playback Volume" (simple
mixer element "Master").  VolumeControl then logs "Unable to find mixer PCM"
and falls back to Master.  Default to Master directly on this build.
"""
from pathlib import Path
import re
import sys

source = Path(sys.argv[1])
settings = source / 'es-core/src/Settings.cpp'
text = settings.read_text()

if 'HISTB_MUSIC_DEFAULT' in text:
    raise SystemExit('MusicVolume default already patched')

system = re.search(r'mIntMap\["SystemVolume"\]\s*=\s*(\d+);', text)
music = re.search(r'mIntMap\["MusicVolume"\]\s*=\s*(\d+);', text)
if system is None or music is None:
    raise SystemExit('Expected exactly one SystemVolume/MusicVolume default')
default = system.group(1)

text = text.replace(music.group(0),
                    'mIntMap["MusicVolume"] = %s; // HISTB_MUSIC_DEFAULT matches SystemVolume' % default,
                    1)

if 'mStringMap["AudioDevice"] = "PCM";' not in text:
    raise SystemExit('Expected AudioDevice default "PCM"')
text = text.replace('mStringMap["AudioDevice"] = "PCM";',
                    'mStringMap["AudioDevice"] = "Master"; // HISTB_AUDIO_DEVICE: Hi3798MV200 AIAO mixer')
settings.write_text(text)
print('EmuELEC MusicVolume default set to', default, 'and AudioDevice default set to Master')
