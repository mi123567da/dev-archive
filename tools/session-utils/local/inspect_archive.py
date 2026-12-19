from local import *
import ctypes as ct
lib=ct.CDLL(str(Path(os.environ['ProgramFiles'])/'Git'/'mingw64'/'bin'/'libzstd.dll'))
class Buf(ct.Structure):
 _fields_=[('data',ct.c_void_p),('size',ct.c_size_t),('pos',ct.c_size_t)]
lib.ZSTD_createDStream.restype=ct.c_void_p
lib.ZSTD_initDStream.argtypes=[ct.c_void_p]
lib.ZSTD_freeDStream.argtypes=[ct.c_void_p]
lib.ZSTD_decompressStream.restype=ct.c_size_t
lib.ZSTD_decompressStream.argtypes=[ct.c_void_p,ct.POINTER(Buf),ct.POINTER(Buf)]
lib.ZSTD_isError.argtypes=[ct.c_size_t]
def extract(p):
 ctx=lib.ZSTD_createDStream()
 assert ctx
 try:
  lib.ZSTD_initDStream(ctx)
  b=ct.create_string_buffer(262144)
  with p.open('rb') as f:
   carry=b''
   while raw:=f.read(262144):
    x=ct.create_string_buffer(raw)
    ib=Buf(ct.addressof(x),len(raw),0)
    while ib.pos<ib.size:
     ob=Buf(ct.addressof(b),len(b),0)
     n=lib.ZSTD_decompressStream(ctx,ct.byref(ob),ct.byref(ib))
     assert not lib.ZSTD_isError(n)
     ls=(carry+b.raw[:ob.pos]).split(b'\n')
     carry=ls.pop()
     yield from ls
   assert n==0
   if carry:yield carry
 finally:lib.ZSTD_freeDStream(ctx)
def summary(p):
 it=extract(p)
 h=json.loads(next(it))['payload']
 counts=collections.Counter();parts=[]
 for z in it:
  a=json.loads(z)
  if a['type']=='response_item' and a['payload'].get('type')=='message':counts[a['payload']['role']]+=1
  if a['type']=='session_meta':parts.append(a['payload']['id'][:9])
 print(p.name[28:37],h['id'][:10],str(h.get('forked_from_id'))[:10],str((h.get('history_base') or {}).get('thread_id'))[:10],dict(counts),parts[:3])
if __name__=='__main__':
 rows=state(B)
 for i in load(V/'核验异常.json'):
  p=next((H/'sessions').glob('*/*/*/*'+i+'*.zst'));pi=p.name.split('_')[0][-36:]
  pp=next((H/'sessions').glob('*/*/*/*'+pi+'.jsonl.zst'))
  for q in [pp,p]:summary(q)
 for i in ['019fc1b4','019fcd46','01a10b08','01a0de31','01a0eacf','01a089ad']:
  r=next(r for j,r in rows.items() if j.startswith(i));p=Path(r['rollout_path']+'.zst')
  if p.is_file():summary(p)