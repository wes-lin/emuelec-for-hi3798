#!/usr/bin/env python3
from pathlib import Path
import os
import subprocess
import tempfile
import tarfile
port=Path(__file__).resolve().parents[1]
work=Path(os.environ.get('HISTB_WORK_ROOT', port.parents[1]))
archive=work/'cache/sources/emuelec-emulationstation-2afe6efec4e09176882d98323bda5d3f664870a7.tar.gz'
with tempfile.TemporaryDirectory() as tmp:
    source=Path(tmp)/'source'
    with tarfile.open(archive) as tar:
        members=[m for m in tar if m.name.endswith(('es-app/src/guis/GuiMenu.cpp','es-core/src/LocaleES.h','es-core/src/LocaleES.cpp','locale/lang/zh_CN/LC_MESSAGES/emulationstation2.po','locale/lang/zh_TW/LC_MESSAGES/emulationstation2.po'))]
        for member in members:
            relative=member.name.partition('/')[2]
            target=source/relative
            target.parent.mkdir(parents=True,exist_ok=True)
            target.write_bytes(tar.extractfile(member).read())
    subprocess.run(['python3',str(port/'components/patch-es-languages.py'),str(source)],check=True)
    menu=(source/'es-app/src/guis/GuiMenu.cpp').read_text()
    choices=[line for line in menu.splitlines() if 'language_choice->add(' in line]
    assert len(choices)==3 and all(any(lang in line for lang in ['en_US','zh_CN','zh_TW']) for line in choices)
    assert 'runSystemCommand("systemctl restart emustation",' not in menu
    assert '#if !defined(WIN32) && defined(HAVE_INTL)' in (source/'es-core/src/LocaleES.h').read_text()
    runtime=Path(tmp)/'runtime'
    subprocess.run(['python3',str(port/'components/stage-es-languages.py'),str(source),str(runtime)],check=True)
    assert sorted(p.name for p in (runtime/'bin/resources/locale').iterdir())==['zh_CN','zh_TW']
print('PASS: three-language menu, supervisor restart, no-gettext PO fallback and Chinese resource staging')
