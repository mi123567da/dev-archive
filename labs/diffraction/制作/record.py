import pathlib,datetime,sys,os,hashlib
p=pathlib.Path.cwd().parent
done=len(sys.argv)>1
now=datetime.datetime.now().strftime('%Y-%m-%d %H:%M')
state='已验证' if done else '进行中'
file='X射线衍射法测定晶体结构的原理.mp4'
def put(a,b):
 t=a.with_suffix('.new');t.write_text(b,encoding='utf8');os.replace(t,a)
put(p/'微课.md','高中化学微课。以氯化钠为例，从波的叠加、布拉格定律到电子密度和结构模型。教学示意图不作实测数据使用。制作目录保留旁白、时间轴和渲染程序。\n参考 https://journals.iucr.org/j/issues/2010/05/02/kk5059/kk5059sup7.pdf')
put(p/'工作报告.md',f"""# 【断电/换模型接力卡】
最后更新时间(UTC+8) | {now}
责任Agent/模型 | Codex
当前状态 | {state}
最新有效交付 | {p/file if done else '制作/voice.wav'}
未决阻塞/待核验 | {'无' if done else '渲染与抽帧'}
一键回滚 | 回滚.ps1，仅撤下本任务条目，新增文件保留
下一步直接动作 | {'本地播放 MP4' if done else '运行制作/render.py'}""")
idx=p.parent/'交接总索引.md'
assert not (p.parent/'.lock.json').exists()
bak=p/'备份-修改前';bak.mkdir(exist_ok=True)
b=bak/('结束前.md' if done else '启动前.md')
raw=idx.read_bytes();b.write_bytes(raw);b.with_suffix('.sha256').write_text(hashlib.sha256(raw).hexdigest())
def log(s):put(p/'行动日志.md',f'时间(UTC+8) | 来源Agent/模型 | 状态 | 动作 | 完整路径 | 备份与回滚 | 结果\n{now} | Codex | {s} | 合成配音、绘制动画、编码和更新索引 | {p} | {bak} 回滚.ps1 | {state}')
log('待执行')
rows=[r for r in raw.decode().splitlines() if str(p) not in r]
i=next(i for i,r in enumerate(rows) if r.startswith('## 表 '+('3' if done else '1')))
i=next(k for k in range(i,len(rows)) if rows[k].startswith('| ---'))
rows.insert(i+1,f'| `{p}\\` | {state} | Codex | X 射线衍射微课，{"已核验成片" if done else "制作动画"} | `{p}/工作报告.md` |')
assert idx.read_bytes()==raw
put(idx,('\r\n' if b'\r\n' in raw else '\n').join(rows)+'\n') if False else put(idx,'\n'.join(rows)+'\n')
log(state)
