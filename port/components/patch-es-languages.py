#!/usr/bin/env python3
"""Keep three UI languages and use the BusyBox frontend supervisor to restart."""
from pathlib import Path
import re
import sys
source = Path(sys.argv[1])
p = source/'es-app/src/guis/GuiMenu.cpp'
text = p.read_text()
lines = text.splitlines(keepends=True)
removed = 0
for i, line in enumerate(lines):
    if re.search(r'language_choice->add\(', line) and not any('"'+lang+'"' in line for lang in ('en_US', 'zh_CN', 'zh_TW')):
        lines[i] = ''
        removed += 1
text = ''.join(lines)
if removed == 0:
    raise SystemExit('Expected upstream language choices')
old = 'runSystemCommand("systemctl restart emustation", "", nullptr);'
if text.count(old) != 1 and 'language_choice->changed() && SystemConf::getInstance()->set' not in text:
    raise SystemExit('Unknown language save implementation')
text = text.replace(old, 'Scripting::fireEvent("quit", "restart");\n                    quitES(QuitMode::QUIT); // HiSTB supervisor restarts the frontend')
p.write_text(text)
# Linux builds without gettext otherwise define _(x) as identity and silently
# ignore translations. Reuse the bundled PO loader, not Windows platform code.
for name in ('LocaleES.h', 'LocaleES.cpp'):
    target = source/'es-core/src'/name
    code = target.read_text()
    code = code.replace('#if !defined(WIN32)\n', '#if !defined(WIN32) && defined(HAVE_INTL)\n', 1)
    if name == 'LocaleES.h':
        code = code.replace('static const bool isRTL();\n\n\tstatic const void reset()',
            'static std::string init(std::string, std::string) { return ""; }\n\tstatic const bool isRTL();\n\n\tstatic const void reset()')
        code = code.replace('#define _U(x) Utils::String::convertFromWideString(L ## x)',
            '#if defined(WIN32)\n#define _U(x) Utils::String::convertFromWideString(L ## x)\n#else\n#define _U(x) x\n#endif')
    else:
        code = code.replace('#include "LocaleES.h"', '#include "LocaleES.h"\n#include "Log.h"', 1)
    target.write_text(code)
# The legacy PO loader exposes a useful runtime verification without screenshots.
locale = source/'es-core/src/LocaleES.cpp'
if locale.is_file():
    code = locale.read_text()
    anchor = '\t\t}\n\t}\n}\n\n#endif'
    if code.count(anchor) == 1:
        code = code.replace(anchor, '\t\t}\n\t}\n\tLOG(LogInfo) << "HiSTB locale loaded: " << mCurrentLanguage << " entries=" << mItems.size() << " MAIN MENU=" << getText("MAIN MENU");\n}\n\n#endif')
        locale.write_text(code)
