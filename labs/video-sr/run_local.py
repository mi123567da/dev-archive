from pathlib import Path
import sys,os,site,time
sys.path.append(site.getusersitepackages())
sys.path.insert(0,str(Path('src').resolve()))
import image_sr as I,video_sr as V,torch,numpy as np
dev=torch.device('cuda')
assert torch.cuda.is_available()
print(torch.__version__,torch.cuda.get_device_name(0),flush=True)
models=I.load_trained_models(dev)
img=I.imread_rgb('data/test/test1.jpg')
hr,lo,bi=I.make_lr_pair(img,scale=2,interp='bicubic')
with torch.no_grad():
 x=I.infer_sr_rgb(models[('res_srcnn',2)],'res_srcnn',lo,bi,dev)
 assert x.shape==hr.shape and np.isfinite(x).all()
 for j in range(3):
  y,_=V.infer_frame(models[('res_srcnn',2)],'res_srcnn',lo,bi,dev)
  assert np.isfinite(y).all()
print('sample PASS',x.shape,flush=True)
del models
torch.cuda.empty_cache()
I.main()
V.main()
print('finished',torch.cuda.max_memory_allocated(),flush=True)
