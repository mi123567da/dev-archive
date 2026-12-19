from pathlib import Path
import os, ctypes as c, subprocess as sp, hashlib, json, uuid, time
from ctypes.wintypes import DWORD, WORD, HANDLE, LPCWSTR, BOOL
import argparse, sys
parser=argparse.ArgumentParser(description="Render a continuous 60 fps Godot film on a private Windows desktop and verify the full decode")
target=parser.add_mutually_exclusive_group(required=True)
target.add_argument('--main-pack',type=Path)
target.add_argument('--source',type=Path)
parser.add_argument('--godot',type=Path,default=Path("godot.exe"))
parser.add_argument('--output',type=Path,required=True,help="new directory only")
mode=parser.add_mutually_exclusive_group()
mode.add_argument("--dry",action="store_true",help="headless timeline only")
mode.add_argument("--probe",action="store_true",help="sparse frame checks only")
a=parser.parse_args()
base=Path(__file__).resolve().parent
pack=(a.main_pack or a.source).resolve(strict=True)
if a.source and (not pack.is_relative_to(base) or not (pack/'project.godot').is_file()):parser.error("Use an isolated source copy")
if a.source and not a.dry:parser.error("The development copy is only for the offline rehearsal")
if a.main_pack and not pack.is_file():parser.error("Expected EXE or PCK")
exe=a.godot.resolve(strict=True)
work=(base/a.output).resolve()
if not work.is_relative_to(base) or work==base:parser.error('Pass a new subdirectory of '+str(base))
work.mkdir(parents=True,exist_ok=False)

for key in ['APPDATA','LOCALAPPDATA','TEMP','TMP','USERPROFILE','HOME']:
    d=work/key
    d.mkdir()
    os.environ[key]=str(d)
for key in ['PISHAN_STAGE6_TEST_APPDATA','PISHAN_STATE_TEST_APPDATA']:
    os.environ[key]=os.environ['APPDATA']
os.environ['__GL_SHADER_DISK_CACHE']='0'
os.environ['__GL_SHADER_DISK_CACHE_PATH']=str(work/'TEMP')
(work/'frames').mkdir()

os.chdir(work)
class SI(c.Structure):
    _fields_=[('cb',DWORD),('reserved',LPCWSTR),('desktop',LPCWSTR),('title',LPCWSTR)]+[(f'x{i}',DWORD) for i in range(7)]+[('flags',DWORD),('show',WORD),('cb2',WORD),('r',HANDLE),('stdin',HANDLE),('stdout',HANDLE),('stderr',HANDLE)]
class PI(c.Structure):
    _fields_=[('process',HANDLE),('thread',HANDLE),('pid',DWORD),('tid',DWORD)]
u=c.WinDLL('user32',use_last_error=True)
k=c.WinDLL('kernel32',use_last_error=True)
u.CreateDesktopW.restype=HANDLE
name='OffscreenQA'+uuid.uuid4().hex
desk=u.CreateDesktopW(name,None,None,0,0x1ff,None)
if not desk: raise c.WinError(c.get_last_error())
si=SI(cb=c.sizeof(SI),desktop=name,flags=1,show=0)
pi=PI()
args=[str(exe),'--main-pack' if a.main_pack else '--path',str(pack),'--no-focus','--audio-driver','Dummy','--resolution','1280x720','--position','-16000,-16000','--fixed-fps','60','--disable-vsync','--disable-crash-handler','--quit-after','4400','--log-file',str(work/'engine.log'),'--script',str(base/'trace.gd'),'--',str(work)]
if a.dry:
    args.insert(1,"--headless")
    args.append("--dry")
elif a.probe:args.append("--probe")
def digest():
    with (pack if a.main_pack else pack/'project.godot').open('rb') as fp:return hashlib.file_digest(fp,'sha256').hexdigest()
meta=dict(pack=str(pack),mode="source" if a.source else "main-pack",sha256=digest(),desktop=name,cmd=args,trace_sha256=hashlib.sha256((base/'trace.gd').read_bytes()).hexdigest())
print(work,flush=True)
try:
    if not k.CreateProcessW(str(exe),c.create_unicode_buffer(sp.list2cmdline(args)),None,None,False,0x08004000,None,str(work),c.byref(si),c.byref(pi)):raise c.WinError(c.get_last_error())
    proc=HANDLE(pi.process)
    if k.WaitForSingleObject(proc,180000 if a.dry else 2100000)!=0:
        k.TerminateProcess(proc,9)
        k.WaitForSingleObject(proc,3000)
    code=DWORD()
    k.GetExitCodeProcess(proc,c.byref(code))
    k.CloseHandle(proc)
    k.CloseHandle(HANDLE(pi.thread))
    meta.update(exit=code.value,sha256_after=digest())
    Path('evidence.json').write_text(json.dumps(meta,ensure_ascii=False,indent=2),encoding='utf8')
    log=Path('engine.log').read_text(encoding='utf8')
    print(log[-1800:])
    if code.value!=0 or 'TRACE_DONE' not in log or 'ERROR:' in log or meta['sha256']!=meta['sha256_after']:
        raise RuntimeError('run incomplete or pack changed, see engine.log')
finally:
    u.CloseDesktop(HANDLE(desk))
sp.run([sys.executable,'-B','-X','utf8',str(base/'finish.py'),str(work)],check=True,env=os.environ.copy())
