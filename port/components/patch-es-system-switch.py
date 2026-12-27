#!/usr/bin/env python3
"""Add the dynamic boot-medium switch entry to the EmuELEC quit menu.

The label depends on the medium this frontend is running from: internal (eMMC)
offers switching to the external system, external (TF/USB) offers switching to
the internal system.  The switch is shared by every system on the board
(HisiELEC, EmuELEC, Debian, ...), so no product name appears in the labels.
The choice is persistent until the user switches again.
Both English source strings and the zh_CN / zh_TW PO translations are handled
here so a fresh build keeps all three languages.
"""
from pathlib import Path
import sys

source = Path(sys.argv[1])
menu_path = source / 'es-app/src/guis/GuiMenu.cpp'
text = menu_path.read_text()
if 'SYSTEM_SWITCH_HELPER' in text:
    raise SystemExit('System switch menu already patched')

function_anchor = 'void GuiMenu::openQuitMenu_batocera_static(Window *window, bool quickAccessMenu)'
if text.count(function_anchor) != 1:
    raise SystemExit('Expected exactly one openQuitMenu_batocera_static definition')

helper = '''// SYSTEM_SWITCH_HELPER: the boot-medium switch is shared by every system on
// this board, so its labels carry no product name.  The running medium decides
// the target: internal storage offers the external system, a removable medium
// (TF card or USB stick) offers the internal system.
static bool systemSwitchAvailable()
{
\treturn Utils::FileSystem::exists("/usr/sbin/histb-system-switch");
}

static bool systemSwitchToExternal()
{
\tstd::string cmdline = Utils::FileSystem::readAllText("/proc/cmdline");
\tsize_t pos = cmdline.find("root=");
\tif (pos == std::string::npos)
\t\treturn false;
\tsize_t start = pos + 5;
\tsize_t end = cmdline.find_first_of(" \\t\\r\\n", start);
\tstd::string root = cmdline.substr(start, end == std::string::npos ? std::string::npos : end - start);
\treturn root == "/dev/mmcblk0p8" || root == "/dev/mmcblk0";
}

static void systemSwitchMenu(Window* window)
{
\tbool external = systemSwitchToExternal();
\tstd::string prompt = external ? _("REALLY SWITCH TO THE EXTERNAL SYSTEM?")
\t                              : _("REALLY SWITCH TO THE INTERNAL SYSTEM?");
\twindow->pushGui(new GuiMsgBox(window, prompt, _("YES"), [window] {
\t\tint rc = runSystemCommand("/usr/sbin/histb-system-switch switch", "", nullptr);
\t\tif (rc != 0)
\t\t\twindow->pushGui(new GuiMsgBox(window, _("SYSTEM SWITCH FAILED"), _("OK")));
\t\telse
\t\t\tquitES(QuitMode::QUIT);
\t}, _("NO"), nullptr));
}

'''
text = text.replace(function_anchor, helper + function_anchor)

shutdown_anchor = '\ts->addEntry(_("SHUTDOWN SYSTEM"), false, [window] {'
if text.count(shutdown_anchor) != 1:
    raise SystemExit('Expected exactly one SHUTDOWN SYSTEM anchor')
block = '''\tif (systemSwitchAvailable())
\t\ts->addEntry(systemSwitchToExternal() ? _("SWITCH TO EXTERNAL SYSTEM") : _("SWITCH TO INTERNAL SYSTEM"), false, [window] {
\t\t\tsystemSwitchMenu(window);
\t\t}, "iconRestart");

'''
text = text.replace(shutdown_anchor, block + shutdown_anchor)
menu_path.write_text(text)

# Translations: the PO loader reads simple single-line msgid/msgstr pairs.
po_entries = {
    'zh_CN': {
        'SWITCH TO EXTERNAL SYSTEM': '切换到外部系统',
        'SWITCH TO INTERNAL SYSTEM': '切换到内部系统',
        'REALLY SWITCH TO THE EXTERNAL SYSTEM?': '确定切换到外部系统吗？',
        'REALLY SWITCH TO THE INTERNAL SYSTEM?': '确定切换到内部系统吗？',
        'SYSTEM SWITCH FAILED': '系统切换失败',
    },
    'zh_TW': {
        'SWITCH TO EXTERNAL SYSTEM': '切換到外部系統',
        'SWITCH TO INTERNAL SYSTEM': '切換到內部系統',
        'REALLY SWITCH TO THE EXTERNAL SYSTEM?': '確定切換到外部系統嗎？',
        'REALLY SWITCH TO THE INTERNAL SYSTEM?': '確定切換到內部系統嗎？',
        'SYSTEM SWITCH FAILED': '系統切換失敗',
    },
}
for language, entries in po_entries.items():
    po = source / 'locale/lang' / language / 'LC_MESSAGES/emulationstation2.po'
    if not po.is_file():
        raise SystemExit('Missing PO file: ' + str(po))
    content = po.read_text()
    extra = ''
    for msgid, msgstr in entries.items():
        if 'msgid "' + msgid + '"' in content:
            continue
        extra += '\nmsgid "' + msgid + '"\nmsgstr "' + msgstr + '"\n'
    if extra:
        if not content.endswith('\n'):
            content += '\n'
        po.write_text(content + extra)
