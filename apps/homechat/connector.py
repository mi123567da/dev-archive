"""Run the dedicated named tunnel without a system service or plaintext config."""
from pathlib import Path
import os, sys, subprocess, win32crypt, shutil, time, re
p=Path(__file__).resolve().parent
os.chdir(p)
d=p/'private'
exe=shutil.which('cloudflared.exe') or str(Path(os.environ['LOCALAPPDATA'])/'Programs/cloudflared/cloudflared.exe')
import socket, threading, http.client, json, ipaddress
log=d/'connector-status'
pid=d/'connector.pid'
off=d/'connector.off'
# Cloudflare's documented global Tunnel destinations. Keep automatic discovery as a second path.
edges=['198.41.192.167','198.41.200.13','198.41.192.67','198.41.200.193']
try:
    direct=ipaddress.ip_address(socket.gethostbyname('region1.v2.argotunnel.com')) in ipaddress.ip_network('198.18.0.0/15')
except OSError:direct=True

def watch(proc,again):
    last=time.monotonic()
    while proc.poll() is None and not off.exists():
        conn=http.client.HTTPConnection('127.0.0.1',18749,timeout=2)
        try:
            conn.request('GET','/ready')
            if json.loads(conn.getresponse().read()).get('readyConnections',0)>0:last=time.monotonic()
        except (OSError,ValueError,http.client.HTTPException):pass
        finally:conn.close()
        if time.monotonic()-last>=45 and proc.poll() is None and not off.exists():
            again.set()
            proc.terminate()
            return
        time.sleep(5)

while not off.exists():
    env=os.environ.copy()
    env.pop('TUNNEL_TOKEN_FILE',None)
    env['TUNNEL_TOKEN']=win32crypt.CryptUnprotectData((d/'cf.dpapi').read_bytes(),None,None,None,1)[1].decode()
    env['NO_PROXY']='localhost,127.0.0.1'
    cmd=[exe,'tunnel','--no-autoupdate','--metrics','127.0.0.1:18749']
    if direct:
        for edge in edges:cmd.extend(['--edge',edge+':7844'])
    cmd.extend(['--protocol','auto','run'])
    again=threading.Event()
    if log.exists() and log.stat().st_size>2_000_000:log.replace(d/'connector-previous.log')
    with log.open('a',encoding='utf8') as stream:
        proc=subprocess.Popen(cmd,env=env,stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,creationflags=subprocess.CREATE_NO_WINDOW)
        env.pop('TUNNEL_TOKEN')
        pid.write_text(str(proc.pid))
        threading.Thread(target=watch,args=(proc,again),daemon=True).start()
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
            proc.wait()
            if pid.exists() and pid.read_text()==str(proc.pid):pid.unlink()
    if not again.is_set() or off.exists():break
    direct=not direct
