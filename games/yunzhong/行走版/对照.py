from 汇总 import *
from PIL import Image,ImageChops,ImageStat
a,b=validate('对照')
pairs={}
for k in json.loads((root/'机位.json').read_text('utf8')):
 pa,pb=tuple(out/('对照-'+v+'-'+str(k)+'.png') for v in 'AB')
 with Image.open(pa) as first,Image.open(pb) as last:
  assert first.size==last.size==(827,501)
  diff=ImageChops.difference(first.convert('RGB'),last.convert('RGB'))
  stats=ImageStat.Stat(diff)
  row=a['rows'][k]
  pairs[str(k)]=dict(label=row[0],xyz=[row[4],row[5]],angle=row[6:8],tri=row[3],avgPixelDifference=round(sum(stats.mean)/3,6),maxPixelDifference=max(hi for lo,hi in stats.extrema),identical=diff.getbbox() is None)
print('Pixel-perfect',sum(q['identical'] for q in pairs.values()),'out of',len(pairs),'max MAE',max(q['avgPixelDifference'] for q in pairs.values()))
(out/'画面对照.json').write_text(json.dumps(pairs,ensure_ascii=False,indent=2),'utf8')
