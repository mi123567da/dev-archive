import studio
from pathlib import Path
import numpy as np
from PIL import Image
from tempfile import TemporaryDirectory
with TemporaryDirectory(dir=studio.WORK) as td:
 path=Path(td)
 raw=(studio.HOME/'验证'/'sample.png').read_bytes()
 options=dict(brush=None,mode='protect',face=True,level=1,seed=47,tile=False)
 info=studio.prepare(raw,options,path)
 print(info)
 mask=np.asarray(Image.open(path/'mask.png'))
 print(mask[99:140,195:250].mean(),mask.min(),mask.max())
 assert info[0]==1 and (mask[99:140,195:250]==0).all()
