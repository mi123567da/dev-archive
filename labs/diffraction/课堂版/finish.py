from pathlib import Path
import os,hashlib,datetime,json,shutil
p=Path.cwd()
bak=p/'备份-修改前'/'配音优化前'
idx=p.parent/'交接总索引.md'
assert not (p.parent/'.lock.json').exists()
assert json.loads((p/'.lock.json').read_text(encoding='utf-8-sig'))['session_id']=='codex-xrd-vo-231'
out=p/'X射线衍射法测定晶体结构的原理-课堂版.mp4'
assert not out.exists()
def digest(a):return hashlib.sha256(a.read_bytes()).hexdigest()
def atomic(path,t):
 f=path.with_suffix('.codex-xrd-temp')
 with f.open('xb') as z:z.write(t.encode('utf8'));z.flush();os.fsync(z.fileno())
 os.replace(f,path)
src=p/'课堂版'/'课堂版.mp4'
shutil.copy2(src,out)
assert digest(out)==digest(src)
prev=idx.read_bytes()
(bak/'索引更新前.md').write_bytes(prev)
(bak/'索引更新前.sha256').write_text(digest(bak/'索引更新前.md'))
text=prev.decode('utf8')
nl='\r\n' if '\r\n' in text else '\n'
line=next(l for l in text.splitlines() if str(p) in l and l.startswith('|'))
new=f'| `{p}\\` | 已验证 | Codex | X 射线衍射微课，1080p 男声课堂版，原版保留 | `{p/"工作报告.md"}` |'
text=text.replace(line,new)
other=p.parent/'2026-12-14-Agent能力与近期项目工具优化'
extra=''
if other.name not in text and (other/'工作报告.md').exists() and not (other/'.lock.json').exists():
 extra=f'| `{other}\\` | 见任务报告 | Antigravity | 补录目录，进度以原报告为准 | `{other/"工作报告.md"}` |'
 key='| --- | --- | --- | --- | --- |'+nl
 i=text.index(key,text.index('## 表 1'))+len(key)
 text=text[:i]+extra+nl+text[i:]
assert idx.read_bytes()==prev
atomic(idx,text)
now=datetime.datetime.now().strftime('%Y-%m-%d %H:%M')
log=(bak/'行动日志.md').read_text(encoding='utf8').rstrip()
log+=f'\n2026-12-14 23:02 | Codex | 已验证 | 重录讲解并重新编排字幕与图示 | {out} | {bak}，配音回滚.ps1 | {now} 完整解码 5079 帧，74 段均有声，核对 8 处成片及数值转写。原片保留。\n{now} | Codex | 已验证 | 更新交接索引，并补登总检提示的缺失目录引用，未修改对应项目 | {idx} | {bak}，配音回滚.ps1 | 索引已重读。\n'
assert new in idx.read_text(encoding='utf8')
atomic(p/'行动日志.md',log)
atomic(p/'微课.md',(bak/'微课.md').read_text(encoding='utf8').rstrip()+f'\n\n最新课堂版见 {out.name}。保留原版。使用普通话男声，9 段连读，按语音时间生成 74 条字幕。课堂版目录依次运行 synth.py、mix.py、film.py。初次转写例题分数出现歧义，改用小数并复核数字。\n')
atomic(p/'工作报告.md',f"""# 【断电/换模型接力卡】
最后更新时间(UTC+8) | {now}
责任Agent/模型 | Codex
当前状态 | 已验证
最新有效交付 | {out}
未决阻塞/待核验 | 无
一键回滚 | 配音回滚.ps1，保留原片与本次工程
下一步直接动作 | 本地播放课堂版

## 课堂配音
普通话合成男声云希，按语意连读。提问后约 2.5 秒思考时间。示意图随讲解更新。n = 1 的例题按 0.5 口播。按字词时间对齐字幕，采用原稿字幕，未采用自动转写中的同音字。
成片 1920×1080，24 帧每秒，H.264、AAC。音视频各 211.625 秒。全片解码成功，抽查 8 帧并用本地 Whisper 自动转写复核，未做人工听评。综合响度 -17.7 LUFS，真峰值 -1.6 dBTP。
SHA-256  {digest(out)}
""")
atomic(p/'配音回滚.ps1',"""$ErrorActionPreference='Stop'
$bak=Join-Path $PSScriptRoot '备份-修改前\\配音优化前'
$idx=Join-Path (Split-Path $PSScriptRoot) '交接总索引.md'
if(Test-Path -LiteralPath (Join-Path (Split-Path $idx) '.lock.json')){throw '索引更新中'}
$curr=[IO.File]::ReadAllText($idx)
$curr=$curr.Replace('"""+new+"""','"""+line+"""')
"""+("""$curr=$curr.Replace('"""+extra+"""'+[Environment]::NewLine,'')
""" if extra else '')+"""[IO.File]::WriteAllText($idx,$curr)
foreach ($n in '微课.md','行动日志.md','工作报告.md'){Copy-Item -LiteralPath (Join-Path $bak $n) -Destination (Join-Path $PSScriptRoot $n) -Force}
$mp=Join-Path $PSScriptRoot '"""+out.name+"""'
if ((Test-Path -LiteralPath $mp) -and ((Get-FileHash -LiteralPath $mp).Hash -eq '"""+digest(out)+"""')){Move-Item -LiteralPath $mp -Destination (Join-Path $bak '课堂版-已撤回.mp4')}
""")
print(out,digest(out))
