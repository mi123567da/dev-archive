from pathlib import Path
import subprocess,base64,hashlib,sys,re
root=Path(sys.argv[1] if len(sys.argv)>1 else '.')/'web'
def read(file):return (root/file).read_text('utf8')
def save(file,data):
    tmp=(root/(file+'.new'))
    tmp.write_text(data,'utf8')
    tmp.replace(root/file)
def encode(asset,size):
    return subprocess.check_output(['ffmpeg','-loglevel','error','-i',str(root/asset),'-vf',f'scale={size}:-1:flags=lanczos','-frames:v','1','-c:v','libwebp','-quality','72','-f','webp','pipe:1'])
(root/'mark.webp').write_bytes(encode('mark.png',224))
style=read('app.css')+'\n'+read('polish.css')
for file in ['ideas.png','glyphs.png']:
    uri='data:image/webp;base64,'+base64.b64encode(encode(file,160 if file=='ideas.png' else 204)).decode()
    style=style.replace('/'+file,uri)
client=';\n'.join(read(f) for f in ['app.js','attachments.js'])
client=client.replace('__GLYPH_DATA__',uri)
version=hashlib.sha256((style+client).encode()+(root/'mark.webp').read_bytes()).hexdigest()[:12]
mark='/mark.webp?v='+version
save('client.js',client.replace('/mark.png',mark))
save('theme.css',style)
for f in ['index.html','home.html']:
    s=re.sub(r'/mark\.(?:png|webp)(?:\?v=[\da-f]+)?',mark,read(f))
    if f=='index.html':
        s=s[:s.index('<link rel="stylesheet"')]+f'<link rel="stylesheet" href="/theme.css?v={version}"><script defer src="/client.js?v={version}"></script>'+s[s.index('</head>'):]
    save(f,s)

import gzip
html=read('index.html')
html=html[:html.index('<link rel="stylesheet"')]+'<style>'+style+'</style>'+html[html.index('</head>'):]
assert '</script' not in client.lower()
html=html.replace('</body>','<script>'+client+'</script></body>')
html=html.replace(mark,'data:image/webp;base64,'+base64.b64encode(encode('mark.png',100)).decode())
save('shell.html',html)
print('shell compressed bytes',len(gzip.compress(html.encode(),9)))
