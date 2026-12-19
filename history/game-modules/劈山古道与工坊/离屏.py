"""Godot 离屏取景。纯 headless 只用 dummy。取景进程仅在不可见的私有对象上渲染，未创建则停止。"""
from pathlib import Path
import ctypes as ct,ctypes.wintypes as w
import os,subprocess,uuid,shutil
R=Path(__file__).resolve().parent
G=R/'game'
W=R/'运行记录/1218'
envs={'APPDATA':'AppData','LOCALAPPDATA':'Local','TEMP':'Temp','TMP':'Temp'}
def isolate():
 for k,v in envs.items():os.environ[k]=str(R/'隔离'/v)
def engine():
 p=shutil.which('Godot_v4.7.2-stable_win64.exe') or r'godot.exe'
 if not Path(p).is_file():raise FileNotFoundError(p)
 return p
class Startup(ct.Structure):
 _fields_=[('cb',w.DWORD),('reserved',w.LPWSTR),('desktop',w.LPWSTR),('title',w.LPWSTR)]+[(x,w.DWORD) for x in ('x','y','cx','cy','cw','ch','attr','flags')]+[('show',w.WORD),('n',w.WORD),('stuff',ct.c_void_p),('in_',w.HANDLE),('out',w.HANDLE),('err',w.HANDLE)]
class Info(ct.Structure):
 _fields_=[('proc',w.HANDLE),('thread',w.HANDLE),('pid',w.DWORD),('tid',w.DWORD)]
def api(dll,name,restype,*args):
 f=getattr(dll,name);f.restype=restype;f.argtypes=args;return f
def render(script,name,args=(),size='1280x720',limit=145):
 isolate()
 u=ct.WinDLL('user32',use_last_error=True);k=ct.WinDLL('kernel32',use_last_error=True)
 P=ct.c_void_p;S=w.LPCWSTR;D=w.DWORD;H=w.HANDLE;B=w.BOOL
 desktop=api(u,'CreateDesktopW',H,S,P,P,D,D,P)
 end=api(u,'CloseDesktop',B,H)
 start=api(k,'CreateProcessW',B,S,w.LPWSTR,P,P,B,D,P,S,ct.POINTER(Startup),ct.POINTER(Info))
 close=api(k,'CloseHandle',B,H)
 wait=api(k,'WaitForSingleObject',D,H,D)
 exitcode=api(k,'GetExitCodeProcess',B,H,ct.POINTER(D))
 tag='LotusOffscreen_'+uuid.uuid4().hex
 # No switching, clipboard, capture or existing desktop access.
 handle=desktop(tag,None,None,0,0x0002|0x0001|0x0080|0x0040,None)
 if not handle:raise ct.WinError(ct.get_last_error())
 try:
  log=W/(name+'.log')
  cmd=[engine(),'--path',str(G),'--audio-driver','Dummy','--single-window','--accessibility','disabled','--disable-vsync','--rendering-method','gl_compatibility','--resolution',size,'--fixed-fps','60','--log-file',str(log),'--script',script,'--',*args]
  si=Startup();si.cb=ct.sizeof(si);si.desktop=tag;si.flags=1;si.show=0
  info=Info()
  if not start(cmd[0],ct.create_unicode_buffer(subprocess.list2cmdline(cmd)),None,None,False,0x08000000,None,str(G),ct.byref(si),ct.byref(info)): raise ct.WinError(ct.get_last_error())
  close(info.thread)
  try:
   if wait(info.proc,limit*1000)!=0:
    api(k,'TerminateProcess',B,H,D)(info.proc,125)
    wait(info.proc,5000)
    raise TimeoutError(name)
   code=D();exitcode(info.proc,ct.byref(code))
   output=log.read_text(encoding='utf8',errors='replace')
   print(output[-1250:])
   if code.value!=0 or 'ERROR:' in output or 'SCRIPT ERROR' in output or 'RENDER_OK' not in output: raise RuntimeError((name,code.value))
  finally:close(info.proc)
 finally:end(handle)
if __name__=='__main__':render('res://lab/probe.gd','离屏探针',limit=20)
