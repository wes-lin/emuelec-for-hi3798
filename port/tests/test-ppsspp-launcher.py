#!/usr/bin/env python3
"""Exercise the actual launcher with fake runtime executables, no target hardware."""
import json, os, pathlib, shlex, signal, subprocess, tempfile, time
port=pathlib.Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix='ppsspp-launch-') as tmp:
    base=pathlib.Path(tmp);runtime=base/'runtime space';storage=base/'storage'
    for path in ['bin','share/ppsspp/assets','etc/ppsspp']:(runtime/path).mkdir(parents=True)
    (runtime/'share/ppsspp/assets/ppge_atlas.zim').touch()
    for file in (port/'runtime/etc/ppsspp').iterdir():
        (runtime/'etc/ppsspp'/file.name).write_text(file.read_text())
    def executable(path,text):path.write_text(text);path.chmod(0o755)
    executable(runtime/'bin/histb-runtime-exec','#!/bin/sh\nshift\nexec "$@"\n')
    executable(runtime/'bin/histb-controller-db-select','#!/bin/sh\nexit 0\n')
    executable(base/'guard','#!/bin/sh\nexit 0\n')
    executable(runtime/'bin/histb-fb-alpha', '''#!/usr/bin/env python3
import os,pathlib,sys
p=pathlib.Path(os.environ['MOCK_ALPHA'])
with open(os.environ['MOCK_JOURNAL'],'a') as f:f.write(sys.argv[1]+'\\n')
if sys.argv[1]=='get':print(p.read_text().strip())
elif sys.argv[1]=='opaque':p.write_text('0 0 0 255 255')
elif sys.argv[1]=='restore':p.write_text(sys.argv[2])
''')
    executable(runtime/'bin/PPSSPPSDL','''#!/usr/bin/env python3
import json,os,pathlib,sys,time
pathlib.Path(os.environ['MOCK_ARGS']).write_text(json.dumps(sys.argv[1:]))
pathlib.Path(os.environ['MOCK_PID']).write_text(str(os.getpid()))
if os.environ.get('MOCK_HOLD'):
    while True:time.sleep(.1)
sys.exit(int(os.environ.get('MOCK_EXIT','0')))
''')
    launcher=base/'launcher'
    source=(port/'runtime/bin/run-ppsspp.sh').read_text()
    source=source.replace('/usr/bin/histb-storage-guard',shlex.quote(str(base/'guard')))
    source=source.replace('/var/run/histb-retroarch.lock',shlex.quote(str(base/'game.lock')))
    source=source.replace('/proc/asound/card0/pcm0p/sub0/status',shlex.quote(str(base/'audio')))
    (base/'audio').write_text('closed\n');executable(launcher,source)
    rom=base/"测试游戏 (Japan) '$&.iso";rom.touch()
    alpha=base/'alpha';original='1 1 23 201 177';alpha.write_text(original)
    env=dict(os.environ,HISTB_EE_ROOT=str(runtime),HISTB_STORAGE_ROOT=str(storage),MOCK_ALPHA=str(alpha),
             MOCK_JOURNAL=str(base/'journal'),MOCK_ARGS=str(base/'args'),MOCK_PID=str(base/'pid'),MOCK_EXIT='7')
    result=subprocess.run([str(launcher),str(rom),'--debug'],env=env,capture_output=True)
    assert result.returncode==7,result.stderr
    assert alpha.read_text()==original
    assert json.loads((base/'args').read_text())==['--fullscreen','--pause-menu-exit',str(rom),'--debug']
    cfg=storage/'ee/config/.config/ppsspp/PSP'
    for name,target in [('SAVEDATA','savefiles'),('PPSSPP_STATE','savestates'),('SCREENSHOT','screenshots')]:
        assert (cfg/name).is_symlink() and (cfg/name).resolve()==storage/target/'psp'
    # Shipped God of War tuning must reach a fresh config directory.
    gow = cfg/'SYSTEM/UCUS98737_ppsspp.ini'
    assert gow.is_file(), sorted(x.name for x in (cfg/'SYSTEM').iterdir())
    gow_text = gow.read_text()
    for line in ('FrameSkip = 1', 'AutoFrameSkip = True', 'FastMemoryAccess = True'):
        assert line in gow_text, line
    # The 30 fps compat flag belongs to the shipped upstream database, not to a
    # per-user override file.
    assert not (cfg/'SYSTEM/compat.ini').exists(), 'launcher must not seed a compat.ini override'
    assert 'MacAddress' not in gow_text, 'game config must not carry another device identity'
    # A user-tuned game config is never overwritten on the next launch.
    gow.write_text('FrameSkip = 0\n')
    env['MOCK_EXIT'] = '0'
    assert subprocess.run([str(launcher), str(rom)], env=env).returncode == 0
    assert gow.read_text() == 'FrameSkip = 0\n', gow.read_text()
    gow.write_text(gow_text)
    env['MOCK_EXIT'] = '7'
    ini=cfg/'SYSTEM/ppsspp.ini';ini.write_text('[SystemParam]\nMemStickSize = 2\n')
    env['MOCK_EXIT']='0'
    assert subprocess.run([str(launcher),str(rom)],env=env).returncode==0
    assert ini.read_text()=='[SystemParam]\nMemStickSize = 2\n'
    (base/'pid').unlink();holder=subprocess.Popen([str(launcher),str(rom)],env=dict(env,MOCK_HOLD='1'))
    try:
        for _ in range(100):
            if (base/'pid').exists():break
            time.sleep(.05)
        else:raise AssertionError('game did not start')
        rejected=subprocess.run([str(launcher),str(rom)],env=env,capture_output=True,timeout=15)
        assert rejected.returncode==3,rejected.stderr
    finally:
        holder.send_signal(signal.SIGTERM);holder.wait(timeout=10)
    assert holder.returncode==143 and alpha.read_text()==original
    try:os.kill(int((base/'pid').read_text()),0)
    except ProcessLookupError:pass
    else:raise AssertionError('child remains after launcher termination')
    assert subprocess.run([str(launcher),str(base/'missing.iso')],env=env,capture_output=True).returncode==1
print('PPSSPP launcher: argv, defaults, persistent links, user config, failure/signal alpha restore, shared lock and missing ROM passed')
