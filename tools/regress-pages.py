#!/usr/bin/env python3
"""Cold-start actual registered Activities; fail on launch errors as well as target crashes."""
from pathlib import Path
import argparse,subprocess,json,time,os,re,hashlib,shlex,xml.etree.ElementTree as ET

p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--repo',type=Path,default=Path(__file__).resolve().parent.parent)
p.add_argument('--device',default='emulator-5554')
p.add_argument('--package',default='io.github.blancatora.orionekox')
p.add_argument('--out',type=Path)
p.add_argument('--waifu-agent',help='Existing controlled Agent ID for the real files-to-waifu entry')
p.add_argument('--start',type=int,default=0)
p.add_argument('--limit',type=int)
a=p.parse_args();manifest=a.repo/'TMessagesProj/src/main/AndroidManifest.xml'
a.out=a.out or a.repo/'build/page-regression'/time.strftime('%Y%m%d-%H%M%S');a.out.mkdir(parents=True,exist_ok=True)
adb=[str(Path(os.environ.get('ANDROID_HOME',str(Path.home()/'orioneko-toolchain/android-sdk')))/'platform-tools/adb'),'-s',a.device]
ns='{http://schemas.android.com/apk/res/android}';application=ET.parse(manifest).getroot().find('application')
activities=sorted(n.get(ns+'name') for n in application.findall('activity') if n.get(ns+'name','').startswith('org.telegram.ox.ui.'))
if a.start<0 or a.start>=len(activities) or a.limit is not None and a.limit<1:p.error('selected Activity range must be nonempty')
selected=activities[a.start:a.start+a.limit if a.limit is not None else None]
def call(*args):
 if args and args[0]=='shell':args=('shell',shlex.join(args[1:]))
 return subprocess.run(adb+list(args),capture_output=True,text=True,timeout=30)
def checked(*args):
 result=call(*args);result.check_returncode();return result.stdout.strip()
def crashes():
 raw=checked('logcat','-b','crash','-d','-v','long')
 return {x for x in re.split(r'(?m)(?=^\[\s)',raw) if 'FATAL EXCEPTION' in x and re.search(r'Process: '+re.escape(a.package)+r'(?=[:,\s])',x)}
def top_is(name,seconds=12):
 deadline=time.monotonic()+seconds
 while time.monotonic()<deadline:
  raw=checked('shell','dumpsys','activity','activities')
  if any('topResumedActivity=' in line and a.package+'/'+name in line for line in raw.splitlines()):return True
  time.sleep(.15)
 return False

def start(component,*extra):
 result=call('shell','am','start','-W','-f','0x18000000','-n',a.package+'/'+component,*extra)
 return result.returncode==0 and 'Status: ok' in result.stdout,result.stdout+result.stderr

def waifu_entry():
 if not a.waifu_agent:return False,'Needs --waifu-agent; no entry context was invented.'
 ok,log=start('org.telegram.ox.ui.files.OxFilesActivity','--es','agent_id',a.waifu_agent)
 if not ok:return False,log
 remote='/data/local/tmp/ox-page-startup.xml'
 try:
  for _ in range(4):
   checked('shell','rm','-f',remote);result=call('shell','uiautomator','dump',remote)
   if result.returncode:continue
   try:root=ET.fromstring(checked('shell','cat',remote))
   except (ET.ParseError,subprocess.CalledProcessError):continue
   nodes=[n for n in root.iter('node') if n.get('text')=='waifu.md']
   if len(nodes)==1:
    x1,y1,x2,y2=map(int,re.findall(r'\d+',nodes[0].get('bounds')));checked('shell','input','tap',str((x1+x2)//2),str((y1+y2)//2));return top_is('org.telegram.ox.ui.files.OxWaifuActivity'),log+'\nReal waifu.md row touched in the selected Agent files page.'
  return False,log+'\nNo unique waifu.md row.'
 finally:call('shell','rm','-f',remote)

path=checked('shell','pm','path',a.package).splitlines()[0].removeprefix('package:')
apk_sha=checked('shell','sha256sum',path).split()[0];results=[]
for index,component in enumerate(selected,a.start):
 pending={'index':index,'component':component,'installed_sha256':apk_sha,'phase':'preflight','epoch':time.time()}
 (a.out/'pending.json').write_text(json.dumps(pending,ensure_ascii=False,indent=2))
 checked('shell','am','force-stop',a.package);before=crashes();method='direct'
 if component=='org.telegram.ox.ui.files.OxWaifuActivity' and a.waifu_agent:
  method='actual Agent files row';ok,log=waifu_entry()
 elif component=='org.telegram.ox.ui.settings.OxStartupSettingsActivity' and a.package.endswith('.debug'):
  method='existing debug startup entry invoking actual Activity';ok,log=start('org.telegram.ox.ui.shell.OxMaterialQaActivity','--es','kind','startup-settings');ok=ok and top_is(component)
 else:ok,log=start(component)
 pending.update(phase='launched_observing',launch_succeeded=ok,entry_method=method,launch_output=log);(a.out/'pending.json').write_text(json.dumps(pending,ensure_ascii=False,indent=2))
 time.sleep(2);new=crashes()-before
 pending.update(phase='complete');(a.out/'pending.json').write_text(json.dumps(pending,ensure_ascii=False,indent=2))
 record={'component':component,'launch_succeeded':ok,'entry_method':method,'new_target_java_fatal_count':len(new),'pass':ok and not new,'launch_output':log,'target_fatals':sorted(new)};results.append(record)
 (a.out/'results.json').write_text(json.dumps(results,ensure_ascii=False,indent=2)+'\n')
 print(('PASS' if record['pass'] else 'FAIL')+' '+component,flush=True)
summary={'registered_main_activities':len(activities),'selected_activities':len(selected),'pass':sum(bool(r['pass']) for r in results),'launch_failures':sum(not r['launch_succeeded'] for r in results),'new_target_java_fatals':sum(r['new_target_java_fatal_count'] for r in results),'all_pass':all(r['pass'] for r in results),'serial':a.device,'package':a.package,'installed_sha256':apk_sha,'manifest_sha256':hashlib.sha256(manifest.read_bytes()).hexdigest(),'start':a.start,'limit':a.limit,'excluded_non_activity_ui_declarations':{kind:sum(n.get(ns+'name','').startswith('org.telegram.ox.ui.') for n in application.iter(kind)) for kind in ['activity-alias','service','receiver','action']},'scope':'Main Activities only, actual launch checked, two-second startup Java fatal observation per page. No logcat clear, production data clear, service/receiver launch as Activity, or full interaction/render/native-crash claim.'}
(a.out/'summary.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2)+'\n');print(json.dumps(summary,ensure_ascii=False),flush=True)
raise SystemExit(0 if summary['all_pass'] else 1)
