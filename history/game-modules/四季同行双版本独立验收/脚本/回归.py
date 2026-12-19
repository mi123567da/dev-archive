"""只在新建临时目录复用随包协议、模拟及实钟测试，不运行桌面或安装脚本。"""
from pathlib import Path
import sys,os,shutil,tempfile,json,subprocess,re
sys.path.insert(0,str(Path(__file__).resolve().parent))
from 打包 import EX,BASE,batch_paths,digest,require
batch=sys.argv[1] if len(sys.argv)>1 else '1218-独验'
out,targets,rec=batch_paths(batch)
reports=rec/'随包回归'
reports.mkdir(exist_ok=True)
temp=BASE/'隔离'
temp.mkdir(exist_ok=True)
env={**os.environ,'TEMP':str(temp),'TMP':str(temp),'NODE_OPTIONS':'','NODE_PATH':'','HOST':'127.0.0.1','NO_COLOR':'1'}
def run(folder,name,args):
    result=subprocess.run(['node',*args],cwd=folder,capture_output=True,timeout=200,env=env)
    text=result.stdout.decode('utf8','replace')
    require(result.returncode==0 and not re.search(r'\b[a-f\d]{48,}\b',text),name+' 失败，原始报文不输出')
    (reports/(name+'.log')).write_text(text,encoding='utf8')
    print(name,text[-140:] if name!='journey' else [(v['result'],v['bossKills']) for v in map(json.loads,text.splitlines())],flush=True)
    return text
with tempfile.TemporaryDirectory(dir=temp) as tmp:
    folder=Path(tmp).resolve()
    require(folder.is_relative_to(temp),'临时目录越界')
    work=folder/'source/app'
    shutil.copytree(EX/'整合试玩/tests',folder/'tests')
    shutil.copyfile(EX/'整合试玩/demo.mjs',folder/'demo.mjs')
    shutil.copytree(EX/'整合试玩/source/app',work)
    run(folder,'已交试玩入口',['demo.mjs','--check'])
    for mode in ('dev','demo'):
        src=targets/mode/'app'
        for p in src.rglob('*'):
            if p.is_file() and p.name!='package.json':
                require(digest(p)==digest(targets/'demo/app'/p.relative_to(src)),'双版逻辑不一致')
        if mode=='demo':
            shutil.copytree(src,work,dirs_exist_ok=True)
    checks={}
    for item in ('codec','contract','seats','faults','gameplay','journey','wall-clock'):
        args=(['--test'] if item in ('codec','contract') else [])+['tests/'+item+'.mjs']
        if item=='journey':args+=['both']
        if item=='gameplay':args+=['--stress']
        text=run(folder,item,args)
        if item in ('seats','faults'):
            checks[item]=json.loads(text)['summary']
            require(checks[item]['total']==checks[item]['passed']==len(json.loads(text)['samples'])>0,item)
        elif item in ('codec','contract'):
            checks[item]=int(re.search(r'pass (\d+)',text)[1])
            require(checks[item]>0 and 'fail 0' in text,item)
        elif item=='gameplay':
            checks[item]=int(re.search(r'passed:\s*(\d+), failed: 0',text)[1])
        elif item=='journey':
            checks[item]=[{k:v[k] for k in ('difficulty','seconds','result','bossKills','required')} for v in map(json.loads,text.splitlines())]
            require(len(checks[item])==2 and all(v['bossKills']==v['required']==8 and v['result']=='victory' for v in checks[item]),item)
        else:
            checks[item]=json.loads(text)
            require(checks[item]['pass'],item)
        (reports/'计数.json').write_text(json.dumps(checks,ensure_ascii=False,indent=2),encoding='utf8')
