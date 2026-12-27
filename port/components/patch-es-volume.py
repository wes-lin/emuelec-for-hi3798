#!/usr/bin/env python3
"""Lower the EmuELEC frontend music default, use the board's mixer and restore
the saved system volume once the audio device is open.

Settings::setDefaults() sets SystemVolume to 95 and MusicVolume to 128 while
the sound slider clamps to 100%, so a fresh profile starts with the theme/BGM
music louder than games and TV audio.  Align the default with the system
volume default; only the default changes, so a value the player saved in
es_settings.cfg keeps winning.

The same defaults select the ALSA mixer name "PCM", which the Hi3798MV200
AIAO sound card does not export; it exposes "Master Playback Volume" (simple
mixer element "Master").  VolumeControl then logs "Unable to find mixer PCM"
and falls back to Master.  Default to Master directly on this build.

The AIAO driver resets its software gain to 30 on every module load and
ignores mixer writes until an audio stream is open.  So a volume written
before the frontend starts is dropped.  GuiMenu writes the player's choice to
emuelec.conf as "audio.volume" but nothing read it back.  AudioManager::init()
runs right after Mix_OpenAudio() opened the PCM, so restoring the saved value
there makes the volume survive a reboot, game launch and screensaver.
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

audio = source / 'es-core/src/AudioManager.cpp'
audio_text = audio.read_text()
if 'HISTB_VOLUME_RESTORE' in audio_text:
    raise SystemExit('saved volume restore already patched')

include_anchor = '#include "SystemConf.h"\n'
if include_anchor not in audio_text:
    raise SystemExit('Expected SystemConf.h include in AudioManager.cpp')
audio_text = audio_text.replace(include_anchor,
                                include_anchor + '#include "VolumeControl.h"\n#include <cstdio>\n',
                                1)

init_anchor = ('\t\tLOG(LogInfo) << "SDL AUDIO Initialized";\n'
               '\t\tmInitialized = true;\n')
if audio_text.count(init_anchor) != 1:
    raise SystemExit('Expected exactly one SDL AUDIO Initialized block')
restore = init_anchor + '''\t\t// HISTB_VOLUME_RESTORE: the AIAO driver resets its gain to 30 on every
\t\t// module load and ignores mixer writes until a PCM stream is open, so
\t\t// restore the saved audio.volume now that Mix_OpenAudio succeeded.
\t\t{
\t\t\tstd::string saved = SystemConf::getInstance()->get("audio.volume");
\t\t\tint value = 0;
\t\t\tchar extra = 0;
\t\t\tif (!saved.empty() && std::sscanf(saved.c_str(), "%d%c", &value, &extra) == 1 &&
\t\t\t    value >= 0 && value <= 100)
\t\t\t\tVolumeControl::getInstance()->setVolume(value);
\t\t}
'''
audio_text = audio_text.replace(init_anchor, restore, 1)
audio.write_text(audio_text)

print('EmuELEC MusicVolume default set to', default,
      ', AudioDevice default set to Master and saved audio.volume restored after audio init')
