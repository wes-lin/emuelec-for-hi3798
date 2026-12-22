#!/usr/bin/env python3
"""Install a verified standalone native port; EmuELEC owns only this mapping."""
import argparse,json,os
from pathlib import Path
import shutil,subprocess,tempfile

p=argparse.ArgumentParser(description=__doc__)
p.add_argument('name',choices=['sdlpal','revc','nfs3']);p.add_argument('--package',type=Path,required=True)
p.add_argument('--runtime',type=Path,required=True);a=p.parse_args()
workspace=Path(os.environ.get('HISTB_WORKSPACE_ROOT',Path(__file__).resolve().parents[3]))
subprocess.run(['python3',str(workspace/'scripts/port-package.py'),'verify',str(a.package)],check=True)
engine={'sdlpal':'sdlpal','revc':'reVC','nfs3':'nfs3'}[a.name]
launcher={'sdlpal':'sdlpal.sh','revc':'revc.sh','nfs3':'nfs3.run'}[a.name]
for name in [engine,launcher,'licenses/BUILD-INFO']:
 if not (a.package/name).is_file():raise SystemExit('Incomplete native port package: '+name)
parent=a.runtime/'share/ports';parent.mkdir(parents=True,exist_ok=True)
with tempfile.TemporaryDirectory(prefix='.port-install-',dir=parent) as temp:
 stage=Path(temp)/a.name;shutil.copytree(a.package,stage,symlinks=True)
 target=parent/a.name;previous=Path(temp)/'previous'
 if target.exists():target.rename(previous)
 try:stage.rename(target)
 except OSError:
  if previous.exists():previous.rename(target)
  raise
licenses=a.runtime/'share/licenses'/a.name
licenses.mkdir(parents=True,exist_ok=True)
for file in (a.package/'licenses').iterdir():
 if file.is_file():shutil.copy2(file,licenses/file.name)
if a.name=='sdlpal':
 # Preserve the old diagnostic/ABI-check path while launchers use the package folder.
 (a.runtime/'bin').mkdir(parents=True,exist_ok=True)
 compatibility=a.runtime/'bin'/engine
 compatibility.unlink(missing_ok=True)
 compatibility.symlink_to('../share/ports/'+a.name+'/'+engine)
print('Installed standalone port:',parent/a.name)
