"""Offline launcher verification. Never activate the private desktop or execute a game."""
import ctypes as c
from ctypes import wintypes as w
from pathlib import Path
import os, sys, uuid, time, subprocess, shutil, hashlib, struct, tempfile

root = Path(__file__).resolve().parents[1]
pictures = Path(sys.argv[1]).resolve() if len(sys.argv)>1 else root/'实机画面'
out = root / '验收'
out.mkdir(exist_ok=True)
(root / 'tmp').mkdir(exist_ok=True)
os.chdir(root)
framework = Path(os.environ['WINDIR']) / r'Microsoft.NET\Framework64\v4.0.30319'
desk = 'ShanTest_' + uuid.uuid4().hex
u = c.WinDLL('user32', use_last_error=True)
k = c.WinDLL('kernel32', use_last_error=True)
class Startup(c.Structure):
    _fields_ = [('cb', w.DWORD),('reserved', w.LPWSTR),('desktop', w.LPWSTR),('title', w.LPWSTR)] + [('x%d'%i,w.DWORD) for i in range(7)] + [('flags',w.DWORD),('show',w.WORD),('pad',w.WORD),('ext',c.c_void_p),('stdin',w.HANDLE),('stdout',w.HANDLE),('stderr',w.HANDLE)]
class Proc(c.Structure):
    _fields_ = [('proc',w.HANDLE),('thread',w.HANDLE),('pid',w.DWORD),('tid',w.DWORD)]
u.CreateDesktopW.argtypes = [w.LPCWSTR,c.c_void_p,c.c_void_p,w.DWORD,w.DWORD,c.c_void_p]
u.CreateDesktopW.restype = w.HANDLE
u.CloseDesktop.argtypes = [w.HANDLE]
k.CreateProcessW.argtypes = [w.LPCWSTR,w.LPWSTR,c.c_void_p,c.c_void_p,w.BOOL,w.DWORD,c.c_void_p,w.LPCWSTR,c.POINTER(Startup),c.POINTER(Proc)]
k.WaitForSingleObject.argtypes = [w.HANDLE,w.DWORD]
k.GetExitCodeProcess.argtypes = [w.HANDLE,c.POINTER(w.DWORD)]
k.TerminateProcess.argtypes = [w.HANDLE,w.UINT]
k.CloseHandle.argtypes = [w.HANDLE]
enumfunc = c.WINFUNCTYPE(w.BOOL,w.HWND,w.LPARAM)
u.EnumDesktopWindows.argtypes = [w.HANDLE,enumfunc,w.LPARAM]
u.GetWindowThreadProcessId.argtypes = [w.HWND,c.POINTER(w.DWORD)]
u.GetWindowTextW.argtypes = [w.HWND,w.LPWSTR,c.c_int]
u.IsWindowVisible.argtypes = [w.HWND]
u.PostMessageW.argtypes = [w.HWND,w.UINT,w.WPARAM,w.LPARAM]

def check(ok, detail):
    if not ok:
        raise RuntimeError(detail)
    with (out / 'ui.log').open('a',encoding='utf-8') as file:
        print('PASS',detail,file=file)

def spawn(exe, args):
    pi = Proc()
    si = Startup(cb=c.sizeof(Startup),desktop=desk)
    cmd = c.create_unicode_buffer(subprocess.list2cmdline([str(exe), *map(str,args)]))
    if not k.CreateProcessW(str(exe),cmd,None,None,False,0,None,str(private),c.byref(si),c.byref(pi)):
        raise c.WinError(c.get_last_error())
    k.CloseHandle(pi.thread)
    return pi

def finish(pi, timeout):
    try:
        if k.WaitForSingleObject(pi.proc,timeout) != 0:
            k.TerminateProcess(pi.proc,97)
            k.WaitForSingleObject(pi.proc,4000)
            raise TimeoutError(pi.pid)
        result = w.DWORD()
        if not k.GetExitCodeProcess(pi.proc,c.byref(result)):
            raise c.WinError(c.get_last_error())
        return result.value
    finally:
        k.CloseHandle(pi.proc)

