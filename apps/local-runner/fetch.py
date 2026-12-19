import requests,concurrent.futures,sys,json,hashlib,zipfile,time,os
from pathlib import Path
d=Path(__file__).parent
a=Path("./AI/PolyStrata/chat-lora")
files=[["Aiglatson/Qwen4-35B-A3B-Anti-Sirenwenfeng-LoRA-v5","Qwen4-35B-A3B-Anti-Sirenwenfeng-v5-step60-f16.gguf"],["nchapman/Qwen4-35B-A3B-Heretic-LoRA","Qwen4-35B-A3B-Heretic-LoRA.gguf"],["komeijishiki/Qwen4-35B-A3B-ZhStyle-LoRA","adapter_model.safetensors"],["komeijishiki/Qwen4-35B-A3B-ZhStyle-LoRA","adapter_config.json"]]
def fetch(i):
 try:
  if i.isdigit():
   repo,name=files[int(i)]
   info=requests.get("https://huggingface.co/api/models/"+repo+"/tree/main",timeout=15).json()
   item=next(x for x in info if x["path"]==name)
   sha=item.get('lfs',{}).get('oid')
   size=item["size"]
   if not sha and size>10000:raise ValueError('missing sha')
   url="https://huggingface.co/"+repo+"/resolve/main/"+name
   target=a/'adapters'/name
  else:
   tag="b13171"
   name=f'llama-{tag}-bin-win-{i}-x64.zip'
   info=requests.get("https://api.github.com/repos/ggml-org/llama.cpp/releases?per_page=10",timeout=15).json()
   item=next(x for v in info if v['tag_name']==tag for x in v['assets'] if x['name']==name)
   sha=item['digest'].split(':')[-1]
   size=item['size']
   url=item['browser_download_url']
   target=d/name
  print(name,size,sha,flush=True)
  if target.exists() and sha and hashlib.file_digest(target.open('rb'),'sha256').hexdigest()==sha: return
  tmp=target.with_suffix(target.suffix+'.part')
  s=time.time()
  with requests.get(url,stream=True,timeout=(12,35)) as r:
   print(name,r.status_code,flush=True)
   r.raise_for_status()
   with tmp.open('wb') as f:
    for b in r.iter_content(256*1024):
     f.write(b)
     if f.tell()>size: raise ValueError('too large')
     if time.time()-s>40 and f.tell()<2000000:raise ValueError("slow")
  h=hashlib.file_digest(tmp.open('rb'),'sha256').hexdigest()
  if tmp.stat().st_size!=size or (sha and h!=sha):raise ValueError('bad size or sha')
  if not sha and hashlib.sha1(b'blob '+str(size).encode()+b'\0'+tmp.read_bytes()).hexdigest()!=item['oid']:raise ValueError("bad git hash")
  tmp.replace(target)
  print(name,'verified',h,flush=True)
 except Exception as e:print(i,type(e).__name__,str(e).split('https:')[0][:90],flush=True)
with concurrent.futures.ThreadPoolExecutor(5) as t: list(t.map(fetch,sys.argv[1:]))
