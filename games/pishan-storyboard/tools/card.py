from prints import *
from assemble import cmd,good,credit,soundopts
from importlib import import_module
import subprocess,shutil
def make():
 root=OUT/'声音';tmp=TMP/'card';tmp.mkdir(exist_ok=True)
 src=TMP/'credit.pdf'
 c=Press(src,960,540,'片尾署名',tmp)
 c.page('片尾署名',DARK)
 c.ln(214,156,424,156,'#435159',.6);c.ln(536,156,746,156,'#435159',.6)
 def shape(arr,col):c.poly([(480+x,156+y)for x,y in arr],col)
 for r,col in [(54,'#0E1A23'),(44,'#121D24'),(31,'#182223'),(23,'#272528'),(17,'#382E25'),(11,'#62432A')]:c.dot(480,139,r,col)
 shape([(0,-36),(-1,-27),(-7,-19),(-6,-10),(0,-6),(5,-8),(7,-15),(3,-23)],'#FFBF5B')
 shape([(0,-24),(-4,-14),(-1,-8),(3,-9),(4,-15)],'#FFEEC3')
 for side in [-1,1]:
  shape([(0,9),(16*side,7),(27*side,1),(33*side,-8),(17*side,-3),(9*side,-8)],'#946733')
  shape([(0,9),(10*side,5),(15*side,-10),(5*side,-3)],GOLD)
  shape([(1*side,9),(2*side,19),(11*side,24),(15*side,27),(0,27)],'#A5723C')
 c.ln(462,184,498,184,GOLD,1)
 c.text(480,244,'门 里 有 灯',29,LIGHT,'s','c')
 c.text(480,279,'《劈山》配乐　 /　 中文对白由人工智能合成',13,MIST,'m','c')
 c.text(480,344,'古琴单音　 Han Han    ·    GuqinSonGest    /    2025',15,GOLD,'m','c')
 c.text(480,377,'剪裁、调音与编配　　CC BY 4.0　　详见随片《声音署名》',13,LIGHT,'m','c')
 c.text(480,410,'doi.org/10.5281/zenodo.14962054      ·      creativecommons.org/licenses/by/4.0/',10,MIST,'m','c')
 c.done()
 shutil.copyfile(next(tmp.glob('*.svg')),root/'片尾署名.svg')
 lib=import_module('pypdf'+'ium2');f=lib.PdfDocument(src);p=f[0];fr=p.render(scale=2).to_pil().convert('RGB');fr.save(root/'片尾署名.png');p.close();f.close()
 dest=root/'片尾署名.mp4'
 cmd(['-loop','1','-framerate','24','-i',root/'片尾署名.png','-f','lavfi','-i','anullsrc=r=48000:cl=stereo','-t','6','-vf','fade=t=in:d=0.45,fade=t=out:st=5.3:d=0.68,format=yuv420p','-c:v','libx264','-threads','5','-crf','14','-movflags','faststart']+soundopts()+['-metadata','title=劈山 · 可选片尾','-metadata','comment='+credit,dest],'credit')
 good(dest,6,24,True,1920)
 subprocess.run(['ffmpeg','-nostdin','-loglevel','error','-xerror','-i',str(dest),'-f','null','-'],check=True)
if __name__=='__main__':make()

