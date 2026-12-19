"""仅用 Python 标准库重算关键均值。可直接从补充材料运行，也可给出工程目录参数。"""
import json,sys,math,statistics
from pathlib import Path
root=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
def load(name):return json.loads((root/'results'/'metrics'/(name+'.json')).read_text('utf-8-sig'))
def verify(load):
 a=load('image_metrics');b=load('image_metrics_avg');v=load('video_metrics')
 assert len(a)==3 and len(b)==2 and len(v['summary'])==5
 for sc,groups in b.items():
  for alg,m in groups.items():
   for q,nd in [('psnr',4),('ssim',5)]:
    values=[item['scales'][sc][alg][q] for item in a]
    assert abs(statistics.fmean(values)-m[q])<=0.5*10**(-nd)+1e-12
   print(sc,alg,format(m['psnr'],'.4f'),format(m['ssim'],'.5f'))
 for alg,m in v['summary'].items():
  for q,nd in [('psnr',4),('ssim',5)]:
   values=v['per_frame_'+q][alg]
   assert len(values)==96 and abs(statistics.fmean(values)-m['avg_'+q])<=0.5*10**(-nd)+1e-12
  print(alg,format(m['avg_psnr'],'.4f'),format(m['avg_ssim'],'.5f'),'TCE (reported)',format(m['tce'],'.4f'))
 for q,expected in [('psnr',[32,67,68]),('ssim',[68])]:
  series=v['per_frame_'+q]
  bad=[i for i,(x,y) in enumerate(zip(series['res_srcnn_temporal'],series['bicubic'])) if x<y]
  assert bad==expected
  print(q,'below Bicubic',bad)
 a,b=[v['summary'][k] for k in ('res_srcnn_raw','res_srcnn_temporal')]
 assert a['fps']==b['fps']==85.3 and b['avg_ssim']==.95575
 print('TCE relative decrease: %.4f%%'%(100*(a['tce']-b['tce'])/a['tce']),'joint FPS',b['fps'])
 assert all(len(q['epoch_losses'])==160 for q in load('loss_history').values())
 assert len(load('model_benchmark'))==6
if __name__=='__main__':verify(load)
