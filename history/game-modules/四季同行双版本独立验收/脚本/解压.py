"""从指定原包解压，核对每个条目的 CRC 和内置清单。重跑只校验，拒绝覆盖。"""
from pathlib import Path, PurePosixPath
from hashlib import sha256
import csv, json, zipfile, stat, re, sys
BASE = Path(__file__).resolve().parents[1]
REC = BASE / '运行记录/1218-独验/S30'
EX = BASE / '解压'
DEV = '四季同行-2.1.0'
def require(ok, reason):
    if not ok:
        raise ValueError(reason)
def digest(path):
    with open(path,'rb') as f:
        h=sha256()
        for b in iter(lambda:f.read(1024*1024),b''):
            h.update(b)
        return h.hexdigest()
def csvwrite(path, fields, rows):
    with path.open('w', encoding='utf-8-sig',newline='') as f:
        w=csv.writer(f)
        w.writerow(fields)
        w.writerows(rows)
def extract(pkg, dest):
    seen=set()
    target={}
    with zipfile.ZipFile(pkg) as z:
        for rec in z.infolist():
            name=rec.filename
            if rec.is_dir():continue
            p=PurePosixPath(name)
            out=(dest/name).resolve()
            require(not p.is_absolute() and '..' not in p.parts and not re.search(r'[:\\]', name)
                  and out.is_relative_to(dest.resolve()) and out not in seen and not stat.S_ISLNK(rec.external_attr>>16),'异常路径')
            seen.add(out)
            out.parent.mkdir(parents=True,exist_ok=True)
            h=sha256()
            with z.open(rec) as f:
                if out.exists():
                    for b in iter(lambda:f.read(1024*1024),b''): h.update(b)
                else:
                    with out.open('xb') as dst:
                        for b in iter(lambda:f.read(1024*1024),b''):
                            dst.write(b);h.update(b)
            require(out.stat().st_size==rec.file_size and digest(out)==h.hexdigest(),'副本与原包不符 '+name)
            target[name]=h.hexdigest()
    extras=[p for p in dest.rglob('*') if p.is_file() and p.resolve() not in seen]
    require(not extras,'解压目录多出文件')
    return target
def group(path):
    if 'public/assets/' in path or re.search(r'\.(mp3|wav|ogg|webp|png|svg|jpg|ico)$',path): return '资产'
    if 'node_modules/' in path: return '依赖'
    if path.endswith(('.js','.mjs','.py','.cjs','.css','.html','.json')) and not 'LICENSES' in path:return '代码或配置'
    return '运行或资料'
def main():
    rows=[]; checks={}
    with (REC/'原包指纹.csv').open(encoding='utf-8-sig') as f:
        sources=list(csv.DictReader(f))
    require(len(sources)==2,'原包数量')
    for title,src in zip(['原双版','整合试玩'],sources):
        archive=Path(src['原包'])
        require(digest(archive)==src['SHA256'].lower(),title+' 指纹不符')
        dest=EX/title
        files=extract(archive,dest)
        for k,h in files.items():
            rows.append([title,group(k),k,(dest/k).stat().st_size,h])
        checks[title]=dict(files=len(files),crc_and_extracted_sha256=True)
        if title=='原双版':
            home=dest/DEV
            sums=(home/'SHA256SUMS.txt').read_text(encoding='utf-8-sig').splitlines()
            expected={DEV+'/'+n:h for h,n in (line.split('  ',1) for line in sums)}
            require(expected=={k:h for k,h in files.items() if k!=DEV+'/SHA256SUMS.txt'},'内置校验不符')
            checks[title]['internal_sha256']=len(sums)
            original={k.split('/source/app/',1)[1]:h for k,h in files.items() if '/source/app/' in k}
            for build,folder in [('dev','开发版'),('demo','演示版')]:
                prefix=DEV+'/四季同行-'+folder+'/resources/app/'
                entries={k[len(prefix):]:h for k,h in files.items() if k.startswith(prefix)}
                info=json.loads((dest/prefix/'package.json').read_text(encoding='utf8'))
                require(info.pop('seasonsBuild')==build,'封装标识不符')
                src_meta=json.loads((home/'source/app/package.json').read_text(encoding='utf8'))
                src_meta.pop('seasonsBuild')
                require(info==src_meta and entries.keys()==original.keys() and all(original[k]==v for k,v in entries.items() if k!='package.json'),'与源码不符')
                checks[title][build]=dict(app_files=len(entries),matches_source_except_build_metadata=True)
        else:
            mirror=archive.parent/'副本'
            for k,v in files.items():
                if k!='先读.txt':require(digest(mirror/k)==v,'与已有整合副本不符 '+k)
            checks[title]['matches_work_copy']=len(files)-1
            app={k[11:]:h for k,h in files.items() if k.startswith('source/app/')}
            changed=sorted(k for k in app.keys() | original.keys() if app.get(k)!=original.get(k))
            checks[title]['changed_from_original']=changed
        print(title,checks[title],flush=True)
    csvwrite(REC/'双包全量清单.csv',['包','类别','包内路径','字节','SHA256'],rows)
    (REC/'解压核验.json').write_text(json.dumps(checks,ensure_ascii=False,indent=2),encoding='utf8')
if __name__=='__main__':main()