def standalone():
    # Only run the fresh copy whose folder contains no game files.
    pi = spawn(fake / '开始游戏.exe',[])
    titles = []
    @enumfunc
    def inspect(hwnd,_):
        owner = w.DWORD()
        u.GetWindowThreadProcessId(hwnd,c.byref(owner))
        if owner.value == pi.pid and u.IsWindowVisible(hwnd):
            text = c.create_unicode_buffer(256)
            u.GetWindowTextW(hwnd,text,256)
            if text.value == '山行三作':
                titles.append(hwnd)
        return True
    try:
        deadline = time.monotonic()+12
        while time.monotonic()<deadline and not titles and k.WaitForSingleObject(pi.proc,100)==258:
            u.EnumDesktopWindows(handle,inspect,0)
        check(len(titles)==1,'standalone x64 window 山行三作 on private desktop')
        time.sleep(.45)
        check(not list(fake.glob('*/*.txt')), 'standalone startup did not run any fixture')
        check(u.PostMessageW(titles[0],0x10,0,0),'close own window by handle')
    finally:
        result = finish(pi,4000)
    check(result==0,'standalone exited normally')

def compile_test(source, target, wpf=False):
    flags = ['/nologo','/codepage:65001','/optimize+','/warn:4','/platform:x64','/target:winexe' if wpf else '/target:exe','/out:'+str(target)]
    if wpf:
        flags += ['/win32manifest:'+str(root/'src'/'app.manifest'),'/reference:'+str(framework/'System.Xaml.dll')]
        flags += ['/reference:'+str(framework/'WPF'/(a+'.dll')) for a in ('WindowsBase','PresentationCore','PresentationFramework')]
    build = subprocess.run([str(framework/'csc.exe'),*flags,str(root/'tests'/(source+'.cs'))],capture_output=True,creationflags=subprocess.CREATE_NO_WINDOW)
    if build.returncode:
        raise RuntimeError((build.stdout+build.stderr).decode('mbcs',errors='replace'))

with tempfile.TemporaryDirectory(prefix='launcher-',dir=root/'tmp') as folder:
    private = Path(folder)
    fake = private / '山行 选集 & (中文) %USERPROFILE% !'
    profile = private/'profile'
    for key in ['TMP','TEMP','APPDATA','LOCALAPPDATA','HOME','USERPROFILE']:
        d = profile/key
        d.mkdir(parents=True)
        os.environ[key] = str(d)
    for directory in ['实机画面','劈山','四季同行','云钟山境']:
        (fake/directory).mkdir(parents=True)
    for title in ['劈山','四季同行','云钟山境']:
        shutil.copyfile(pictures/(title+'.png'),fake/'实机画面'/(title+'.png'))
    (fake/'fixture-only').write_bytes(b'')
    exe = fake/'开始游戏.exe'
    shutil.copyfile(root/exe.name,exe)
    pe = exe.read_bytes()
    header = struct.unpack_from('<I',pe,60)[0]
    (out/'ui.log').write_text('EXE SHA256 '+hashlib.sha256(pe).hexdigest().upper()+'\n',encoding='utf-8')
    check(pe[header:header+6]==b'PE\0\0\x64\x86' and struct.unpack_from('<H',pe,header+24+68)[0]==2,'x64 Windows GUI subsystem')
    compile_test('Probe',private/'Probe.exe',True)
    compile_test('Witness',fake/'劈山'/'劈山.exe')
    shutil.copyfile(fake/'劈山'/'劈山.exe',fake/'四季同行'/'Witness.exe')
    for file, label in [('四季同行','demo'),('四季同行-存档版','save')]:
        (fake/'四季同行'/(file+'.cmd')).write_bytes(('@echo off\r\n".\\Witness.exe" '+label+'\r\n').encode('ascii'))
    (fake/'云钟山境'/'双击游玩.html').write_bytes(b'')
    (fake/'看游戏.html').write_bytes(b'')
    handle = u.CreateDesktopW(desk,None,None,0,0x1ff,None)
    if not handle:
        raise c.WinError(c.get_last_error())
    try:
        probe = spawn(private/'Probe.exe',[fake,out,desk])
        result = finish(probe,35000)
        if result!=0:
            print((out/'ui.log').read_text(encoding='utf-8'))
            raise RuntimeError('Probe exited with '+str(result))
        for marker in ('劈山/peak.txt','四季同行/demo.txt','四季同行/save.txt'):
            (fake/marker).unlink()
        (fake/'hidden.png').replace(fake/'实机画面/劈山.png')
        (fake/'hidden.html').replace(fake/'看游戏.html')
        standalone()
    finally:
        u.CloseDesktop(handle)
    print((out/'ui.log').read_text(encoding='utf-8'))