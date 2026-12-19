"""Pack only intentional assets. Round-trip and verify every file in a clean directory."""
from resources import *
import zipfile,concurrent.futures as futures,re,os,sys,stat,subprocess,time
from pathlib import Path,PurePosixPath
TOP=WD.parent
U=WD/'打包验收';U.mkdir(exist_ok=True)
LIST='SHA256SUMS.txt'
pks={
 '4':(WD/'selections/先拍四镜','先拍四镜','劈山·先拍四镜.zip'),
 'home':(OUT,'劈山·观影与开拍','劈山·观影与开拍.zip'),
 'edit':(ROOT,'劈山·再制作','劈山·再制作.zip')
}
def cmp_src(base):
 files=[p for p in sorted(base.rglob('*'))if p.is_file()and p.name!=LIST]
 checknames=set();mapping={}
 for p in files:
  r=p.relative_to(base).as_posix()
  assert p.resolve().is_relative_to(base.resolve())and not p.is_symlink()
  assert all(not k.startswith('.') or k=='.runtime' for k in p.relative_to(base).parts),r
  assert p.suffix.lower()not in ['.exe','.dll','.zip','.tar','.log','.db','.p4','.pkl','.bak','.tmp','.part','.pyc','.pyd','.iss','.ps1','.url']
  norm=unicodedata.normalize('NFC',r).casefold()
  assert norm not in checknames
  checknames.add(norm)
  if p.stat().st_size==0:assert p.name in ('17.srt','17.ass')
  assert not re.search(r'[\\:*?"<>|\t\r\n]',r)
  if p.suffix.lower() in {'.md','.txt','.tsv','.csv','.json','.ass','.srt','.html','.py','.js','.cmd','.svg'}:
   s=p.read_text(encoding='utf-8-sig')
   for needle in (Path.home().name,'/Users/','Agent output','AppData','E:\\','C:\\','F:\\','file:///',r'{{SECRET_',r'{{PERSON_',r'{{PHONE_',r'Bearer ','sk-proj-','Authorization:','X-Goog-Signature','access_token','refresh_token','BEGIN PRIVATE KEY','\ufffd','/mnt/data/','.codex/','.venv/','OPENAI_API_KEY'):
    assert needle not in s,(r,needle)
   if p.suffix.lower()=='.md':
    for k in re.findall(r'\]\((.*?)\)',s):
     if k.startswith(('#','http:','https:')):continue
     target=(p.parent/k.split('#')[0]).resolve();assert target.is_relative_to(base.resolve())and target.exists(),(r,k)
  mapping[r]=checksum(p)
 s=''.join(h+'  '+p+'\n'for p,h in mapping.items())
 target=base/LIST
 if target.exists() and target.read_text(encoding='utf8')!=s:cp(target,U/'历史清单'/(base.name+'-'+checksum(target)[:8]+'.txt'))
 target.write_text(s,encoding='utf8',newline='\n')
 mapping[LIST]=checksum(target)
 return mapping
def load_manifest(root):
 lines=(root/LIST).read_text(encoding='utf8').splitlines()
 return {x.split('  ',1)[-1]:x.split('  ',1)[0]for x in lines}
def checkfiles(root,src=None):
 if not src:src=load_manifest(root)
 actual={p.relative_to(root).as_posix():checksum(p)for p in root.rglob('*')if p.is_file()and (p.name!=LIST or LIST in src)}
 assert actual==src,(sorted(actual.keys()^src.keys())[:4],[(k,v)for k,v in actual.items()if src.get(k)!=v][:4])
 return len(actual)
def unpack(zfile,where,inner,expected):
 assert not where.exists(),where
 seen=set();t=time.time()
 with zipfile.ZipFile(zfile)as z:
  assert z.testzip()==None
  for i in z.infolist():
   arc=i.filename;key=unicodedata.normalize('NFC',arc).casefold()
   assert key not in seen and '\\'not in arc and key.startswith(inner.casefold()+'/')
   seen.add(key)
   assert not i.is_dir() and not i.flag_bits&1 and i.compress_type in [zipfile.ZIP_STORED,zipfile.ZIP_DEFLATED]
   path=PurePosixPath(arc)
   assert not path.is_absolute()and '..'not in path.parts and path.parts[0]==inner and ':'not in arc and not stat.S_ISLNK(i.external_attr>>16)
   assert i.file_size>=0 and i.file_size<2000000000
  assert len(seen)==len(expected)
  z.extractall(path=where.parent)
 assert load_manifest(where)=={k:h for k,h in expected.items()if k!=LIST}
 checkfiles(where,expected)
 print('returned',inner,len(expected),'in',round(time.time()-t),flush=True)
def create(key):
 base,inner,n=pks[key];start=time.time()
 source=cmp_src(base)
 target=TOP/n;existsha=checksum(target) if target.exists()else None
 transient=U/(n+'.packing')
 print('source',n,len(source),flush=True)
 with zipfile.ZipFile(transient,'w',allowZip64=True,compression=zipfile.ZIP_DEFLATED,compresslevel=1)as z:
  for r,v in source.items():
   p=base/r
   enc=zipfile.ZIP_STORED if p.suffix in ('.mp4','.mp3','.png','.jpg','.woff','.pdf','.mid')else zipfile.ZIP_DEFLATED
   z.write(p,inner+'/'+r,compress_type=enc,compresslevel=None if enc==zipfile.ZIP_STORED else 1 if p.suffix=='.wav'else 6)
 print('archive',key,transient.stat().st_size,'in',round(time.time()-start),flush=True)
 filehash=checksum(transient)
 place=U/'还原'/filehash[:10]/inner
 if place.exists():
  with zipfile.ZipFile(transient)as z:assert not z.testzip()
  checkfiles(place,source)
 else:unpack(transient,place,inner,source)
 checkfiles(base,source)
 if existsha:
  assert checksum(target)==existsha
  if existsha!=filehash:cp(target,U/'旧档'/(target.stem+'-'+existsha[:8]+'.zip'))
 else:assert not target.exists()
 transient.replace(target)
 assert checksum(target)==filehash
 facts={'file':n,'sha':filehash,'inner':inner,'count':len(source),'archive':target.stat().st_size,'disk':sum((base/r).stat().st_size for r in source),'source_manifest':source[LIST],'returned':True,'testzip':True}
 txt(U/(key+'.json'),json.dumps(facts,ensure_ascii=False,indent=1),False)
 print(facts,round(time.time()-start),flush=True)
 return facts
def report(k):return json.loads((U/(k+'.json')).read_text(encoding='utf8'))
def restored(k):
 x=report(k)
 return U/'还原'/x['sha'][:10]/x['inner']
def combine():
 reports=[report(k)for k in pks]
 for key,x in zip(pks,reports):
  assert checksum(TOP/x['file'])==x['sha']
  assert checksum(pks[key][0]/LIST)==x['source_manifest']
  assert x['testzip']and x['returned']and restored(key).is_dir()
 t=''.join(x['sha']+'  '+x['file']+'\n'for x in reports)
 (TOP/'三份压缩包.sha256').write_text(t,encoding='utf8',newline='\n')
 print(t,flush=True)
if __name__=='__main__':
 opts=sys.argv[1:]
 if not opts:opts=list(pks)
 keys=[k for k in opts if k in pks]
 with futures.ThreadPoolExecutor(2)as e:results=list(e.map(create,keys))
 if 'sum'in opts or len(keys)==len(pks):combine()

