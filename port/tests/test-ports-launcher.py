#!/usr/bin/env python3
"""Exercise the Ports dispatcher with fake runtime helpers, no target hardware."""
import fcntl, json, os, pathlib, shlex, signal, subprocess, tempfile, time

port = pathlib.Path(__file__).resolve().parents[1]

with tempfile.TemporaryDirectory(prefix='ports-launch-') as tmp:
    base = pathlib.Path(tmp)
    runtime = base / 'runtime space'
    storage = base / 'storage'
    (runtime / 'bin').mkdir(parents=True)
    (storage / 'ee/config').mkdir(parents=True)

    def executable(path, text):
        path.write_text(text)
        path.chmod(0o755)

    executable(runtime / 'bin/histb-controller-db-select',
               '#!/bin/sh\nprintf "mock-controller-db\\n"\n')
    executable(runtime / 'bin/histb-fb-alpha', '''#!/usr/bin/env python3
import os, pathlib, sys
p = pathlib.Path(os.environ['MOCK_ALPHA'])
with open(os.environ['MOCK_JOURNAL'], 'a') as f:
    f.write(sys.argv[1] + '\\n')
if sys.argv[1] == 'get':
    print(p.read_text().strip())
elif sys.argv[1] == 'opaque':
    p.write_text('0 0 0 255 255')
elif sys.argv[1] == 'restore':
    p.write_text(sys.argv[2])
''')

    launcher = base / 'ports-launch'
    source = (port / 'runtime/bin/ports-launch.sh').read_text()
    source = source.replace('/var/run/histb-retroarch.lock',
                            shlex.quote(str(base / 'session.lock')))
    source = source.replace('/proc/asound/card0/pcm0p/sub0/status',
                            shlex.quote(str(base / 'audio')))
    executable(launcher, source)
    (base / 'audio').write_text('closed\n')

    entry = base / "Game Entry (Japan) '$&.run"
    executable(entry, '''#!/usr/bin/env python3
import json, os, pathlib, signal, sys, time
pathlib.Path(os.environ['MOCK_REPORT']).write_text(json.dumps({
    'argv': sys.argv[1:],
    'dispatcher': os.environ.get('HISTB_PORT_DISPATCHER'),
    'ee_root': os.environ.get('HISTB_EE_ROOT'),
    'storage_root': os.environ.get('HISTB_STORAGE_ROOT'),
    'db': os.environ.get('HISTB_GAMECONTROLLERDB'),
    'sdl_db': os.environ.get('SDL_GAMECONTROLLERCONFIG_FILE'),
}))
pathlib.Path(os.environ['MOCK_PID']).write_text(str(os.getpid()))
if os.environ.get('MOCK_HOLD'):
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(143))
    while True:
        time.sleep(0.1)
sys.exit(int(os.environ.get('MOCK_EXIT', '0')))
''')
    alpha = base / 'alpha'
    original = '1 1 23 201 177'
    alpha.write_text(original)
    env = dict(os.environ, HISTB_EE_ROOT=str(runtime),
               HISTB_STORAGE_ROOT=str(storage),
               MOCK_ALPHA=str(alpha), MOCK_JOURNAL=str(base / 'journal'),
               MOCK_REPORT=str(base / 'report'), MOCK_PID=str(base / 'pid'),
               MOCK_EXIT='7')
    env.pop('HISTB_PORT_DISPATCHER', None)

    # Successful launch: dispatcher exports the session context, makes the
    # framebuffer opaque and restores the original value on exit.
    result = subprocess.run([str(launcher), str(entry), '--flag'],
                            env=env, capture_output=True, timeout=15)
    assert result.returncode == 7, result.stderr
    report = json.loads((base / 'report').read_text())
    assert report['argv'] == ['--flag'], report
    assert report['dispatcher'] == '1', report
    assert report['ee_root'] == str(runtime), report
    assert report['storage_root'] == str(storage), report
    assert report['db'] == 'mock-controller-db', report
    assert report['sdl_db'] == 'mock-controller-db', report
    assert alpha.read_text() == original
    assert (base / 'journal').read_text().splitlines() == ['get', 'opaque', 'restore']

    # A held session lock is refused with exit code 3.
    lock = open(base / 'session.lock', 'a+')
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    try:
        rejected = subprocess.run([str(launcher), str(entry)], env=dict(env, HISTB_PORT_LOCK_WAIT='0'),
                                  capture_output=True, timeout=15)
        assert rejected.returncode == 3, rejected.stderr
        assert b'already running' in rejected.stderr
    finally:
        lock.close()

    # A busy PCM refuses the launch too instead of hanging.
    (base / 'audio').write_text('running\n')
    try:
        rejected = subprocess.run([str(launcher), str(entry)],
                                  env=dict(env, HISTB_PORT_AUDIO_WAIT='0'),
                                  capture_output=True, timeout=15)
        assert rejected.returncode == 3, rejected.stderr
        assert b'Audio device is busy' in rejected.stderr
    finally:
        (base / 'audio').write_text('closed\n')

    # Signals are forwarded to the entry, the child does not survive, and the
    # parent still restores the framebuffer alpha.
    (base / 'pid').unlink()
    holder = subprocess.Popen([str(launcher), str(entry)],
                              env=dict(env, MOCK_HOLD='1'))
    try:
        for _ in range(100):
            if (base / 'pid').exists():
                break
            time.sleep(0.05)
        else:
            raise AssertionError('entry did not start')
        holder.send_signal(signal.SIGTERM)
        holder.wait(timeout=10)
    finally:
        if holder.poll() is None:
            holder.kill()
            holder.wait(timeout=10)
    assert holder.returncode == 143, holder.returncode
    assert alpha.read_text() == original
    try:
        os.kill(int((base / 'pid').read_text()), 0)
    except ProcessLookupError:
        pass
    else:
        raise AssertionError('entry remains after dispatcher termination')

    # Argument/entry validation keeps its documented exit codes.
    assert subprocess.run([str(launcher)], env=env, capture_output=True).returncode == 2
    assert subprocess.run([str(launcher), str(base / 'missing.run')],
                          env=env, capture_output=True).returncode == 1
    plain = base / 'plain.run'
    plain.write_text('#!/bin/sh\n')
    plain.chmod(0o644)
    assert subprocess.run([str(launcher), str(plain)],
                          env=env, capture_output=True).returncode == 1

print('Ports dispatcher: env/handover, framebuffer alpha, session lock, '
      'audio wait, signal forwarding and entry validation passed')
