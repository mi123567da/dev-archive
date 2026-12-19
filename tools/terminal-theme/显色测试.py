import os,time,win32gui as win,ctypes,sys
from pathlib import Path
from PIL import ImageGrab
from collections import Counter
ctypes.windll.user32.SetProcessDPIAware()
base=Path(__file__).parent
out=base/'渲染读数.txt'
title='Pwsh-Contrast-7315'
os.system('title '+title)
seq=['39','37','97','38;2;255;255;255','30','93','90','36','91','39;2']
print('\x1b[2J\x1b[HWindows Terminal  /  PowerShell 7     昼夜对比度测试     自动关闭')
for bg in ('49','48;2;41;41;41'):
 print('\x1b[0m')
 print(''.join('\x1b[0;'+bg+';'+fg+'m'+'██████' for fg in seq)+'\x1b[0m')
 print('\x1b['+bg+'m'+'  ›  输入中文 Test 0123   '+'\x1b[2m'+'  提示文字  '+(' '*23)+'\x1b[0m')
sys.stdout.flush()
last=''
end=time.time()+9
while time.time()<end:
 time.sleep(.12)
 h=win.GetForegroundWindow()
 if title not in win.GetWindowText(h) or win.GetClassName(h)!='CASCADIA_HOSTING_WINDOW_CLASS': continue
 w,ht=win.GetClientRect(h)[2:]
 x,y=win.ClientToScreen(h,(0,0))
 img=ImageGrab.grab(bbox=(x,y,x+w,y+ht),all_screens=True)
 # Locate solid color swatches and infer block width from the test text.
 def rgb(c):return '#%02X%02X%02X'%c
 rows=[]
 for j in range(45,ht-5,3):
  a=img.crop((0,j,w,j+1))
  line=list(a.get_flattened_data())
  runs=[];start=0
  for i in range(1,w):
   if line[i]!=line[start]:
    if i-start>23:runs.append((start,i-start,rgb(line[start])))
    start=i
  if len(runs)>=6 and runs[0][0]<25 and sum(1 for a,b,c in runs if b>0.06*w)>=6:
   if not rows or j-rows[-1][0]>18:rows.append([j,runs])
   else: rows[-1][0]=j
 if len(rows)!=2: continue
 cell=round(w/76)
 result=[rgb(img.getpixel((w//2,ht-18)))]
 for j,runs in rows:
  unit=Counter(v for x0,v,c in runs).most_common(1)[0][0]
  if abs(unit-cell*6)>12: unit=cell*6
  start=runs[0][0] if runs[0][0]<25 else 10
  result.append(' '.join(rgb(img.getpixel((int(start+unit*(k+0.5)),j))) for k in range(10)))
 r=' | '.join(result)
 if r!=last:
  with out.open('a',encoding='utf8') as f:f.write(r+'\n')
  last=r
 if (base/'完成.flag').exists():break
