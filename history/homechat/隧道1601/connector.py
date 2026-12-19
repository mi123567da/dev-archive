"""Run the dedicated named tunnel without a system service or plaintext config."""
from pathlib import Path
import os, sys, subprocess, win32crypt, shutil, time, re
p=Path(__file__).resolve().parent
os.chdir(p)
d=p/'private'
exe=shutil.which('cloudflared.exe') or str(Path(os.environ['LOCALAPPDATA'])/'Programs/cloudflared/cloudflared.exe')
env=os.environ.copy()
env.pop('TUNNEL_TOKEN_FILE',None)
env['TUNNEL_TOKEN']=win32crypt.CryptUnprotectData((d/'cf.dpapi').read_bytes(),None,None,None,1)[1].decode()
env['NO_PROXY']='localhost,127.0.0.1'
log=d/'connector-status'
pid=d/'connector.pid'
cmd=[exe,'tunnel','--no-autoupdate','--metrics','127.0.0.1:18749','--protocol','quic','run']
with log.open('w',encoding='utf8') as stream:
    proc=subprocess.Popen(cmd,env=env,stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,creationflags=subprocess.CREATE_NO_WINDOW)
    env.pop('TUNNEL_TOKEN')
    pid.write_text(str(proc.pid))
    try:
        for raw in proc.stdout:
            line=raw.decode('utf8','replace')
            if any(w in line.lower() for w in ['setting','token','secret','credentials','environment','cert.pem','ingress','configuration']):continue
            line=re.sub(r'[A-Za-z0-9_+/=-]{24,}|(?:[0-9]{1,3}\.){3}[0-9]{1,3}', '[...]',line)
            if len(line)<480:
                stream.write(line)
                stream.flush()
    finally:
        if proc.poll() is None:proc.terminate()
        if pid.exists() and pid.read_text()==str(proc.pid):pid.unlink()
