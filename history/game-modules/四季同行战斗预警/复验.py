"""Execute S28 checks in a disposable, project-local copy. Nothing is installed."""
from pathlib import Path
import os, sys, json, shutil, tempfile, subprocess, hashlib, datetime, uuid, argparse
parser=argparse.ArgumentParser(description='S28 独立副本复验')
parser.add_argument('--capture', action='store_true',help='重新渲染全部实拍并校验，核验完成后清理该次副本')
args=parser.parse_args()
root=Path(__file__).resolve().parent
os.environ.update(PYTHONUTF8='1',PYTHONIOENCODING='utf-8',PYTHONDONTWRITEBYTECODE='1')
lock=root/'.lock.json'
def read(p):return json.loads(p.read_text(encoding='utf-8-sig'))
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def check():
    scratch=root/'本机测试';scratch.mkdir(exist_ok=True)
    assert scratch.resolve().parent==root
    with tempfile.TemporaryDirectory(dir=scratch,prefix='check-') as d:
        dest=Path(d)
        assert dest.resolve().parent==scratch.resolve()
        os.chdir(dest)
        try:
            for name in ('启动.md','岗位.csv','回滚.ps1'):shutil.copyfile(root/name,dest/name)
            for name in ('复验','候选','备份-修改前'):shutil.copytree(root/name,dest/name)
            ev=Path('运行记录/1218-战斗预警/S28')
            ev.mkdir(parents=True)
            if not args.capture:
                for folder in (root/ev).glob('*x*'):
                    if folder.is_dir():shutil.copytree(folder,ev/folder.name)
            tmp=dest/'本机测试';tmp.mkdir()
            os.environ.update({v:str(tmp) for v in ['TEMP','TMP','TMPDIR']})
            def run(*cmd):
                print('>',*cmd,flush=True)
                subprocess.run(cmd,check=True,cwd=dest)
            def py(script):run(sys.executable,'-B',str(Path('复验')/(script+'.py')))
            py('打包')
            assert sha(root/'S28.patch')==sha(dest/'S28.patch')
            py('核源')
            run('node','复验/战场.mjs')
            run('node','复验/边界.mjs')
            for name in ['伤害边界','退路分支','战场比对','补丁核验']:
                assert read(ev/(name+'.json'))==read(root/ev/(name+'.json')),name
            run('node','候选/tests/check.mjs','--ui')
            if args.capture:py('取帧')
            py('遮挡');py('核图');py('对照')
            if not args.capture:
                assert sha(root/ev/'实拍对照.html')==sha(dest/ev/'实拍对照.html')
                assert read(root/ev/'证据核验.json')==read(dest/ev/'证据核验.json')
            py('验页')
        finally:
            os.chdir(root)
    print('S28 复验通过，正式候选、补丁及实拍均未覆盖。',flush=True)
if __name__=='__main__':
    if sys.flags.optimize:sys.exit('请关闭 Python -O，保留断言')
    owner=os.environ.pop('S28_ACTIVE_LEASE','')
    acquired=False
    if lock.exists():
        if not owner or read(lock)['session_id']!=owner:sys.exit('目录有其他任务持锁，本次未执行')
    else:
        now=datetime.datetime.now(datetime.timezone.utc).astimezone()
        owner='S28-check-'+uuid.uuid4().hex
        with lock.open('x',encoding='utf8') as f:
            json.dump(dict(session_id=owner,model='S28 tests',started_at=now.isoformat(),expires_at=(now+datetime.timedelta(hours=1)).isoformat()),f)
        acquired=True
    try:check()
    finally:
        if acquired and lock.exists() and read(lock)['session_id']==owner:lock.unlink()
