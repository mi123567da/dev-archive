from watch import *
def framemd5(f):
 p=V/(f.stem+'.sha256')
 if not p.is_file() or p.stat().st_mtime<f.stat().st_mtime:
  sp.run(['ffmpeg','-hide_banner','-loglevel','error','-xerror','-threads','4','-i',str(f),'-map','0:v','-fps_mode','passthrough','-pix_fmt','yuv420p','-c:v','rawvideo','-threads','2','-f','framehash','-hash','sha256','-y',str(p)],check=True)
 return [l.split(',')[-1].strip() for l in p.read_text().splitlines() if not l.startswith('#')]
def inventory(f):
 with av.open(str(f)) as movie:
  out=collections.Counter()
  for packet in movie.demux(video=0):
   if not packet.size:continue
   raw=memoryview(packet);i=0
   while i<len(raw):
    size=int.from_bytes(raw[i:i+4],'big');i+=4
    out[int(raw[i])&31]+=1;i+=size
   assert i==len(raw)
  return out
def work():
 fs=[B/(f"{c['ch']:02d}.mp4") for c in STORY['chapters']]
 master=OUT/'劈山.mp4'
 with cf.ThreadPoolExecutor(4) as ex:
  hs=list(ex.map(framemd5,[master]+fs))
 want=sum(hs[1:],[]);got=hs[0];assert len(want)==len(got)==924*24
 ix=[i for i,(x,y) in enumerate(zip(want,got))if x!=y]
 print('diff',len(ix),ix[:8],flush=True)
 a=sum([inventory(f)for f in fs],collections.Counter());b=inventory(master)
 print(a,b,flush=True)
 r=dict(source_NAL=dict(a),master_NAL=dict(b),size=len(got),hash=hashlib.sha256(''.join(got).encode()).hexdigest(),changed_frames=len(ix),first=ix[:10])
 (V/'decoded.json').write_text(json.dumps(r,indent=1))
 assert not ix
if __name__=='__main__':work()

