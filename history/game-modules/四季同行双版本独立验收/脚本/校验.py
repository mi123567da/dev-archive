"""只读复验已有归档，校验 ZIP 和副本、运行证据、表格、原屏图片及本地链接。"""
from 汇总 import *
import csv,zipfile,ast
from html.parser import HTMLParser
from urllib.parse import unquote
def table(path):
    with path.open(encoding='utf-8-sig',newline='') as fp:return list(csv.DictReader(fp))
def verify_archive(archive,sha,home,manifest):
    require(digest(archive)==sha.lower(),'压缩包指纹不符')
    with zipfile.ZipFile(archive) as z:
        entries=[n for n in z.namelist() if not n.endswith('/')]
        require(len(entries)==len(manifest) and set(entries)==set(manifest),'包内清单不符')
        require(z.testzip() is None,'压缩包损坏')
    for n,h in manifest.items():
        p=home/n
        require(p.resolve().is_relative_to(home.resolve()) and digest(p)==h,'解压文件已变')
    require({p.relative_to(home).as_posix() for p in home.rglob('*') if p.is_file()}==set(manifest),'目录新增未登记文件')
def check(batch):
    out,ex,rec=batch_paths(batch)
    fixed=BASE/'运行记录/1218-独验/S30'
    summary=load(rec/'统计.json')
    for p in SCRIPTS.glob('*.py'):ast.parse(p.read_text(encoding='utf8'))
    sources=table(fixed/'原包指纹.csv')
    manifest=table(fixed/'双包全量清单.csv')
    require(len(sources)==2 and len(manifest)==711,'原包或文件数量有误')
    for title,src in zip(['原双版','整合试玩'],sources):
        verify_archive(Path(src['原包']),src['SHA256'],EX/title,{x['包内路径']:x['SHA256'] for x in manifest if x['包']==title})
    candidates=table(rec/'候选代码资产.csv')
    for mode,k in load(rec/'候选包校验.json').items():
        verify_archive(out/k['zip'],k['sha256'],ex/mode,{x['路径']:x['SHA256'] for x in candidates if x['版本']==mode})
        require(k['check']['check'] and k['check']['host']=='127.0.0.1' and k['check']['buildMode']==mode,'候选入口自检不符')
    pairs=table(rec/'同刻截图.csv')
    imgs=table(rec/'截图校验.csv')
    for row in imgs:require(digest(rec/row['相对路径'])==row['SHA256'],'截图失配')
    for row in pairs:require(digest(Path(row['原图']))==row['SHA256'],'同刻原帧失配')
    links=[]
    for name,key,n in [('逐场复核','证据',20),('界面时间','截图',16),('弱网','证据',16),('动态','证据',4),('性能','证据',32)]:
        rows=table(rec/(name+'.csv'))
        require(len(rows)==n,'场次或读数条目数量不符')
        for row in rows:
            file=Path(row[key])
            require(file.is_file() and file.resolve().is_relative_to(rec.resolve()),'表格引文不存在')
            if name=='逐场复核':
                obj=load(file)
                app,mode,_=location(batch,obj['target'])
                require(obj['passAll'] and not any(obj['errors']) and obj['host']=='127.0.0.1' and
                    obj['serverSHA']==digest(app/'server.js') and obj['clientSHA']==digest(app/'public/app.js'),'双端复核失败')
            if name=='界面时间':links.append(row['一致性']=='差一秒')
    require(sum(links)==summary['differentClock'] and summary['dual']==16 and summary['solo']==4 and
            len(imgs)==summary['shots'] and len(pairs)==26,'统计数量与证据不符')
    joint=load(rec/'联审核验.json')
    for k in ['new-dev','new-demo']:
        p=rec/joint['clock']/k
        m=load(p/'时刻.json')
        require(all(digest(p/n)==v for n,v in m['shots'].items()) and m['counts']==[1,1] and
                m['clockMatch']==joint[k]['clockMatch'] and not any(m['errors']),'计时复验失配')
        d=load(rec/joint['dual']/k/'取证.json')
        require(d['passAll'] and d['resultCounts']==[1,1] and not any(d['errors']),'同刻抽样失配')
    regr=load(rec/'随包回归/计数.json')
    require(regr['wall-clock']['pass'] and all(regr[k]['total']==regr[k]['passed']>0 for k in ['seats','faults'])
            and all(regr['faults'][k]==0 for k in ['threw','acceptedBad','changed']),'随包验证失败')
    require(load(rec/'回放自检.json')['ok'],'回放未完成')
    class Check(HTMLParser):
        def handle_starttag(self,tag,attrs):
            if tag in ['a','img']:
                for k,v in attrs:
                    if k in ['src','href'] and v:paths.append(v)
    checked=0
    for folder in [rec,BASE]:
        for f in [*folder.glob('*.md'),*folder.glob('*.html')]:
            s=f.read_text(encoding='utf-8-sig')
            paths=[]
            if f.suffix=='.html':Check().feed(s)
            else:paths+=re.findall(r'\]\(([^)]+)\)',s)
            for p in paths:
                local=unquote(p.split('#')[0])
                if not local:continue
                path=(folder/local).resolve()
                require(path.is_relative_to(BASE) and path.exists(),'链接无效 '+p)
                checked+=1
    if batch=='1218-独验':
        rows=table(BASE/'结果.csv')
        require(len(rows)==1 and list(rows[0])==['编号','状态','证据','下一步'] and rows[0]['编号']=='S30','结果列或编号异常')
        paths=rows[0]['证据'].split('|')
        require(all(Path(p).is_absolute() and Path(p).is_file() and Path(p).resolve().is_relative_to(BASE) for p in paths),'结果证据无法打开')
        checked+=len(paths)
    print(json.dumps(dict(batch=batch,original=len(manifest),candidates=len(candidates),dual=16,director=4,
        images=len(imgs),extraPairs=len(pairs)//2,links=checked,displayIssues=sum(links),
        fixedClockChecks=[joint[k]['clockMatch'] for k in ['new-dev','new-demo']],integrity=True),ensure_ascii=False))
if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('--batch',default='1218-独验')
    check(p.parse_args().batch)
