from pathlib import Path
import argparse
import ctypes as native
from ctypes import wintypes as types
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import uuid

base=Path(__file__).resolve().parent
parser=argparse.ArgumentParser(description='实机离屏古道走查：加载指定 EXE 的嵌入资源，仅发键盘事件。')
parser.add_argument('--exe',type=Path,required=True)
parser.add_argument('--godot',type=Path,default=Path('godot.exe'))
parser.add_argument('--out',required=True)
parser.add_argument('--mode',choices=['dry','probe','movie'],default='dry')
parser.add_argument('--rooms',nargs='+')
parser.add_argument('--plan',type=Path,default=base/'shots.json')
parser.add_argument('--reference',type=Path)
options=parser.parse_args()
engine=options.godot.resolve(strict=True)
pack=options.exe.resolve(strict=True)
assert pack.suffix.lower()=='.exe'
destination=(base/options.out).resolve()
assert destination!=base and destination.is_relative_to(base)
destination.mkdir(parents=True,exist_ok=False)
registry=json.loads(options.plan.read_text(encoding='utf8'))
case_names=options.rooms or list(registry)
assert all(label in registry and label.isidentifier() for label in case_names)
def sign(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream,'sha256').hexdigest()

def save(path,value):
    path.write_text(json.dumps(value,indent=2,ensure_ascii=False),encoding='utf8')

def profile(label,route):
    stage=route['stage']
    anchor=route['home']
    seen=['fern','brook','falls']
    if stage>=1:
        seen+=['sun','arch','axis','root','coal','fire']
    if stage>=3:
        seen+=['pool','lotus','soul','wind','bridge']
    assert label in seen
    return {
        'version':1,
        'progress':{'has_bow':stage>=1,'has_axe':stage>=2,'has_soul':stage>=3,'won':False},
        'checkpoints':{'mountain':'forge' if stage>=2 and anchor!='spawn' else 'spawn','underworld':'soul' if stage>=3 else 'underworld_portal'},
        'active_region':'underworld' if anchor=='soul' else 'mountain',
        'world_state':{'central_split_open':False,'lotus_v1':{
            'active':True,'home':anchor,'room':label,'seen':seen,'seeds':[],
            'opened':['fern/pool','lotus/pool'] if stage>=3 else []}}}

class Startup(native.Structure):
    _fields_ = [('cb',types.DWORD),('reserved',types.LPWSTR),('desktop',types.LPWSTR),('title',types.LPWSTR)] + [('field%d'%index,types.DWORD) for index in range(7)] + [('flags',types.DWORD),('show',types.WORD),('pad',types.WORD),('extra',native.c_void_p),('stdin',types.HANDLE),('stdout',types.HANDLE),('stderr',types.HANDLE)]
class Process(native.Structure):
    _fields_ = [('process',types.HANDLE),('thread',types.HANDLE),('pid',types.DWORD),('tid',types.DWORD)]
def launch(args,output):
    desktop_api = native.WinDLL('user32',use_last_error=True)
    kernel = native.WinDLL('kernel32',use_last_error=True)
    desktop_api.CreateDesktopW.restype = types.HANDLE
    desktop_api.CreateDesktopW.argtypes = [types.LPCWSTR,native.c_void_p,native.c_void_p,types.DWORD,types.DWORD,native.c_void_p]
    desktop_api.CloseDesktop.argtypes = [types.HANDLE]
    desktop_name = 'LotusFilm' + uuid.uuid4().hex
    desktop = desktop_api.CreateDesktopW(desktop_name,None,None,0,0x1ff,None)
    if not desktop:
        raise native.WinError(native.get_last_error())
    startup = Startup(cb=native.sizeof(Startup), desktop=desktop_name, flags=1, show=0)
    process = Process()
    try:
        command = native.create_unicode_buffer(subprocess.list2cmdline(args))
        if not kernel.CreateProcessW(str(engine),command,None,None,False,0x08004000,None,str(output),native.byref(startup),native.byref(process)):
            raise native.WinError(native.get_last_error())
        handle = types.HANDLE(process.process)
        kernel.CloseHandle(types.HANDLE(process.thread))
        if kernel.WaitForSingleObject(handle,720000) != 0:
            kernel.TerminateProcess(handle,98)
            kernel.WaitForSingleObject(handle,4000)
        code = types.DWORD()
        kernel.GetExitCodeProcess(handle,native.byref(code))
        kernel.CloseHandle(handle)
    finally:
        desktop_api.CloseDesktop(desktop)
    return code.value,desktop_name

pack_hash=sign(pack)
manifest={'exe':str(pack),'exe_sha256':pack_hash,'engine':str(engine),'engine_sha256':sign(engine),'mode':options.mode,'order':case_names,'captures':{}}
for filename in ['shoot.py','record.gd','finish.py']:
    if (base/filename).exists():
        shutil.copy2(base/filename,destination/filename)
