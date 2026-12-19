from local import *
from projects import data
def cwd(r):return Path(r['cwd'].removeprefix('\\\\?\\'))
def recent():
 orig=state(B)
 f=load(V/'forks.json')
 verified=load(V/'近期核验.json')
 ps=data(); todo=[]
 names=[p for p in D.parent.iterdir() if p.name.startswith(('2026-12-14','2026-12-15')) and p!=D and p.is_dir() and (p/'工作报告.md').exists()]
 names.sort(key=lambda x:x.name[:10],reverse=True)
 hist=db('thread_history_1.sqlite',B)
 ids=[i for i in orig if f.get(i,i) in verified]
 ids.sort(key=lambda i:(i not in f,-orig[i]['updated_at']))
 lines=['# 12 月 14 至 15 日 · 继续工作','','[打开本机续聊快捷方式](<./近两天续聊/>)　·　[跨项目交接索引](<../交接总索引.md>)','','点对话名在 Codex 打开。也可在“近两天续聊”里双击同编号的快捷方式。日期按本机最后更新时间排列，其他账号恢复的 4 个分支放在前面。','','| 编号 | 月日 时间 | 对话 | 方式 | 关联工作报告 |','| --- | --- | --- | --- | --- |']
 for n,i in enumerate(ids,1):
  j=f.get(i,i);r=orig[i]
  title=clean(r['name'] or r['title']).replace('|',' ').replace('[','（').replace(']','）')[:48]
  title=re.sub(r'[\x00-\x1f<>:"/\\|?*]',' ',title).strip()
  dt=datetime.datetime.fromtimestamp(r['updated_at'])
  root=next((Path(x['new']) for x in ps.values() if x.get('thread')==j),cwd(r))
  assert root.is_dir()
  tag='已恢复' if i in f else '原对话'
  mentions=[x[0] for x in hist.execute("select item_json from thread_items where thread_id=? and item_type='agentMessage'",(i,))]
  match=[p for p in names if any(p.name in a for a in mentions) or p==root or (i.startswith('01a2735c') and p.name.endswith('PowerShell昼夜配色'))]
  if i.startswith('01a273d5'):match=[p for p in names if p.name.endswith('Codex会话迁移')]
  links=' · '.join(f'[{p.name[11:]}](<../{p.name}/工作报告.md>)' for p in match)
  todo.append(dict(name=f'{n:02d} {dt:%m%d} {tag} {title}',id=j,cwd=str(root)))
  lines.append(f'| {n:02d} | {dt:%m-%d %H:%M} | [{title}](codex://threads/{j}) | {tag} | {links} |')
 lines+=['','## 两天内新建的任务目录','','项目与对话不一一对应，一条聊天可能涉及多份工作。下列目录覆盖统一输出区这两天的任务，不含本次恢复。','']
 for p in names:lines.append(f'- [{p.name[5:]}](<../{p.name}/工作报告.md>) · [文件](<../{p.name}/>)')
 lines+=['','## 两天内有文档更新的持续项目','']
 for p in sorted((D.parent/'Projects').iterdir()):
  if not p.is_dir():continue
  changed=any(datetime.datetime.fromtimestamp(q.stat().st_mtime).strftime('%F') in ('2026-12-14','2026-12-15') for q in p.glob('*.md'))
  if changed:lines.append(f'- [{p.name}](<../Projects/{p.name}/>)')
 lines+=['','自动问候未重新启动。恢复分支会引用原始记录，保留原件和备份。前端优化只收到一条请求，尚无答复。并发排查保留到原会话最后一次失败。']
 (D/'近两天.md').write_text('\n'.join(lines)+'\n','utf8')
 save(V/'近期入口.json',todo)
 print('recent threads',len(ids),'folders',len(names),'launch directories',len(set(t['cwd'] for t in todo)))
if __name__=='__main__':recent()