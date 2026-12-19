"""默认从已独立解压的试玩包制备两个本机候选。主控可用 --app 已审的应用目录 --batch 新批号。"""
import argparse, sys, os, subprocess, re, json, zipfile
from pathlib import Path
sys.path.insert(0,str(Path(__file__).absolute().parent))
from 解压 import BASE, EX, DEV, extract, digest, require, csvwrite, group
SRC=EX/'整合试玩/source/app'
ORIG=EX/'原双版'/DEV
def batch_paths(name):
    require(re.fullmatch(r'[\w-]{1,45}',name),'批号只用中文、字母、数字和短横线')
    return BASE/'交付'/name, EX/name, BASE/'运行记录'/name/'S30'
def packages(batch, app):
    to,home,record=batch_paths(batch)
    for p in (to,home,record): p.mkdir(exist_ok=True,parents=True)
    items=[p.relative_to(SRC).as_posix() for p in sorted(SRC.rglob('*')) if p.is_file() and 'desktop' not in p.parts]
    for k in items:
        require((app/k).resolve().is_relative_to(app.resolve()) and (app/k).is_file(),'缺少随包文件 '+k)
    for p in app.rglob('*'):
        if p.is_file() and p.relative_to(app).as_posix() not in items and p.relative_to(app).parts[0] not in ['desktop','data']:
            raise ValueError('存在额外文件，请先审核并更新打包白名单')
    license_file=ORIG/'四季同行-开发版/resources/BGM-LICENSES.md'
    require(all(digest(app/k)==digest(SRC/k) for k in items if k.endswith(('.mp3','.ogg'))),'音乐变化，须重核授权')
    checks={}; rows=[]
    for mode,label in [('dev','开发版'),('demo','演示版')]:
        pkg=to/('四季同行-'+label+'-仅本机.zip')
        info=json.loads((app/'package.json').read_text(encoding='utf8'))
        info.update(seasonsBuild=mode,seasonsEdition='solo')
        info.pop('main',None);info.pop('scripts',None)
        desc='开发版在当前解压目录 local-dev 内保存本机测试档案。' if mode=='dev' else '演示版档案仅在本次服务内存中，关页后原角色身份失效。'
        readme=f"""四季同行 · {label} · S30 仅回环功能候选 · {batch}

完整解压后在本目录执行 node local.mjs，需要本机 Node.js 22+，无需安装 npm 依赖。
先在两个隔离浏览器会话中打开终端显示的同一 127.0.0.1 地址，分别创建和加入房间，再各自准备。
选择标准或舞台，点击房主端开始。B 打开营地商店，右上角休整可继续或结束，Ctrl+C 退出服务。
{desc}端口随机分配，跨进程不保证浏览器自动识别之前的身份。请勿放入个人存档或对外开放。
node local.mjs --check 只测试首页和资源，检查结束即退出，不加载已有存档。
本包保留应用源码、全套本地素材、配乐许可和 ws。仅含普通玩家入口，不带桌面启动器、导控授权或公网服务。
本机双端测试用包。旧画面仅为功能复查，未获视觉终签，未验证跨机器联机。
"""
        contents={f'app/{k}':(app/k).read_bytes() for k in items}
        contents['app/package.json']=(json.dumps(info,ensure_ascii=False,indent=2)+'\n').encode()
        contents['local.mjs']=Path(__file__).with_name('local.mjs').read_bytes()
        contents['先读.txt']=readme.encode('utf-8-sig')
        contents['BGM-LICENSES.md']=license_file.read_bytes()
        if not pkg.exists():
            with zipfile.ZipFile(pkg,'x') as z:
                for n,data in contents.items():
                    z.writestr(zipfile.ZipInfo(n,(2026,12,18,0,0,0)),data,compress_type=zipfile.ZIP_DEFLATED,compresslevel=3)
        target=home/mode
        files=extract(pkg,target)
        require(set(files)==set(contents) and all((target/n).read_bytes()==b for n,b in contents.items()),'批次与原内容不同，请使用新批号')
        for n,h in files.items():
            rows.append([mode,group(n),n,(target/n).stat().st_size,h])
        run=subprocess.run(['node','local.mjs','--check'],cwd=target,timeout=20,capture_output=True,env={**os.environ,'NODE_OPTIONS':'','NODE_PATH':'','HOST':'127.0.0.1'})
        require(run.returncode==0,mode+' 回环自检失败')
        report=json.loads(run.stdout)
        require(report['buildMode']==mode and report['host']=='127.0.0.1' and report['check'],'版本或监听异常')
        checks[mode]=dict(zip=pkg.name,sha256=digest(pkg),files=len(files),bytes=pkg.stat().st_size,check=report)
        print(mode,checks[mode],flush=True)
    csvwrite(record/'候选代码资产.csv',['版本','类别','路径','字节','SHA256'],rows)
    (record/'候选包校验.json').write_text(json.dumps(checks,ensure_ascii=False,indent=2),encoding='utf8')
    (to/'SHA256SUMS.txt').write_text('\n'.join(c['sha256']+'  '+c['zip'] for c in checks.values())+'\n',encoding='utf8')
if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('--app',type=Path,default=SRC)
    p.add_argument('--batch',default='1218-独验')
    a=p.parse_args()
    packages(a.batch,a.app.resolve())
