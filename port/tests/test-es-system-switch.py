#!/usr/bin/env python3
"""Exercise the EmuELEC quit-menu boot-medium switch patch off-device."""
from pathlib import Path
import os
import subprocess
import tarfile
import tempfile

port = Path(__file__).resolve().parents[1]
work = Path(os.environ.get('HISTB_WORK_ROOT', port.parents[1]))
archive = work / 'cache/sources/emuelec-emulationstation-2afe6efec4e09176882d98323bda5d3f664870a7.tar.gz'

members_needed = (
    'es-app/src/guis/GuiMenu.cpp',
    'es-core/src/platform.cpp',
    'es-core/src/LocaleES.h',
    'es-core/src/LocaleES.cpp',
    'locale/lang/zh_CN/LC_MESSAGES/emulationstation2.po',
    'locale/lang/zh_TW/LC_MESSAGES/emulationstation2.po',
)

with tempfile.TemporaryDirectory() as tmp:
    source = Path(tmp) / 'source'
    with tarfile.open(archive) as tar:
        members = [m for m in tar if m.name.endswith(members_needed)]
        for member in members:
            relative = member.name.partition('/')[2]
            target = source / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(tar.extractfile(member).read())
    for script in ('patch-es-languages.py', 'patch-es-power.py', 'patch-es-system-switch.py'):
        subprocess.run(['python3', str(port / 'components' / script), str(source)], check=True)
    menu = (source / 'es-app/src/guis/GuiMenu.cpp').read_text()
    assert 'SYSTEM_SWITCH_HELPER' in menu
    assert 'systemSwitchAvailable' in menu
    assert '"/usr/sbin/histb-system-switch switch"' in menu
    assert 'SWITCH TO EXTERNAL SYSTEM' in menu and 'SWITCH TO INTERNAL SYSTEM' in menu
    assert 'REALLY SWITCH TO THE EXTERNAL SYSTEM?' in menu
    assert 'REALLY SWITCH TO THE INTERNAL SYSTEM?' in menu
    assert 'SYSTEM SWITCH FAILED' in menu
    helper = menu[menu.index('// SYSTEM_SWITCH_HELPER'):menu.index('void GuiMenu::openQuitMenu_batocera_static')]
    for product in ('EmuELEC', 'HisiELEC'):
        assert product not in helper, product
    entry = menu[menu.index('if (systemSwitchAvailable())'):menu.index('s->addEntry(_("SHUTDOWN SYSTEM")')]
    assert entry.count('addEntry') == 1
    assert entry.index('SWITCH TO EXTERNAL SYSTEM') < entry.index('SWITCH TO INTERNAL SYSTEM')
    assert '/proc/cmdline' in helper
    assert 'root == "/dev/mmcblk0p8"' in helper and 'root == "/dev/mmcblk0"' in helper
    for language, expected in {
        'zh_CN': ('切换到外部系统', '切换到内部系统'),
        'zh_TW': ('切換到外部系統', '切換到內部系統'),
    }.items():
        po = (source / 'locale/lang' / language / 'LC_MESSAGES/emulationstation2.po').read_text()
        for label in expected:
            assert 'msgstr "' + label + '"' in po, (language, label)
        assert 'msgid "SWITCH TO EXTERNAL SYSTEM"' in po
        assert 'msgid "SWITCH TO INTERNAL SYSTEM"' in po
    # A second run must refuse to double-patch.
    again = subprocess.run(['python3', str(port / 'components/patch-es-system-switch.py'), str(source)],
                           capture_output=True, text=True)
    assert again.returncode != 0 and 'already patched' in again.stdout + again.stderr

print('PASS: dynamic system switch quit entry in English and Chinese without product names')
