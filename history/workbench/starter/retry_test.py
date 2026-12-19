import http.server, threading, os, subprocess, sys, tempfile
from pathlib import Path
from build import name,win32crypt
import tomllib

root=Path(__file__).resolve().parent
lab=root/"Lab"
calls=[]
class Mock(http.server.BaseHTTPRequestHandler):
    def log_message(self,*args): pass
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type","application/json")
        self.end_headers()
        self.wfile.write(b'{"data":[{"id":"codex/gpt-6.3-astra"}]}')
    def do_POST(self):
        calls.append(self.path)
        self.rfile.read(int(self.headers.get("Content-Length",0)))
        if failure=="drop":
            self.close_connection=True
            return
        if failure=="stream":
            self.send_response(200)
            self.send_header("Content-Type","text/event-stream")
            self.end_headers()
            self.wfile.write(b'data: {"type":"response.created","response":{"id":"resp_test"}}\n\n')
            return
        self.send_response(int(failure))
        self.send_header("Content-Type","application/json")
        self.end_headers()
        self.wfile.write(b'{"error":{"message":"LAB_FAILURE","type":"server_error"}}')

server=http.server.ThreadingHTTPServer(("127.0.0.1",0),Mock)
threading.Thread(target=server.serve_forever,daemon=True).start()
failed=0
tool=root/"test/verify.exe"
folder=root/"单独启动器"
if "release" in sys.argv:
    folder=root/"test/unpacked"
manual=folder/(name("Manual")+".exe")
def invoke(exe,arguments,secret,cwd):
    return subprocess.run([tool,exe,*arguments],cwd=cwd,input=secret+b"\n",capture_output=True,timeout=65)
def unwrap(path):
    return win32crypt.CryptUnprotectData(path.read_bytes(),None,None,None,1)[1]
if "live" in sys.argv or "release" in sys.argv:
    for slot in "ABC":
        password=unwrap(root/"仅本人"/(slot+".dpapi"))
        exe=folder/(name(slot)+".exe")
        result=invoke(exe,["check"],password,root/"test")
        print(slot,result.returncode,result.stdout[:120],flush=True)
        if result.returncode: print(result.stderr.decode("gbk","replace")[:650]);sys.exit(1)
    if "release" in sys.argv:sys.exit(0)
    from lab_expiry import local_key
    for agent in range(2):
        with tempfile.TemporaryDirectory(dir=root/"test",ignore_cleanup_errors=True) as work:
            result=invoke(manual,[str(agent),"1","https://example.invalid/v1","live"],local_key(),work)
            print(agent,result.returncode,b"LAB_OK" in result.stdout,flush=True)
            if result.returncode or b"LAB_OK" not in result.stdout:
                print(result.stderr.replace(local_key(),b"***")[-550:]);sys.exit(1)
    sys.exit(0)
for agent in range(2):
    for permission in range(3):
        result=invoke(manual,[str(agent),str(permission),"http://127.0.0.1:1/v1","config"],b"dummy",root/"test")
        assert result.returncode==0,result.stderr[:500]
        state=Path(os.environ["LOCALAPPDATA"])/"MagpieLabV2/Manual"
        if agent==0:
            config=tomllib.loads((state/"codex/config.toml").read_text())
            assert config["sandbox_mode"]==["read-only","workspace-write","danger-full-access"][permission]
            assert config["approval_policy"]==("never" if permission==2 else "on-request")
        else:
            assert ("yolo" if permission==2 else "always-ask") in (state/"omp/config.yml").read_text()
print("6 permission settings OK",flush=True)
for failure in sys.argv[1:] or ["429","503","stream","drop"]:
    for agent in ["codex","omp"]:
        with tempfile.TemporaryDirectory(dir=root/"test",ignore_cleanup_errors=True) as folder:
            work=Path(folder)
            calls.clear()
            try:
                result=invoke(manual,["0" if agent=="codex" else "1","1",f"http://127.0.0.1:{server.server_port}/v1","mock"],b"dummy",work)
                output=(result.stdout+result.stderr).decode("utf8","replace")
                print(failure,agent,len(calls),result.returncode,output[-190:],flush=True)
                if len(calls)!=1 or result.returncode==0:failed+=1
            except subprocess.TimeoutExpired:
                failed+=1
                print(failure,agent,len(calls),"timeout",flush=True)
server.shutdown()
sys.exit(failed)
