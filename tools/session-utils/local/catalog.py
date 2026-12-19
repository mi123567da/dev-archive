from local import *
from recent import cwd
import html
ts=lambda n:datetime.datetime.fromtimestamp(n).strftime('%Y-%m-%d %H:%M')
def label(v,default):
 x=' '.join((v or '').split())
 if not x or len(x)>120 or re.search(r'(?i)bearer|{{PASSWORD_mdt8mwcw}}|token|secret|api.?key|authorization|sk-|cookie|密码|密钥|私钥|验证码|https?://|[a-z0-9_-]{28,}|[\w.+-]+@[\w.-]+|\d{9,}|[a-f\d]{12,}',x):return default
 return html.escape(re.sub(r'[\[\]|*\x60\\]',' ',x))[:94]
def doc(n,ls):(D/n).write_text('\n'.join(ls)+'\n','utf8')
def loc(p,title):return '['+title+'](<'+str(p).replace('\\','/').replace('#','%23').replace('>','%3E')+'>)'
def route(r):
 p=cwd(r);root=D.parent/'Codex'
 if p.is_dir():return p,'原目录',[]
 if 'Documents\\Codex\\' in str(p):
  rel=str(p).split('Documents\\Codex\\',1)[1]
  assert not Path(rel).is_absolute() and '..' not in Path(rel).parts
  opts=[x/rel for x in [root/'sessions',root/'archive/history/C-Documents-Codex',root/'archive/history/E-Documents-Codex'] if (x/rel).is_dir()]
  assert opts
  dest=next((x for x in opts if any(x.iterdir())),opts[0])
  return dest,'历史目录',[x for x in opts if x!=dest and any(x.iterdir())]
 if p.name in ('AgentHub Desktop','Autodl','AionUi','提示词'):dest=root/'2026-10-26_旧产出-Documents-ChatGPT'/p.name
 elif p.name in ('软件开发','ComfyUI'):dest=D.parent/'DSH/2026-10-26_旧产出-E-Agent'/p.name
 elif p.name=='记录':dest=Path('./archive')
 elif p.name.startswith('codex-temp-') and 'AionUi' in str(p):
  dest=D/'临时会话续作'/p.name;dest.mkdir(parents=True,exist_ok=True)
  return dest,'新空目录',[]
 else:raise ValueError('unknown missing folder '+r['id'])
 assert dest.is_dir()
 return dest,'已迁移',[]
