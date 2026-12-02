#!/usr/bin/env python3
"""Adapt legacy EmuELEC quit menus to BusyBox and the explicit restart marker."""
from pathlib import Path
import sys
source=Path(sys.argv[1])
menu=source/'es-app/src/guis/GuiMenu.cpp'
text=menu.read_text()
for label in ('START RETROARCH', 'REBOOT FROM NAND'):
    anchor='\ts->addEntry(_("'+label+'")'
    start=text.find(anchor)
    if start < 0: raise SystemExit('Missing legacy menu: '+label)
    end=text.find('\n\t}, "icon',start)
    end=text.find('\n',end+1)
    text=text[:start]+text[end+1:]
text=text.replace('quitES(QuitMode::QUIT); // HiSTB supervisor restarts the frontend','quitES(QuitMode::RESTART); // HiSTB supervisor consumes restart.please')
text=text.replace('Scripting::fireEvent("quit", "restart");\n\t\t\t   quitES(QuitMode::QUIT);','Scripting::fireEvent("quit", "restart");\n\t\t\t   quitES(QuitMode::RESTART);')
menu.write_text(text)
p=source/'es-core/src/platform.cpp'
text=p.read_text().replace('return system("shutdown -r now");','return system("sync; /sbin/reboot");').replace('return system("shutdown -h now");','return system("sync; /sbin/poweroff");')
p.write_text(text)
