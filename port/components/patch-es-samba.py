#!/usr/bin/env python3
"""Add the same Samba menu contract to both supported frontend versions."""
import pathlib
import sys

path = pathlib.Path(sys.argv[1]) / 'es-app/src/guis/GuiMenu.cpp'
text = path.read_text()
if 'ENABLE SAMBA FILE SHARING' in text:
    raise SystemExit('Samba menu already patched')
anchor = '\t\ts->addWithLabel(_("ENABLE SSH"), sshd_enabled);'
if text.count(anchor) != 1:
    raise SystemExit('Expected exactly one SSH menu anchor')
# Insert before SSH row. Independent of the upstream SSH callback version.
block = '''
        auto samba_enabled = std::make_shared<SwitchComponent>(mWindow);
        bool sambaAvailable = Utils::FileSystem::exists("/usr/bin/histb-samba");
        bool sambaWasEnabled = sambaAvailable && SystemConf::getInstance()->get("ee_samba.enabled") == "1";
        samba_enabled->setState(sambaWasEnabled);
        s->addWithLabel(_("ENABLE SAMBA FILE SHARING"), samba_enabled);
        s->addSaveFunc([samba_enabled, sambaAvailable, sambaWasEnabled, window]
        {
            if (!samba_enabled->changed())
                return;
            bool enabled = samba_enabled->getState();
            if (!sambaAvailable)
            {
                samba_enabled->setState(false);
                window->pushGui(new GuiMsgBox(window, _("SAMBA IS NOT AVAILABLE IN THIS IMAGE")));
                return;
            }
            int rc = runSystemCommand(enabled ? "/usr/bin/histb-samba enable" : "/usr/bin/histb-samba disable", "", nullptr);
            if (rc != 0)
            {
                samba_enabled->setState(sambaWasEnabled);
                window->pushGui(new GuiMsgBox(window, _("SAMBA CONFIGURATION ERROR - CHECK ACCOUNT AND SERVICE")));
                return;
            }
            SystemConf::getInstance()->set("ee_samba.enabled", enabled ? "1" : "0");
            SystemConf::getInstance()->saveSystemConf();
        });

'''
text = text.replace(anchor, block + anchor)
path.write_text(text)
