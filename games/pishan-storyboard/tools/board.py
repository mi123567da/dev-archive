from pathlib import Path
import json,sys
p=Path(__file__).resolve().parent
out=p.parent/'交付'
cast=dict(zip('沉母父杨玄青悟公梁老村','沉香 母亲 父亲 杨戬 玄钧 青禾 悟空 公冶衡 阿梁 老妇 村民'.split()))
def read():
 t=0;shots=[];chs=[]
 for i,raw in enumerate((p/'film.txt').read_text(encoding='utf8').splitlines(),1):
  if not raw or raw.startswith('//'):continue
  if raw[0]=='#':
   ch=len(chs)+1;num=0
   cap,tag,theme=raw[1:].split('|');chs.append(dict(ch=ch,title=cap,tag=tag,theme=theme,start=t,dur=0))
   continue
  try:
   meta,name,lens,steps,sound,sfx,*d=raw.split('|')
   act,dur,env,refs,tier=meta.split()
   num+=1;dur=int(dur);ident=f'{ch:02}{num:02}'
   beats=steps.split('>');assert len(beats)==3
   lines=[]
   if d:
    for a in d:
     w,b=a.split(' ',1);lines.append(dict(role=cast[w[0]],at=float(w[1:]),text=b))
   assert all(l['at']<dur for l in lines)
   assert all(float(f.split('@')[1])<dur for f in sfx.split()) and tier in ['A','B','C']
   shots.append(dict(id=ident,ch=ch,chapter=cap,start=t,dur=dur,env=env,act=act,name=name,refs=refs.split(','),tier=tier,lens=lens,beats=beats,sound=sound,sfx=sfx,lines=lines))
   chs[-1]['dur']+=dur;t+=dur
  except Exception as e:print(i,raw);raise
 return dict(complete=len(chs)==19 and shots[-1]['act']=='push',title='劈山',duration=t,chapters=chs,shots=shots)
if __name__=='__main__':
 s=read();tmp=p/'story.json.tmp';tmp.write_text(json.dumps(s,ensure_ascii=False,indent=1),encoding='utf8');tmp.replace(p/'story.json')
 print('Chapters, shots, seconds, lines',len(s['chapters']),len(s['shots']),s['duration'],sum(len(a['lines']) for a in s['shots']))
 for tier in 'ABC':
  q=[x for x in s['shots'] if x['tier']==tier];print(tier,len(q),sum(x['dur'] for x in q))
 print('References to plan:',sorted({r for x in s['shots'] for r in x['refs'] if not (out/'参考图'/(r+'.png')).exists()}))
 for x in s['shots']:
  for j,a in enumerate(x['lines']):
   b=x['lines'][j+1]['at'] if j+1<len(x['lines']) else x['dur']
   if len(a['text'])*.25>b-a['at']-.28: print('tight',x['id'],b-a['at'],a['text'])
