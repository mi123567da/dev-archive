"""Build the Windows client using the C# compiler shipped with .NET Framework.
No network, npm install, Python packages or local accounts are required.
"""
from pathlib import Path
import argparse, hashlib, json, os, shutil, subprocess as sp, sys, tempfile
P=Path(__file__).resolve().parent
T=P/'验证'
FW=Path(os.environ['WINDIR'])/'Microsoft.NET/Framework64/v4.0.30319'
refs=['System.IO.Compression','System.Management','System.Net.Http','System.Security','System.Web.Extensions','System.Windows.Forms','System.Drawing','Microsoft.CSharp','System.Xaml','Microsoft.VisualBasic','WPF/WindowsBase','WPF/PresentationCore','WPF/PresentationFramework']
common=[str(FW/'csc.exe'),'/nologo','/optimize+','/langversion:5','/codepage:65001','/utf8output']+['/r:'+str(FW/(r+'.dll')) for r in refs]
EXE='炸酱面.exe'
def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()
def run(*args,temp):
    # On Windows MXC the inherited package temp may not exist. Use our owned
    # per-build directory for intermediate compiler files only.
    env={**os.environ,"TEMP":str(temp),"TMP":str(temp)}
    r=sp.run(list(map(str,args)),capture_output=True,timeout=115,cwd=P,env=env,creationflags=sp.CREATE_NO_WINDOW)
    if r.stdout or r.stderr:
        print((r.stdout+r.stderr).decode('utf8','replace').strip(),flush=True)
    if r.returncode: raise SystemExit("本地构建失败，退出码 %d" % r.returncode)
def build(out):
    out=Path(out).resolve()
    if out==P.parent or (P.parent/'版本') in out.parents or out==P.parent/'版本':
        raise ValueError('请输出到独立候选目录。')
    out.mkdir(exist_ok=True,parents=True)
    if (out/EXE).is_file() and not (out/'构建.json').is_file():
        raise ValueError('目录已有其他版本，请选择空目录。')
    res={n:P/'资源'/n for n in ('config.toml','agent.md')}
    res.update({n:P/n for n in ('Shell.xaml','BENCH.png')})
    src=sorted(P.glob('*.cs'))
    assert len(src)>=27 and all((P/f).is_file() for f in ['Launcher.cs','Shell.cs','Images.cs','ChatBridge.cs','VideoEncoder.cs','MoviePreview.cs'])
    inputs=[*src,*res.values(),P/'BENCH.ico',P/'build.py']
    before={a.relative_to(P).as_posix():sha(a) for a in inputs}
    with tempfile.TemporaryDirectory(dir=out,prefix='check-') as t:
        q=Path(t)
        run(*common,'/target:winexe','/out:'+str(q/EXE),'/win32icon:'+str(P/'BENCH.ico'),*src,*['/resource:'+str(path)+','+name for name,path in res.items()],temp=q)
        run(*common,'/out:'+str(q/'verify.exe'),T/'Resources.cs',temp=q)
        run(q/'verify.exe',q/EXE,q/'resources',temp=q)
        for n,p in res.items():assert sha(p)==sha(q/'resources'/n)
        assert all(sha(P/k)==v for k,v in before.items())
        record={'exe':EXE,'sha256':sha(q/EXE),'size':(q/EXE).stat().st_size,'source':before}
        (q/'构建.json').write_text(json.dumps(record,ensure_ascii=False,indent=2),'utf8')
        os.replace(q/EXE,out/EXE);os.replace(q/'构建.json',out/'构建.json')
    print(out/EXE,record['size'],record['sha256'],flush=True)
    return out/EXE
if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--out',type=Path,default=P.parent/'候选'/'开发')
    build(parser.parse_args().out)
