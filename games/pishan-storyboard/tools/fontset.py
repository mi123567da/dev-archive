"""Two local webfonts. Only the glyphs used by the theatre and production pages."""
from prints import *
from fontTools.ttLib import TTFont as Font
from fontTools import subset
from fontTools.varLib.instancer import instantiateVariableFont
import logging,shutil
logging.getLogger('fontTools.subset').setLevel(logging.ERROR)
def do():
 folder=OUT/'版式';folder.mkdir(exist_ok=True)
 a=''.join(f.read_text(encoding='utf8')for f in [WD/'数据.json',WD/'flowprompt.json',WD/'tmp/take-data.json',*WD.glob('web*.py'),*WD.glob('*.html'),*WD.glob('*.css'),*WD.glob('*.js')])
 chars=''.join(sorted(set(a+'　·“”‘’─—、。；！￥？﹒﹑：。、–…×% 〈〉（）[]《》…￥／＋−∶①②③④'+''.join(chr(z)for z in range(32,127)))))
 for family,code,identifier in [('zcoolxiaowei','Title','Pishan Headings'),('notosanssc','Text','Pishan Text')]:
  src=WD/'type-src'/family;face=Font(next(src.glob('*.ttf')))
  opt=subset.Options();opt.name_IDs=['*'];opt.name_languages=['*'];opt.name_legacy=True
  sub=subset.Subsetter(options=opt);sub.populate(text=chars.replace('回','') if code=='Title'else chars);sub.subset(face)
  if 'fvar'in face:face=instantiateVariableFont(face,{'wght':430},inplace=True)
  for n in face['name'].names:
   if n.nameID in [1,2,3,4,6,16,17]:
    word={2:'Regular',17:'Regular',6:identifier.replace(' ','')+'-Regular',3:identifier+' offline Regular'}.get(n.nameID,identifier)
    n.string=word.encode(n.getEncoding())
  face.flavor='woff'
  target=folder/(code+'.woff');face.save(target)
  nm=folder/(family+'-OFL.txt');shutil.copyfile(src/'OFL.txt',nm)
  print(family, len(face.getBestCmap()),target.stat().st_size)
 (folder/'字体来源.txt').write_text('''这套离线资料使用本地字体子集，许可随字体附上。

大标题    ZCOOL XiaoWei    /    Pishan Headings 仅用于标记本片子集
https://github.com/google/fonts/tree/main/ofl/zcoolxiaowei
正文    Noto Sans SC    /    Pishan Text 为本片固定字重子集
https://github.com/google/fonts/tree/main/ofl/notosanssc
两者均经 fontTools 选取字形，改用片内字体名并封装为 WOFF。字体使用 SIL Open Font License 1.1。
两字片名来自本片矢量题字。网页显示不需要联网。''',encoding='utf-8-sig')
if __name__=='__main__':do()

