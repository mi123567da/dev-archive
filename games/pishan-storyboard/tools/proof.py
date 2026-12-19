from review import *
from doors import *
import subprocess as sp
folder=OUT/'两道门';folder.mkdir(exist_ok=True)
rows=['retreat','block']
items=[]
for act in rows:
 for f in (.001,.22,.38,.56,.805,.998):
  select(act,f);z=set_door()
  items.append((act+f' / {f*8:.2f}',z))
  (folder/f'{act}-{round(f*8,2):05.2f}.svg').write_text(svg(z),encoding='utf8')
sheet(items,'match.jpg',3,492)
for w in [1280,1920]:
 b=sp.run(['node','shoot.js',str(w),'bench'],input=('\n'.join(svg(s) for _,s in items)*1+'\n').encode(),capture_output=True);print(w,b.returncode,b.stderr.decode()[-250:])
print("done")

