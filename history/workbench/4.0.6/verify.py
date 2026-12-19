"""Local, non-billable acceptance for this specific executable and its sources."""
import argparse, datetime, hashlib, json, os, re, shutil, subprocess as sp, sys, tempfile, time
from pathlib import Path
P=Path(__file__).resolve().parent
sys.path.insert(0, str(P/"发布"))
import release
from build import sha

def require(ok, reason):
    if not ok: raise ValueError(reason)

def runtime_dir(explicit=None):
    home=Path(os.getenv('APPDATA',''))/'npm/node_modules/@openai'
    candidates=[Path(os.getenv("CODEX_MANAGED_PACKAGE_ROOT","-")),P/'程序文件']
    for root in [P.parent,*P.parents[1:6]]:
        candidates += [root/'交付/程序文件', root/'程序文件']
    for folder in [home/'codex/node_modules/@openai/codex-win32-x64',home/'codex-win32-x64',home/'codex']:
        candidates.append(folder/'vendor/x86_64-pc-windows-msvc')
    for directory in ([explicit] if explicit else candidates):
        if (directory/'codex/bin/codex.exe').is_file():
            return directory.resolve()
    raise ValueError("未找到运行环境，请用 --runtime 指定含 codex 子目录的程序文件目录。")

def main():
    p=argparse.ArgumentParser(description="只在本机做合成任务，使用隔离的测试目录。不会调用付费模型。")
    p.add_argument('--candidate',type=Path,required=True)
    p.add_argument('--runtime',type=Path)
    p.add_argument('--out',type=Path)
    p.add_argument('--no-local-video',action='store_true',help="跳过本机短片样例的制作和编码，仅验证云端绘图及其它功能。")
    p.add_argument('--full',action='store_true',help="另测视频、会话兼容、交互与完整发布流程，需要 ffmpeg、ffprobe。")
    a=p.parse_args()
    require(os.name=='nt' and __debug__ and sys.version_info>=(3,11),"请在 Windows 64 位使用 Python 3.11 以上，不能启用 -O。")
    cand=a.candidate.resolve();exe=cand/release.EXE
    core=runtime_dir(a.runtime)
    source=(P/'Product.cs').read_text('utf-8-sig')
    version=re.search(r'const string Version="([^"]+)";',source).group(1)
    digest=sha(exe)
    release.verify_source_binding(P,cand,version,release.sources(P),digest)
    out=(a.out or P/'验收').resolve();out.mkdir(parents=True,exist_ok=True)
    dest=Path(tempfile.mkdtemp(prefix=time.strftime('%m%d-%H%M%S-verify-'),dir=out))
    print("验收目录",dest,flush=True)
    python=[sys.executable,"-B","-X","utf8"]
    pwsh=[shutil.which("pwsh.exe") or "powershell.exe","-NoLogo","-NoProfile","-NonInteractive","-File"]
    paths=['--exe',exe,'--runtime',core]
    local=[*paths,'--out',dest]
    started=time.time();steps={}
    report={"version":version,"sha256":digest,"core_sha256":sha(core/'codex/bin/codex.exe'),
            "kind":"本机模拟上游，真实 WPF 和 Codex 执行引擎","extended":a.full,"passed":False,"checks":[],"steps":steps}
    result=dest/'检查结果.json'
    def save():
        report['seconds']=round(time.time()-started,1)
        result.write_text(json.dumps(report,indent=2,ensure_ascii=False),'utf8')
    def step(name,command,timeout=160):
        print("检查",name,flush=True)
        start=time.time();log=dest/(name+".log")
        with open(log,'wb') as w:
            rc=sp.run(list(map(str,command)),cwd=P,env=dict(os.environ,PYTHONDONTWRITEBYTECODE='1',PYTHONUTF8='1'),
                      stdout=w,stderr=sp.STDOUT,timeout=timeout,creationflags=sp.CREATE_NO_WINDOW).returncode
        steps[name]={"exit":rc,"seconds":round(time.time()-start,2),"log_sha256":sha(log)}
        save()
        if rc: print(log.read_text('utf-8-sig',errors='replace')[-800:])
        require(rc==0,f"{name} 验收失败，详见 {log}")
    save()
    step('本机引擎',python+['验证/native.py','--runtime',core,'--out',dest])
    step('对话',python+['验证/ui_test.py',*local])
    step('长对话',python+['验证/live.py',*local,'--phase','pages'])
    step('扩展',python+['验证/live.py',*local,'--phase','preflight'])
    step('补充问题',python+['验证/live.py',*local,'--phase','questions'])
    step('协议',pwsh+['验证/协议/验证.ps1'])
    step('回退',pwsh+['验证/变更/验证.ps1'])
    if a.full:
        step('分段传输',python+['验证/分段传输/run.py',*paths])
        step('上传恢复',python+['验证/分段传输/recovery.py',exe,core])
        step('断线续接',python+['验证/live.py',*local,'--phase','recovery'])
        step('三维工具',python+['验证/三维工具/run.py','--exe',exe])
        step('建模对话',python+['验证/live.py',*local,'--phase','mesh'])
        step('布局',pwsh+['验证/视觉复核/复核.ps1','-Strict'])
        step('窗口',pwsh+['验证/视觉复核/候选验收.ps1','-Candidate',exe,'-Core',core,'-Results',dest/'窗口截图'])
        if a.no_local_video:report["excluded"]=["成片样例的本机编码"]
        for title in ('摘要','云端构图','基础交互','聊天协议','成片','绘图','自动绘图','快捷菜单','标题栏'):
            if a.no_local_video and title=='成片':continue
            step(title,python+['验证/'+title+'/run.py',*paths,'--out',P.parent/'验收'/title/dest.name],270)
        step("完整图片",python+["验证/绘图校验/run.py"])
        step("链接排版",pwsh+["验证/链接排版/Run.ps1"])
        step('单击打开文件',python+['验证/链接排版/tap.py',exe,core,dest])
        step("侧栏",pwsh+["验证/侧栏/Run.ps1","-OutDir",dest/"侧栏"])
        step("调度",python+["验证/调度/run.py"])
        for label,mode,follow in [("命令中断","workspace-write","after-watch"),("只读中断","read-only","immediate"),("完全访问中断","full","immediate")]:
            step(label,python+["验证/命令中断/run.py",*paths,"--out",P.parent/"验收/命令中断"/dest.name,
                              "--mode",mode,"--followup",follow])
        step("命令归属",python+["验证/命令中断/isolation.py","--exe",exe])
        step("版本管理",python+["发布/验证/test_release.py"])
        step("单前端导出",python+["发布/验证/test_frontend.py"])
        # The isolated local-app-data home embeds a profile key and a dated
        # rollout name. Keep its root short like a normal Windows user profile.
        step("旧会话",python+["验证/旧会话/run.py",*paths,"--out",P.parent/"验收"/"旧会话"/("v"+dest.name[-8:])],270)
    require(sha(exe)==digest,"验收期间程序被修改。")
    release.verify_source_binding(P,cand,version,release.sources(P),digest)
    report.update(passed=True,checks=["build","ui","agent","undo",*steps],utc=datetime.datetime.now(datetime.timezone.utc).isoformat())
    save()
    print("全部通过",result,flush=True)

if __name__=='__main__':
    try: main()
    except (OSError, ValueError, sp.SubprocessError) as exc: raise SystemExit(str(exc))

