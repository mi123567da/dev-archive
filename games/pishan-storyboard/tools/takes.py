"""Platform-ready alternative cuts. Preserve the original timecode prompts separately."""
from prints import *
import shutil,zipfile,csv
KICK=['1904','0501','1706','1707'];DONE=['0205','1903']
LAB=DOC/'固定八秒版'
TRIALS=OUT/'两道门'
def adapt(s):
 i=s['id'];n=s['dur'];p=s['prompt']
 if n==8:return [(p,'整段保留。')]
 if n<8:
  assert f'{n}秒连续一镜。' in p
  p=p.replace(f'{n}秒连续一镜。',f'8秒连续一镜。前{n}秒完成以下分秒动作。')
  p+=f'\n剪辑余量｜到第{n}秒，以上动作全部完成。余下{8-n}秒延续收尾画面和自然环境声，机位不变，不再重复动作、语言或触发新事件，不淡黑。'
  return [(p,f'只取前 {n} 秒。末尾 {8-n} 秒供剪辑。')]
 if i=='1914':
  p=p.replace('10秒连续','8秒连续')
  p=p.replace('约到第八秒才变暗。','曝光不变，停在筷子碰到青菜的时刻。')
  p='\n'.join(t for t in p.split('\n') if not t.startswith('8—10秒'))
  p=p.replace('淡黑之前不切脸。','全程不切脸，不淡黑。')
  return [(p,'用满 8 秒。后期把末帧多留 2 秒并慢慢淡黑，接原片灶火。')]
 if i=='1905':
  p=p.replace('9秒连续','8秒连续').replace('5.5—9秒','5.5—8秒')
  return [(p,'用满 8 秒。第 9 秒留一拍，取末帧和灶声。')]
 assert i=='1502'
 a='\n'.join(p.replace('10秒连续','8秒连续').splitlines()[:5])
 a+='\n6.2—8秒｜在面部近景停住，闭口，注视画左，保留等候和呼吸。镜头停住，最后的绳结与眼睛仍清楚。不加其他台词、字幕、音乐或回忆。'
 b='\n'.join(p.replace('10秒连续','8秒连续').splitlines()[:3]).replace('慢推。','承接上一镜推到的幅度，极轻地向前挪动，随后稳定。')
 b+='\n以提供的上一段接点为起幅。保持视线向左，拇指已经收着绳结，风很轻。\n0—2.8秒｜@0.3秒 玄钧（压低尾音）“换成你，你会收吗？” 问完合上嘴，眉间没有松开。\n2.8—3.8秒｜风声退远，停在等人反驳的双眼，手仍护着绳扣。\n3.8—8秒｜原位等待，只有极轻呼吸，不再开口。不换人，不动绳结，不插回忆，不加字幕或配乐。'
 return [(a,'取前 6.2 秒。把接点画格交给下段作首帧。24 帧制取前 149 帧。'),(b,'取前 3.8 秒接前段，24 帧制取前 91 帧。风声跨接点。')]
