from pathlib import Path
import json,struct,hashlib,sys
import numpy as np
def scan(p):
 raw=p.read_bytes()
 hdr,vs,n,sz,chunk=struct.unpack_from("<4sIII4s",raw); assert hdr==b'glTF' and vs==2 and n==len(raw) and chunk==b'JSON'
 d=json.loads(raw[20:20+sz]);start=28+sz
 def arr(a):
  a=d['accessors'][a];buf=d['bufferViews'][a['bufferView']]
  dt=np.dtype({5126:'<f4',5125:'<u4',5123:'<u2',5121:'u1',5122:'<i2',5120:'i1'}[a['componentType']]);k={'SCALAR':1,'VEC3':3,'VEC2':2,'VEC4':4}[a['type']]
  return np.ndarray((a['count'],k),dt,raw,start+buf.get('byteOffset',0)+a.get('byteOffset',0),strides=(buf.get('byteStride',dt.itemsize*k),dt.itemsize))
 records=[]
 for node in d['nodes']:
  if 'mesh' not in node:continue
  count=0
  for q in d['meshes'][node['mesh']]['primitives']:
   assert q.get('mode',4)==4
   a=q['attributes']
   num=len(arr(a['POSITION']))
   for k,v in a.items():
    values=arr(v);assert len(values)==num and np.isfinite(values).all(),(node.get('name'),k)
   if 'indices' in q:
    idx=arr(q['indices']);assert idx.max()<num
    num=len(idx)
   assert num%3==0
   count+=num//3
  records.append(dict(name=node.get('name','mesh'),triangles=count))
 return dict(file=p.name,meshes=len(records),triangles=sum(r['triangles'] for r in records),valid_attributes=True,valid_indices=True,objects=records)
if __name__=='__main__':
 dest=Path(__file__).resolve().parent
 g=dest.parent
 a=[scan(p) for p in sorted((g/'模型').glob('*.glb'))]
 for v in a: print(v['file'],v['meshes'],v['triangles'])
 scene=max(a,key=lambda x:x['triangles'])
 rep=json.loads((dest/'全景回读.json').read_text('utf8'))
 assert scene['triangles']==rep['faces'] and scene['meshes']==rep['meshes']
 (dest/'模型校验.json').write_text(json.dumps(a,ensure_ascii=False,indent=2),'utf8')