def catalog():
 orig=state(B);live=state();f=load(V/'forks.json');aa=load(V/'核验.json')
 assert len(aa)==572
 ps=list(db().execute('select p.id,p.name,r.path from projects p join project_roots r on p.id=r.project_id order by p.position'))
 pnames={r[0]:r[1] for r in ps};lines=['# 本地项目','','[近两天](<近两天.md>) · [全部历史对话](<本地会话.md>) · [另一个账号的 ChatGPT 标题目录](<ChatGPT标题.md>)','','下表列出 Codex 本机项目登记。路径可访问不代表源文件齐全。云端配对信息保留原样。','','| 项目 | 目录 | 本地内容 |','| --- | --- | --- |']
 empties=[]
 for i,name,path in ps:
  p=Path(path);assert p.is_dir()
  if not any(z.name not in ('.git','.codex') for z in p.iterdir()):desc='只有 Git 元数据';empties.append(name)
  elif '.chatgpt-projects' in path:desc='保留本地规则，sources 文件夹为空'
  elif i in [t.get('id') for t in load(V/'项目变更.json').values() if t.get('thread')]:desc='已关联这两天的恢复分支'
  else:desc='有本地文件或子目录'
  lines.append(f"| {label(name,'本地项目')} | {loc(p,'打开')} | {desc} |")
 lines+=['','## 缺少工作文件的目录','','、'.join(empties)+' 的目录存在，没有可检出的本地提交。远程串流的 Git 对象中找回一份 PNG，单独放在 [残存文件](<残存文件/>)。AionUi 的评测仓库只含部分对象，与原项目分开保留。','','两条 AionUi 对话原先使用的一次性目录已不存在。历史快捷方式使用本次建立的空目录，保留聊天内容。']
 doc('项目.md',lines)
 ls=['# 本机历史会话','','[近两天](<近两天.md>) · [项目](<项目.md>) · [ChatGPT 标题目录](<ChatGPT标题.md>) · [其他记录](<其他记录.md>)','','按原记录最后更新时间排列。收录另一个账号和没有账号标记的早期记录。当前账号本来就有的近期对话见“近两天”。','','点击标题在 Codex 打开。原工作目录已迁移时，优先点“续聊”快捷方式，以现有目录启动。已归档对话保留归档状态。']
 routes=collections.Counter();counts=collections.Counter();todo=[]
 for typ in ('chat','archived'):
  ls+=['','## '+('可继续的对话' if typ=='chat' else '保留归档的对话'),''];month=''
  for i in sorted(aa,key=lambda i:-orig[i]['updated_at']):
   a=aa[i];r=orig[i]
   if a['type']!=typ or not a['user']:continue
   j=f.get(i,i);rr=live[j]
   date=ts(r['updated_at']);title=label(r['name'] or r['title'],'本地会话 '+i[:12])
   if month!=date[:7]:
    month=date[:7];ls+=['','### '+month,'','| 日期 | 对话 | 来源 | 工作目录 | 入口 |','| --- | --- | --- | --- | --- |']
   root,kind,others=route(rr);assert root.is_dir()
   info=('其他账号' if r['owner']=='other' else '早期')+(' · 分支' if i in f else '')
   where=loc(root,kind)+''.join(' · '+loc(x,'补充文件') for x in others)
   if rr['project_id'] in pnames:where+=' · '+label(pnames[rr['project_id']],'')
   entry='归档'
   if typ=='chat':
    linkname=date.replace(':','-')+' '+j[:13];entry=loc('历史续聊/'+linkname+'.lnk','续聊')
    todo.append(dict(name=linkname,id=j,cwd=str(root)))
   ls.append(f'| {date[5:]} | [{title}](codex://threads/{j}) | {info} | {where} | {entry} |')
   routes[kind]+=1;counts[(typ,r['owner'])]+=1
 doc('本地会话.md',ls)
 assert len(todo)==len(set(t['name'] for t in todo))==469
 save(V/'历史入口.json',todo)
 ls=['# 自动运行和空记录','','仅提供本地历史入口。保留原有自动化安排，不启动或复制任务。子代理和批处理由原任务保存。','','| 时间 | 记录 | 属性 |','| --- | --- | --- |']
 for i in sorted(aa,key=lambda i:-orig[i]['updated_at']):
  a=aa[i];r=orig[i]
  if a['type']!='auto' and a['user']:continue
  title=label(r['name'],'记录 '+i[:12]);why='自动化记录' if a['type']=='auto' else '无用户和助手对话'
  ls.append(f"| {ts(r['updated_at'])} | [{title}](codex://threads/{i}) | {why} |")
 doc('其他记录.md',ls)
 foreign={}
 for n in ['sqlite/codex.db','sqlite/codex-dev.db']:
  for t in db(n).execute("select thread_id,display_title,source_updated_at,project_id from local_thread_catalog where source_kind='chatgpt' and instr(host_id,?)=0",(orig[ME]['creator_account_id'],)):
   if re.fullmatch('[a-f0-9-]{36}',t[0]):foreign.setdefault(t[0],t)
 ls=['# 另一个账号的 ChatGPT 标题目录','',f'本地两份桌面目录去重后有 {len(foreign)} 条。只找到标题和对话标识，没有导入正文。链接指向原 ChatGPT 对话，需要原账号访问权限。生成目录时未向外发送消息。','','| 更新时间 | 原对话 |','| --- | --- |']
 for k,t in sorted(foreign.items(),key=lambda x:-x[1][2]):ls.append(f"| {ts(t[2])} | [{label(t[1],'原会话 '+k[:8])}](https://chatgpt.com/c/{k}) |")
 doc('ChatGPT标题.md',ls)
 print(len(foreign),len(todo),dict(routes),dict(counts),len(empties))
 save(V/'统计.json',{'titles':len(foreign),'routes':dict(routes),'empty':empties,'projects':len(ps),'threads':{t+'-'+k:v for (t,k),v in counts.items()}})
if __name__=='__main__':catalog()