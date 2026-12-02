#!/usr/bin/env python3
"""Stage only Chinese PO resources; English uses source strings, fonts stay intact."""
from pathlib import Path
import shutil
import sys
source, runtime = map(Path, sys.argv[1:])
for lang in ('zh_CN', 'zh_TW'):
    po = source/'locale/lang'/lang/'LC_MESSAGES/emulationstation2.po'
    if not po.is_file():
        raise SystemExit(f'Missing translation: {po}')
    target = runtime/'bin/resources/locale'/lang/'emulationstation2.po'
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(po, target)
print('Staged EmulationStation zh_CN / zh_TW; English uses source text')