shutil.copy2(options.plan,destination/'shots.json')
if options.reference:
    prior_run=json.loads((options.reference/'run.json').read_text(encoding='utf8'))
    assert prior_run['exe_sha256']==pack_hash and prior_run['engine_sha256']==manifest['engine_sha256'] and not prior_run.get('errors')
    manifest['reference']=str(options.reference.resolve())
if options.mode=='movie' and (not options.reference or prior_run['mode']!='dry'):
    sys.exit('请先在同一 EXE 用 --mode dry，再用 --reference 指向该结果。')
errors=[]
for case in case_names:
    item=registry[case]
    output=destination/case
    output.mkdir()
    (output/'frames').mkdir()
    for name in ('APPDATA','LOCALAPPDATA','TEMP','TMP','USERPROFILE','HOME','XDG_CACHE_HOME','XDG_CONFIG_HOME','XDG_DATA_HOME'):
        folder=output/name
        folder.mkdir()
        os.environ[name]=str(folder)
    for variable in ('PISHAN_STAGE6_TEST_APPDATA','PISHAN_STATE_TEST_APPDATA'):
        os.environ[variable]=os.environ['APPDATA']
    os.environ['__GL_SHADER_DISK_CACHE']='0'
    os.environ['__GL_SHADER_DISK_CACHE_PATH']=os.environ['TEMP']
    root=output/'APPDATA/Pishan/YunkaiTrail12'
    root.mkdir(parents=True)
    starting=profile(case,item)
    save(root/'pishan_campaign_v1.json',starting)
    save(output/'start.json',starting)
    blocks=item['play'].split()
    assert all(re.fullmatch(r'(?:-|[ADRWSEKVCG]+)[1-9]\d*',block) for block in blocks)
    ticks=sum(int(re.search(r'\d+$',block).group()) for block in blocks)
    width,height=(1920,1080) if 'crop' in item else (1280,720)
    save(output/'shot.json',dict(item,room=case,ticks=ticks,width=width,height=height))
    args=[str(engine),'--main-pack',str(pack),'--audio-driver','Dummy','--disable-crash-handler','--log-file',str(output/'engine.log')]
    if options.mode=='dry':
        args+=['--headless']
    args+=['--resolution',f'{width}x{height}','--position','-16000,-16000','--no-focus','--fixed-fps','60','--disable-vsync','--quit-after',str(ticks+500),'--script',str(destination/'record.gd'),'--',str(output),options.mode]
    print('START',case,ticks,flush=True)
    code,desktop=launch(args,output)
    log=(output/'engine.log').read_text(encoding='utf8',errors='replace')
    capture={'exit':code,'desktop':desktop,'appdata':os.environ['APPDATA'],'args':args,'ticks':ticks,'start_sha256':sign(output/'start.json')}
    manifest['captures'][case]=capture
    if code or 'ERROR:' in log or 'TAKE_DONE' not in log:
        print(log[-1600:],flush=True)
        errors.append(case)
    if (output/'result.json').exists():
        actual=json.loads((output/'result.json').read_text(encoding='utf8'))
        capture['result']=actual
        observed=dict(actual,actions=' '.join(event[1] for event in actual['events']))
        for field,expected in item['goal'].items():
            if observed[field]!=expected:
                errors.append(f'{case}: {field} expected {expected} got {observed[field]}')
        capture['files']={filename:sign(output/filename) for filename in ('shot.json','start.json','keys.csv','trace.csv','result.json')}
        print(case,actual['start'],actual['events'],'->',actual['end'],actual['end_floor'],'hits',actual['hits'],'seeds',actual['seeds'],'open',actual['open'],flush=True)
        if options.reference:
            reference=options.reference/case
            prior=json.loads((reference/'result.json').read_text(encoding='utf8'))
            capture['replay_check']={name:sign(reference/name)==digest for name,digest in capture['files'].items()}
            if actual!=prior or not all(capture['replay_check'].values()):
                errors.append(case+': replay drift '+str(capture['replay_check']))
    if options.mode=='movie' and (not (output/'frames.rgb').exists() or (output/'frames.rgb').stat().st_size!=ticks*width*height*3):
        errors.append(case+': frame size')
    save(destination/'run.json',manifest)
    if 'Parse Error:' in log or 'CONTINUE_UNAVAILABLE' in log or 'BAD_SANDBOX' in log: break
manifest['exe_sha256_after']=sign(pack)
if manifest['exe_sha256_after']!=pack_hash: errors.append('pack changed')
manifest['errors']=errors
save(destination/'run.json',manifest)
if errors: sys.exit(str(errors))
print('PASS',options.mode,destination,flush=True)
if options.mode=='movie' and len(case_names)==4:
    subprocess.run([sys.executable,'-I','-B','-X','utf8',str(destination/'finish.py'),str(destination)],cwd=destination,check=True)
