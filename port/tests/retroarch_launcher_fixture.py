"""Run the real launch script with a mock emulator and isolated host paths."""
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys

PORT = Path(__file__).resolve().parents[1]


def config(path):
    """Model the pinned parser's first-key-wins and in-order #include."""
    values = {}
    for line in path.read_text().splitlines():
        match = re.fullmatch(r'#include "([^"]+)"', line)
        if match:
            for key, value in config(path.parent / match[1]).items():
                values.setdefault(key, value)
            continue
        match = re.fullmatch(r'\s*(\w+)\s+=\s+"([^"]*)"\s*', line)
        if match:
            values.setdefault(*match.groups())
    return values


class Launcher:
    def __init__(self, base, launcher=PORT / "runtime/bin/run-retroarch.sh"):
        self.base = base
        self.storage = base / "storage space"
        self.runtime = base / "runtime space"
        self.tf = base / "media/emuelec-tf"
        self.home = self.storage / "ee/config"
        self.overrides = self.home / ".config/retroarch/config"
        self.primary = self.home / "retroarch-histb-runtime.cfg"
        self.base_config = self.runtime / "etc/retroarch.cfg"
        self.frontend = self.storage / ".config/emuelec/configs/emuelec.conf"
        self.journal = base / "invocation.json"
        self.launcher = base / "launcher"
        self.audio = base / "asound-status"
        self.defaults = self.runtime / "etc/retroarch-core-defaults"
        for directory in (self.frontend.parent, self.runtime / "bin", self.tf):
            directory.mkdir(parents=True)
        shutil.copytree(PORT / "runtime/etc/retroarch-core-defaults", self.defaults)
        shutil.copyfile(PORT / "retroarch-histb.cfg", self.base_config)
        self.audio.write_text("closed\n")

        # Redirect only the host paths and TF mount allowlist; run the entire
        # launcher including configuration publication and the child invocation.
        script = launcher.read_text()
        replacements = {
            "/var/run/histb-retroarch.lock": shlex.quote(str(base / "lock")),
            "/proc/asound/card0/pcm0p/sub0/status": shlex.quote(str(self.audio)),
            "/usr/bin/histb-storage-guard": shlex.quote(str(base / "guard")),
            "/usr/bin/histb-tf-core-select": shlex.quote(str(base / "tf-core-select")),
            "/var/run/histb-tf-storage.env": shlex.quote(str(base / "tf.env")),
            "/media/*|/mnt/*": shlex.quote(str(self.tf.parent)) + "/*|/mnt/*",
        }
        for old, new in replacements.items():
            assert old in script, old
            script = script.replace(old, new)
        (base / "tf.env").write_text(f"mount={self.tf}\n")
        self.executable(self.launcher, script)
        self.executable(base / "guard", "#!/bin/sh\nexit 0\n")
        self.executable(base / "tf-core-select", '#!/bin/sh\n[ -n "$MOCK_TF_CORE" ] || exit 1\nprintf "%s\\n" "$MOCK_TF_CORE"\n')
        self.executable(self.runtime / "bin/histb-runtime-exec", '#!/bin/sh\nshift\nexec "$@"\n')
        self.executable(self.runtime / "bin/histb-controller-db-select", '#!/bin/sh\nprintf "%s\\n" mock-controller-db\n')
        self.executable(self.runtime / "bin/retroarch", f"#!/bin/sh\nexec python3 -B {shlex.quote(__file__)} \"$@\"\n")

    @staticmethod
    def executable(path, text):
        path.write_text(text)
        path.chmod(0o755)

    @staticmethod
    def touch(path):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.touch()
        return path

    def launch(self, core, rom, *args, tf_core="", expected=0):
        self.touch(self.runtime / f"lib/libretro/{core}_libretro.so")
        self.journal.unlink(missing_ok=True)
        env = dict(os.environ, HISTB_EE_ROOT=str(self.runtime), HISTB_STORAGE_ROOT=str(self.storage),
                   HISTB_AUDIO_WAIT="0", HISTB_RETROARCH_LOCK_WAIT="0", MOCK_TF_CORE=str(tf_core),
                   MOCK_JOURNAL=str(self.journal), MOCK_CORE_NAME={"melonds": "melonDS", "flycast_naomi": "Flycast"}.get(core, core))
        result = subprocess.run(["sh", self.launcher, core, rom, *args], env=env, text=True,
                                capture_output=True, timeout=15)
        assert result.returncode == expected, (result.returncode, result.stderr)
        invocation = json.loads(self.journal.read_text()) if self.journal.exists() else None
        return result, invocation


if __name__ == "__main__":
    # RetroArch opens its primary file at startup, then reopens the same file
    # with its own override stack (not the original appendconfig) on game load.
    argv = sys.argv[1:]
    assert argv[0] == "--config" and argv[2] == "-L" and "--appendconfig" not in argv, argv
    initial = config(Path(argv[1]))
    reloaded = config(Path(argv[1]))
    rom = Path(argv[4])
    core = os.environ["MOCK_CORE_NAME"]
    override_dir = Path(initial["rgui_config_directory"]) / core
    loaded = []
    for name in (core, rom.parent.name, rom.stem):
        override = override_dir / f"{name}.cfg"
        if override.is_file():
            reloaded.update(config(override))
            loaded.append(name)
    Path(os.environ["MOCK_JOURNAL"]).write_text(json.dumps(dict(
        argv=argv, initial=initial, reloaded=reloaded, overrides=loaded,
        home=os.environ["HOME"], xdg=os.environ["XDG_CONFIG_HOME"],
    )))
