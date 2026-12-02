#!/usr/bin/env python3
from pathlib import Path
import os, subprocess, tempfile
port=Path(__file__).resolve().parents[1]
text=(port/'rootfs-overlay/usr/bin/histb-emuelec-supervisor').read_text()
with tempfile.TemporaryDirectory() as tmp:
 r=Path(tmp); runtime=r/'runtime';(runtime/'bin').mkdir(parents=True)
 marker=r/'restart.please'; pid=r/'supervisor.pid'
 script=r/'supervisor'
 script.write_text(text.replace('/opt/emuelec',str(runtime)).replace('/var/run/histb-emuelec.pid',str(pid)).replace('/tmp/restart.please',str(marker)))
 child=runtime/'bin/run-emulationstation.sh'
 child.write_text('#!/bin/sh\nn=0; [ ! -f "'+str(r/'count')+'" ] || n=$(cat "'+str(r/'count')+'")\nn=$((n+1)); echo "$n" >"'+str(r/'count')+'"\n[ "$n" != 1 ] || touch "'+str(marker)+'"\nexit 0\n');child.chmod(0o755)
 env=dict(os.environ,HISTB_STORAGE_ROOT=str(r/'storage'),HISTB_FB_DEVICE='/dev/null',HISTB_MALI_DEVICE='/dev/null',HISTB_HEALTH_SECONDS='0')
 p=subprocess.run(['sh',str(script)],env=env,capture_output=True,text=True,timeout=10)
 assert p.returncode==0,p.stderr
 assert (r/'count').read_text().strip()=='2',p.stdout
 assert not marker.exists()
 print('PASS: explicit clean restart relaunches once; plain quit stops')
