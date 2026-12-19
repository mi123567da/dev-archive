import time,os,win32gui as win,ctypes
from PIL import ImageGrab
from pathlib import Path
from collections import Counter
ctypes.windll.user32.SetProcessDPIAware()
root=Path(__file__).parent
name='Pwsh-Check-7315'
os.system('title '+name)
def rgb(c):return '%02X%02X%02X'%c
def swatch(code,title):
 a=bytes.fromhex(code)
 return '\033[48;2;%d;%d;%dm'%(tuple(a))+'  '+title+'   '+(' '*16)+'\033[0m'
print('\033[2J\033[H'+'   PowerShell   /   Codex      日夜联动测试 · 自动关闭')
for day,night,title in [('EDEFF1','313640','Input'),('F2F4F6','3A3F48','Reply'),('DAFBE1','213A2B','Added'),('FFEBE9','4A221D','Minus'),('A4CDFB','63A8F8','Focus')]:
 print('  '+swatch(day,title)+'   '+swatch(night,title))
print('',flush=True)
last=None
end=time.time()+10
while time.time()<end:
 time.sleep(.13)
 h=win.GetForegroundWindow()
 if name not in win.GetWindowText(h): continue
 w,ht=win.GetClientRect(h)[2:]
 x,y=win.ClientToScreen(h,(0,0))
 im=ImageGrab.grab(bbox=(x,y,x+w,y+ht),all_screens=True)
 # Locate the five colored rows and compare both starting palettes.
 rows=[];prev=None
 for j in range(70,ht-10):
  row=tuple(rgb(im.getpixel((int(w*k),j))) for k in (.33,.78))
  if prev!=row:
   if prev and j-start>13 and prev[0] in ('EDEFF1','F2F4F6','DAFBE1','FFEBE9','A4CDFB','313640','3A3F48','213A2B','4A221D','2E5280','63A8F8'):
    rows.append('/'.join(prev))
   start=j;prev=row
 if len(rows)==5:
  result=rgb(im.getpixel((int(w*.4),ht-12)))+' '+' '.join(rows)
  if last!=result:
   with (root/'高亮测试.txt').open('a',encoding='utf8') as f:f.write(result+'\n')
   last=result
 if (root/'测试结束.flag').exists():break
