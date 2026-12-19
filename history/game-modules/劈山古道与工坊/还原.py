"""Only restore the isolated copy. Keep every displaced candidate and never touch the source."""
import hashlib, json, sys, os, zipfile, uuid
from pathlib import Path, PurePosixPath
root=Path(__file__).resolve().parent
backup=root/'备份-修改前'
def digest(path):
 with path.open('rb') as file: return hashlib.file_digest(file,'sha256').hexdigest()
def check(test,message):
 if not test: raise RuntimeError(message)
def verify(restore=False):
 check(backup.resolve()==backup and (root/'game').resolve()==root/'game','路径重定向，停止')
 manifest=json.loads((backup/'sha256.json').read_text(encoding='utf-8-sig'))
 zpath=backup/'game-08.zip'
 check(digest(zpath)==manifest[zpath.name],'压缩包校验失败')
 entries={k:v for k,v in manifest.items() if k.startswith('game/')}
 token=uuid.uuid4().hex[:12]
 folder=backup/('校验中-'+token)
 with zipfile.ZipFile(zpath) as z:
  check(set(entries)==set(z.namelist()) and len(z.namelist())==len(entries)==2729,'清单不完整')
  for k,expected in entries.items():
   rel=PurePosixPath(k)
   check(rel.parts[0]=='game' and '..' not in rel.parts and ':' not in k and '\\' not in k,'超出项目目录')
   buf=z.read(k)
   check(hashlib.sha256(buf).hexdigest()==expected,k)
   if restore:
    dst=folder.joinpath(*rel.parts)
    check(dst.resolve().is_relative_to(folder/'game'),k)
    dst.parent.mkdir(parents=True,exist_ok=True)
    with dst.open('xb') as f: f.write(buf)
    check(digest(dst)==expected,k)
 print('BACKUP_OK 2729 files | SHA-256 + ZIP CRC')
 if not restore: return
 # The directory switch is reversible even if a file is in use.
 saved=backup/('回滚前候选-'+token)
 for path in [saved,folder,folder/'game',root/'game']:
  check(path.resolve()==path and path.is_relative_to(root),'路径越界')
 (root/'game').rename(saved)
 try: (folder/'game').rename(root/'game')
 except BaseException:
  saved.rename(root/'game')
  raise
 folder.rmdir()
 print('已恢复 08 副本，候选完整保留于',saved)
if __name__=='__main__':
 check(sys.argv[1:] in (['verify'],['restore']),'需指定 verify 或 restore')
 verify(sys.argv[1]=='restore')
