"""只读上一轮的代号、页码与汇总数字，不打开原报告、印版或个人身份信息。"""
import csv,json,re,hashlib,collections
from pathlib import Path
root=Path(__file__).resolve().parents[1]
out=root/'运行记录/1218/A25'
base=Path(r'inputs/course/A25')
def read(n,cols):
 with (base/(n+'.csv')).open(encoding='utf-8-sig') as fp:
  return [{k:x[k] for k in cols.split(',')} for x in csv.DictReader(fp)]
members=read('成员分工与个人页','代号,工作量,独立考核表页,第八章岗位页,第九章小节,个人总结起页')
codes=[str(i)+'号' for i in range(1,5)]
assert [m['代号'] for m in members]==codes
assert len({m['独立考核表页'] for m in members})==4
assert [m['第九章小节'] for m in members]==['9.1','9.2','9.3','9.4']
for m in members:
 assert all(re.fullmatch(r'[0-9号%.]+',s) for s in m.values())
assert sum(int(m['工作量'].strip('%')) for m in members)==100
index=read('目录页核对','所指物理页,该页标题检出')
pages=read('逐页印版核验','物理页')
assert len(index)==44 and len(pages)==33
assert all(m['该页标题检出']=='是' and 1<=int(m['所指物理页'])<=33 for m in index)
authors=read('执笔人逐节对应','标题物理页,执笔代号')
assert all(m['执笔代号'] in codes and 1<=int(m['标题物理页'])<=33 for m in authors)
assert len(authors)==34
work=collections.Counter(m['执笔代号'] for m in authors)
for row in members: row['执笔记录数']=work[row['代号']]
checklist=(base/'交件清单.md').read_text(encoding='utf-8-sig')
assert '第X组组长学号_姓名' in checklist and '游戏DOOM视频' in checklist
report={'范围':'只读前轮核验表，未打开含身份信息的报告。数字仅表示候选结构。','依据目录':str(base),'模板目录占位':'第X组组长学号_姓名','成员代号':members,'考核表总数':len(members),'目录标题检出':len(index),'校样页数':len(pages),'执笔记录':len(authors),'实录版本':'2.1.0 · 2026-12-18 本机整合版','未证':['真人身份、真实组号及组长','分工比例及执笔归属','第九章各人确认','课程视频验收、现场使用版本及现场演示','电子交件和纸质打印签收']}
(output:=out/'课程结构.json').write_text(json.dumps(report,ensure_ascii=False,indent=1),encoding='utf-8')
print('PASS 4 名代号、4 张个人表、9.1 至 9.4、34 个执笔代号、44 个目录标题、33 页校样')
print(work)
