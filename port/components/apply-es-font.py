#!/usr/bin/env python3
"""Unify ES/theme text fonts, preserving player/icon glyph fonts."""
from pathlib import Path
import re, shutil, sys, hashlib
port=Path(__file__).resolve().parents[1]
runtime=Path(sys.argv[1])
font=port/'fonts/NotoSansCJKsc-Regular.otf'
expected='2c76254f6fc379fddfce0a7e84fb5385bb135d3e399294f6eeb6680d0365b74b'
if not font.is_file(): raise SystemExit('Missing Noto CJK font')
if hashlib.sha256(font.read_bytes()).hexdigest()!=expected: raise SystemExit('Noto font checksum mismatch')
dest=runtime/'bin/resources/NotoSansCJKsc-Regular.otf'
dest.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(font,dest)
licenses=runtime/'share/licenses/NotoSansCJK';licenses.mkdir(parents=True,exist_ok=True)
shutil.copy2(port/'fonts/OFL.txt',licenses/'OFL.txt')
theme=runtime/'share/emulationstation/themes/Alekfull-NX'
count=0
for p in theme.rglob('*.xml'):
    text=p.read_text()
    def replace(m):
        global count
        if any(s in m.group(1).lower() for s in ('players.ttf','fontawesome','icon')):return m.group(0)
        count+=1
        return '<fontPath>:/NotoSansCJKsc-Regular.otf</fontPath>'
    updated=re.sub(r'<fontPath>(.*?)</fontPath>',replace,text)
    if updated!=text:p.write_text(updated)
print('Unified theme text font references:',count)
if len(sys.argv)>2:
    p=Path(sys.argv[2])/'es-core/src/resources/Font.h'
    text=p.read_text();text=text.replace(':/ubuntu_condensed.ttf',':/NotoSansCJKsc-Regular.otf');p.write_text(text)
