from pathlib import Path
import json,sys
here=Path(__file__).resolve().parent
target=Path(sys.argv[1]).resolve() if len(sys.argv)>1 else here/'看游戏.html'
page=(here/'模板.html').read_text(encoding='utf-8')
for key,f in [('STYLE','画面.css'),('PLAYER','交互.js'),('CONTENT','内容.js')]:
    token='/*'+key+'*/'
    assert page.count(token)==1
    page=page.replace(token,(here/f).read_text(encoding='utf8'))
data=json.loads((here/'试弓实测.json').read_text(encoding='utf-8'))
assert page.count('/*FLIGHT*/')==1 and len(data)==12 and all(len(row)==6 and abs(row[2]-row[3])<=8 for row in data)
data=json.dumps(data,separators=(',',':'))
page=page.replace('/*FLIGHT*/',data)
if target.exists() and target.read_bytes()!=page.encode('utf8'):raise FileExistsError('指定新的输出文件名，保留原件')
if not target.exists():
    with target.open('xb') as f:f.write(page.encode('utf8'))
print(target)
