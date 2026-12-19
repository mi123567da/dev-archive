import concurrent.futures as cf, hashlib,json,subprocess,os,time,threading
from pathlib import Path
root=Path(__file__).parent
dest=root/'models'
models=json.loads((root/'published.json').read_text())[:2]
step=32*1024*1024
def get(x):
 i,j=x
 m=models[i]; f=dest/f'{i}-{j:04}.part'
 start=j*step; end=min(start+step,m['size'])-1
 if f.exists() and f.stat().st_size==end-start+1:return
 url='https://huggingface.co/{repo}/resolve/{revision}/{file}'.format(**m)
 for n in range(3):
  r=subprocess.run(['curl.exe','--fail','--silent','-L','--connect-timeout','12','--max-time','180','--speed-time','32','--speed-limit','10000','--range',f'{start}-{end}','-o',str(f),'-w','%{response_code}',url+('' if n==0 else '?download=true&chunk='+str(j))],capture_output=True)
  if r.returncode==0 and r.stdout==b'206' and f.stat().st_size==end-start+1:return
  print('retry',i,j,n,r.returncode,r.stdout,f.stat().st_size if f.exists() else 0,flush=True)
  time.sleep(2+n)
 raise RuntimeError((i,j))
def join(i):
 m=models[i]; final=dest/(['RealVisXL_V5.0_fp16.safetensors','xinsir_tile_sdxl_1.0.safetensors'][i])
 if final.is_file() and final.stat().st_size==m['size'] and hashlib.file_digest(final.open('rb'),'sha256').hexdigest()==m['sha256']:return
 parts=[dest/f'{i}-{j:04}.part' for j in range((m['size']+step-1)//step)]
 if not all(f.exists() for f in parts):return
 tmp=final.with_suffix('.assembling')
 with tmp.open('wb') as out:
  for f in parts:out.write(f.read_bytes())
 with tmp.open('rb') as inp: sha=hashlib.file_digest(inp,'sha256').hexdigest()
 assert sha==m['sha256'],(sha,i)
 os.replace(tmp,final)
 print('verified',i,sha,flush=True)
 for f in parts:f.unlink()
for i in [0,1]:
 if not (dest/(['RealVisXL_V5.0_fp16.safetensors','xinsir_tile_sdxl_1.0.safetensors'][i])).exists():
  with cf.ThreadPoolExecutor(10) as pool:
   for j,_ in enumerate(pool.map(get,[(i,j) for j in range((models[i]['size']+step-1)//step)])):
    if j%10==0:print(time.strftime('%H:%M:%S'),i,j,flush=True)
 join(i)
