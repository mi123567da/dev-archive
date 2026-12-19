import gguf,numpy as np,json,re,glob
from pathlib import Path
d=Path('adapters')
r=gguf.GGUFReader(glob.glob("./AI/models/Qwen4-35B-A3B-APEX-GGUF/*.gguf")[0])
base={t.name:t.shape.tolist() for t in r.tensors}
print({k:v.contents() for k,v in r.fields.items() if '.ssm.' in k})
config=json.loads((d/'adapter_config.json').read_text())
assert r.fields['qwen4exp.ssm.group_count'].contents()==16
out=d/'ZhStyle.gguf'
w=gguf.GGUFWriter(out,'qwen4exp')
w.add_type('adapter')
w.add_string('adapter.type','lora')
w.add_float32('adapter.lora.alpha',64)
w.add_name('ZhStyle LoRA - komeijishiki')
lookup={'mlp.gate':'ffn_gate_inp','linear_attn.out_proj':'ssm_out',**{'mlp.shared_expert.'+i+'_proj':'ffn_'+i+'_shexp' for i in ['up','down','gate']},**{'self_attn.'+i+'_proj':'attn_'+('output' if i=='o' else i) for i in 'qkvo'}}
with (d/'adapter_model.safetensors').open('rb') as f:
 h=json.loads(f.read(int.from_bytes(f.read(8),'little')))
 raw=f.read()
for name,m in h.items():
 if name=='__metadata__':continue
 layer,typ,ab=re.search(r'layers\.(\d+)\.(.*?)\.lora_([AB])\.weight$',name).groups()
 k='blk.'+layer+'.'+lookup[typ]+'.weight'
 start,end=m['data_offsets']
 assert m['dtype']=='BF16'
 t=(np.frombuffer(raw[start:end],dtype='<u2').astype(np.uint32)<<16).view(np.float32).reshape(m['shape'])
 rank=config['rank_pattern'].get(typ,64)
 assert list(t.shape)==([rank,base[k][0]] if ab=='A' else [base[k][1],rank])
 if typ=='linear_attn.out_proj' and ab=='A':
  t=t.reshape(rank,16,2,128).transpose(0,2,1,3).reshape(rank,4096)
 if ab=='B': t=t*(config['alpha_pattern'].get(typ,64)/64.)
 assert np.isfinite(t).all()
 w.add_tensor(k+'.lora_'+ab.lower(),np.ascontiguousarray(t))
w.write_header_to_file();w.write_kv_data_to_file();w.write_tensors_to_file();w.close()
groups=[]
for p in sorted(d.glob('*.gguf')):
 g=gguf.GGUFReader(p)
 keys=set()
 for t in g.tensors:
  k,part=t.name.rsplit('.',1)
  assert k in base and (base[k][0]==t.shape[0] if part=='lora_a' else base[k][-1]==t.shape[-1]),t.name
  keys.add(k)
 print(p,len(g.tensors),len(keys),[len(keys&x) for x in groups])
 groups.append(keys)
