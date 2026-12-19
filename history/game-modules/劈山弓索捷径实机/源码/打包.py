"""内联逻辑、地形、界面与原始许可。无服务器或前端依赖。"""
from pathlib import Path
import json, runpy
src=Path(__file__).resolve().parent
root=src.parent
def read(file):
    return file.read_text(encoding='utf-8-sig')
runpy.run_path(str(src/'制图.py'))
out=read(src/'界面.html')
for key,data in {'DATA': json.dumps(json.loads(read(root/'地形.json')),ensure_ascii=False,separators=(',',':')),
                 'ENGINE':read(src/'行走.js'),'VIEW':read(src/'画面.js'),'LICENSE':read(root/'资料'/'LICENSE.txt')}.items():
    assert out.count('/*'+key+'*/')==1
    out=out.replace('/*'+key+'*/',data)
final=root/'劈山·弓索捷径.html'
tmp=final.with_suffix('.html.part')
tmp.write_text(out,encoding='utf-8')
tmp.replace(final)
print(final.name, final.stat().st_size,'bytes')

