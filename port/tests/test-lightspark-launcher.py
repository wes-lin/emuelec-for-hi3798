#!/usr/bin/env python3
"""Exercise the Flash launcher with fake runtime executables, no target hardware."""
import json, os, pathlib, shlex, signal, subprocess, tempfile, time

port = pathlib.Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix='lightspark-launch-') as tmp:
    base = pathlib.Path(tmp)
    runtime = base / 'runtime space'
    storage = base / 'storage'
    for path in ['bin', 'lib', 'share/licenses/lightspark']:
        (runtime / path).mkdir(parents=True)
    (runtime / 'lib/liblightspark.so.0.10').touch()
    (runtime / 'share/licenses/lightspark/SOURCE-REVISION').write_text('test\n')

    def executable(path, text):
        path.write_text(text)
        path.chmod(0o755)

    executable(runtime / 'bin/histb-runtime-exec', '#!/bin/sh\nshift\nexec "$@"\n')
    executable(runtime / 'bin/histb-controller-db-select', '#!/bin/sh\nexit 0\n')
    executable(base / 'guard', '#!/bin/sh\nexit 0\n')
    executable(runtime / 'bin/lightspark', '''#!/usr/bin/env python3
import json, os, pathlib, sys, time
pathlib.Path(os.environ['MOCK_ARGS']).write_text(json.dumps(sys.argv[1:]))
if os.environ.get('MOCK_HOLD'):
    while True:
        time.sleep(.1)
sys.exit(int(os.environ.get('MOCK_EXIT', '0')))
''')

    launcher = base / 'launcher'
    source = (port / 'runtime/bin/run-lightspark.sh').read_text()
    source = source.replace('/usr/bin/histb-storage-guard', shlex.quote(str(base / 'guard')))
    source = source.replace('/var/run/histb-retroarch.lock', shlex.quote(str(base / 'game.lock')))
    source = source.replace('/proc/asound/card0/pcm0p/sub0/status', shlex.quote(str(base / 'audio')))
    (base / 'audio').write_text('closed\n')
    executable(launcher, source)

    rom = base / "测试游戏 (World) '$&.swf"
    rom.touch()
    env = dict(os.environ, HISTB_EE_ROOT=str(runtime), HISTB_STORAGE_ROOT=str(storage),
               MOCK_ARGS=str(base / 'args'), MOCK_EXIT='7')
    env.pop('HISTB_GAMECONTROLLERDB', None)

    result = subprocess.run([str(launcher), str(rom), '--scale', '2'],
                            env=env, capture_output=True)
    assert result.returncode == 7, result.stderr
    # Lightspark's option parser only understands the two-argument form; a
    # combined "--log-level=3" is treated as the movie name and sends the player
    # into its imgui launcher, which cannot initialise on the Mali fbdev EGL
    # surface ("Failed to initialize OpenGL loader!").  Pin the split form.
    assert json.loads((base / 'args').read_text()) == [
        '--fullscreen', '--log-level', '3', str(rom), '--scale', '2'], (base / 'args').read_text()
    # Flash saves live in the same persistent directories as the other systems.
    for name in ['savefiles/flash', 'savestates/flash', 'screenshots/flash',
                 'ee/config/.config/lightspark']:
        assert (storage / name).is_dir(), name
    shared = storage / 'ee/config/.local/share/lightspark'
    assert shared.is_symlink() and shared.resolve() == storage / 'savefiles/flash'

    # A second session must be refused while the first holds the shared lock.
    env['MOCK_EXIT'] = '0'
    holder = subprocess.Popen([str(launcher), str(rom)], env=dict(env, MOCK_HOLD='1'))
    try:
        rejected = subprocess.run([str(launcher), str(rom)], env=env,
                                  capture_output=True, timeout=20)
        assert rejected.returncode == 3, rejected.stderr
    finally:
        holder.send_signal(signal.SIGTERM)
        holder.wait(timeout=10)

    assert subprocess.run([str(launcher), str(base / 'missing.swf')],
                          env=env, capture_output=True).returncode == 1
    missing = runtime / 'bin/lightspark'
    missing.rename(runtime / 'bin/lightspark.off')
    try:
        assert subprocess.run([str(launcher), str(rom)],
                              env=env, capture_output=True).returncode == 1
    finally:
        (runtime / 'bin/lightspark.off').rename(missing)

print('Lightspark launcher: argv, persistent save links, shared lock, '
      'missing ROM and missing player checks passed')
