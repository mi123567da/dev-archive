"""Package the Neon redraw and keep the user's last release as a read-only baseline."""
from pathlib import Path
from urllib.parse import quote
from hashlib import sha256
import re,sys
here=Path(__file__).resolve().parent
base=here.parent/'output'
src=here/'src'
read=lambda p:p.read_text(encoding='utf-8-sig').strip()
previous=here.parent/'取件码消消乐-优化版.html'
target=here.parent/'取件码消消乐-Neon版.html'
assert sha256(previous.read_bytes()).hexdigest()=='1aff7fe319d22a173233b3478b693c2f50cb7f2696c1ed284b15383adbd4cee1'
prior=read(previous)
if '--setup' in sys.argv:
    for f in ['photo_test.py','preview.py','verify.py','smoke.py']:
        s=read(base/f).replace("next(root.parent.glob('*.html')).as_uri()","(root.parent/'取件码消消乐-Neon版.html').as_uri()")
        (here/f).write_text(s+'\n',encoding='utf8')
    (here/'cases.js').write_text(read(base/'cases.js').replace("fs.readdirSync('.').find(f=>f.endsWith('.html'))","require('node:path').resolve(__dirname,'../取件码消消乐-Neon版.html')")+'\n',encoding='utf8')
    print('Tests prepared for',target.name)
    sys.exit()
script=read(base/'script-check.js')
assert script in prior
assert script.count(read(base/'app.js'))==1
script=script.replace(read(base/'app.js'),read(src/'app.js'))
style=read(src/'ui.css')+'\n'+read(src/'responsive.css')
if (here/'integration.css').is_file():style+='\n'+read(here/'integration.css')
template=read(src/'page.html')
assert '@@FONT@@' in style
for marker,val in [('LOGO',read(src/'logo.svg')),('ICON',quote(read(src/'logo.svg'))),('SCENE',read(src/'scene.svg')),('CSS',style),('FONT',read(base/'font.txt')),('SCRIPT',script)]:
    assert '@@'+marker+'@@' in template,marker
    template=template.replace('@@'+marker+'@@',val)
assert '@@' not in template and template.count('<script>')==1 and template.count('</script>')==1
assert 'connect-src \'none\'' in template and 'qjm-xxl:v2' in template
ids=lambda s:set(re.findall(r'\bid="([\w-]+)"',re.sub(r'<svg\b.*?</svg>','',s.split('<script>')[0],flags=re.S)))
assert not ids(prior)-ids(template),ids(prior)-ids(template)
assert not re.search(r'''(?:src|href)=["'](?:https?:)?//''',template)
assert not re.search(r'@import\s+|url\([\'"]?(?:https?:)?//',style)
assert read(base/'model.json') in template
(here/'check.js').write_text(script+'\n',encoding='utf8')
tmp=here/'delivery.tmp'
tmp.write_text(template+'\n',encoding='utf8')
if '--check' in sys.argv:
    print('Dry run',len(template), 'chars, visual change?',template!=prior)
else:
    assert template!=prior,'New visual layer absent'
    tmp.replace(target)
    print(target.name,target.stat().st_size,sha256(target.read_bytes()).hexdigest())

