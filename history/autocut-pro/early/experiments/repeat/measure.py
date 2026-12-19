from pathlib import Path
import os,sys,shutil,json
from benchmark_suite import run_monitored_subprocess,_prepare_upstream_md_for_cut
os.chdir(os.path.dirname(os.path.abspath(__file__)))
def run(k,*arg):
 import time; time.sleep(3)
 res=run_monitored_subprocess([sys.executable,'-m',*arg],Path.cwd())
 for s in ['stderr','stdout']:Path(k+'.'+s).write_text(res.pop(s),encoding='utf8')
 Path(k+'.json').write_text(json.dumps(res,indent=2))
 print(k,res,flush=True)
 if res['returncode']:print(Path(k+'.stderr').read_text()[-1300:])
f='input_real_talk.mp4'
run('up','autocut','-t',f,'--whisper-mode','whisper','--whisper-model','small','--device','cuda','--lang','zh','--force')
m=Path(f).with_suffix('.md')
if m.exists():
 shutil.copy2(m,'raw.md')
 _prepare_upstream_md_for_cut(m)
 run('cut','autocut','-c',f,str(m.with_suffix('.srt')),str(m),'--force')
for k,ct in [('fp','float16'),('int','int8_float16')]:
 run(k,'autocut_pro','transcribe',f,'--batched','--compute-type',ct,'--out-dir',k)
run('pro','autocut_pro','cut',f,'--batched','--burn-subtitles','--max-sub-chars','18','-o','pro.mp4')

