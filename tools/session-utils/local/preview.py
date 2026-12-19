from local import *
def recover_preview(c,i,j):
 from verify import visible,talks
 if j in visible(c,[j]):return
 assert load(V/'forks.json')[i]==j and j not in state(B)
 r=state()[j];assert r['owner']=='current' and r['name'] and not r['archived']
 assert any(x[0]=='userMessage' for x in talks(c,j)[1])
 snap=B/('新分支-'+j[:13]+'.sqlite')
 assert not snap.exists()
 log('补回新分支的空预览 '+j[:13],'仅以原题名补预览，不修改正文和归属',H/'state_5.sqlite','待执行',snap)
 with db() as src,sql.connect(snap) as dest:src.backup(dest);assert dest.execute('pragma quick_check').fetchone()[0]=='ok'
 dest.close();src.close()
 with (B/'新分支SHA256.txt').open('a',encoding='utf8') as f:f.write(hashlib.file_digest(snap.open('rb'),'sha256').hexdigest()+'  '+snap.name+'\n')
 with sql.connect(H/'state_5.sqlite',timeout=8) as dest:
  assert dest.execute("update threads set preview=name where id=? and name=? and preview='' and first_user_message='' and archived=0",(j,r['name'])).rowcount==1
 try:assert j in visible(c,[j])
 except:
  with sql.connect(H/'state_5.sqlite',timeout=8) as dest:dest.execute("update threads set preview='' where id=? and preview=? and first_user_message=''",(j,r['name']))
  raise
 print('display verified',j)
 t=D/'行动日志.md';t.write_text(t.read_text('utf8').replace('待执行 | 补回新分支的空预览 '+j[:13],'已验证 | 补回新分支的空预览 '+j[:13]),'utf8')