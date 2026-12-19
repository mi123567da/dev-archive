from pathlib import Path
import time,sys
sys.path.insert(0,'.deps')
import resvg_py as r
def check():
 for size in [640,1600,1920]:
  a='<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1600 900" width="1600" height="900"><rect width="1600" height="900" fill="#0f2630"/><circle cx="900" cy="450" r="310" fill="#ea7541"/><text x="200" y="420" font-size="125" font-family="Noto Serif SC" fill="#fff1d9">劈山　沉香　玄钧</text></svg>'
  t=time.time()
  for n in range(10):
   img=r.svg_to_bytes(svg_string=a,width=size,skip_system_fonts=True,font_files=[r'C:\Windows\Fonts\NotoSerifSC-VF.ttf'])
  print(size,len(img),round((time.time()-t)/10,4))
  if size==640:Path('render-probe.png').write_bytes(img)
check()