def make():
 LAB.mkdir(exist_ok=True)
 sheets=[];rows=[['镜号','批次','优先','成片起点','需用秒','投片秒','用图','剪法','提示词文件','提示词']]
 seq=KICK+[s['id'] for t in ['A','B','C'] for s in S if s['tier']==t and s['id'] not in KICK+DONE]
 for i in seq:
  s=ID[i];jobs=adapt(s)
  g={k:s[k] for k in ['id','dur','name','tier','start','refs','why','refnote','ch','chapter','lens','prompt']}
  g['clips']=[]
  for j,(p,m)in enumerate(jobs):
   num=i if len(jobs)==1 else i+'ab'[j]
   file=num+'-'+s['name']+'.txt'
   (LAB/file).write_text(p+'\n',encoding='utf8')
   refs=' / '.join(s['refs']) if not j else '1502a 接点帧 + XUAN'
   rows.append([i,num,s['tier'],dur(s['start']),[6.2,3.8][j]if len(jobs)>1 else s['dur'],8,refs,m,file,p])
   g['clips'].append({'id':num,'take':p,'cut':m,'file':file})
  sheets.append(g)
 assert len(rows)==126 and len(sheets)==124
 with (LAB/'投片与剪接.csv').open('w',encoding='utf-8-sig',newline='')as f:csv.writer(f).writerows(rows)
 (LAB/'先看这里.txt').write_text('''《劈山》  /  固定 8 秒平台用
相同镜号的成片原时长提示词在上级“逐镜提示词”中。这里给出另一个版本，每份只投一条 8 秒。按镜号看投片与剪接.csv，上传用图以开拍清单对每张图的说明为准。平台水印、音画偏差、重试和不同规格按实际处理。

已有两道门，0205、1903 请用入选 A02 和 B03，需要复拍才查看“两道门 / 实投提示词”。其余 A、B、C 三档在这里配齐。C 档只作替换备选，不建议全拍。要守在十分钟内，可只选《开拍清单》的 A+B 以内。
先拍 1904、0501、1706、1707。需投 4 条，每条 8 秒，共 32 秒，剪后共 28 秒。
A 档共余 23 镜，8 秒规格投 23 条。A+B 共余 63 镜，投 64 条，即 512 秒。加上两道门已试 5 条 40 秒，共 552 秒。按全部尝试也要短于 10 分钟计算，之后最多可再试 5 条 8 秒。务必连同失败的尝试一起记账。
1502 分成 a、b 两条，接点在本镜 6.2 秒附近，以前段接点画格作为后段首帧。1905 的末尾留 1 秒，1914 用 2 秒淡黑，在剪辑端完成。
''',encoding='utf-8-sig')
 (WD/'tmp'/'take-data.json').write_text(json.dumps(sheets,ensure_ascii=False),encoding='utf8')
 return sheets
def howto():
 folder=WD/'tmp'/'先拍四镜';folder.mkdir(exist_ok=True)
 instructions=['《劈山》    /    先拍四镜\n','已有两段门戏，先看“两道门.mp4”。要补拍时，从右掌微微发颤开始。','每个子文件夹只拍一条。平台按 8 秒出片时用“固定8秒.txt”，可自定长度时用“原时长.txt”。两份任选其一。','四镜总共用到 28 秒。按 8 秒生成是 32 秒，后期剪掉两段空余。每条只出一个候选，先看构图和动作再决定要不要重试。','本包没有连到生成平台，打开和复制文件都不会提交任务或使用积分。\n']
 for j,i in enumerate(KICK):
  s=ID[i];sub=folder/(f'{j+1:02d}　{i}　'+s['name']);sub.mkdir(exist_ok=True)
  p,cut=adapt(s)[0]
  (sub/'固定8秒.txt').write_text(p+'\n',encoding='utf8')
  (sub/'原时长.txt').write_text(s['prompt']+'\n',encoding='utf8')
  for k in s['refs']:shutil.copyfile(img(k,True),sub/(k+'.png'))
  shutil.copyfile(img(i),sub/'构图.jpg')
  desc=i+'　'+s['name']+'　/　'+str(s['dur'])+' 秒　'+dur(s['start'])+'\n'+s['refnote']+'\n'+s['why']+'\n'+cut+'\n'
  (sub/'先看用图.txt').write_text(desc,encoding='utf-8-sig');instructions.append(desc)
 shutil.copyfile(OUT/'两道门.mp4',folder/'两道门.mp4')
 shutil.copyfile(OUT/'声音/声音署名.txt',folder/'声音署名.txt')
 for k in ('08','09'):shutil.copyfile(next((OUT/'结构图').glob(k+'*.png')),folder/('动作板'+k+'.png'))
 (folder/'从这里开始.txt').write_text('\n'.join(instructions)+'\n按成片顺序剪为 0501、1706、1707、1904。门戏在 0205 与 1903。',encoding='utf-8-sig')
 dst=WD.parent/'劈山·先拍四镜.zip'
 with zipfile.ZipFile(dst,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=2)as z:
  for p in sorted(folder.rglob('*')):
   if p.is_file():z.write(p,p.relative_to(folder.parent).as_posix(),compress_type=zipfile.ZIP_STORED if p.suffix in ['.png','.jpg','.mp4']else zipfile.ZIP_DEFLATED)
 with zipfile.ZipFile(dst)as z:assert not z.testzip();print(dst.name,dst.stat().st_size,len(z.namelist()))
if __name__=='__main__':make();howto()

