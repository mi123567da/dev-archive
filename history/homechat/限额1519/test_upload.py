import os,sys,secrets,hashlib,subprocess,time,json,io,zipfile,sqlite3
from pathlib import Path
from playwright.sync_api import sync_playwright
import httpx
base=Path('build')/('upload-'+secrets.token_hex(4))
base.mkdir()
url='http://127.0.0.1:18766/'
token=secrets.token_hex(32)
(base/'ticket').write_text(hashlib.sha256(token.encode()).hexdigest())
proc=subprocess.Popen([sys.executable,os.getenv('TEST_APP','server.py')],env={**os.environ,'HOMECHAT_DATA':str(base),'HOMECHAT_PORT':'18766'})
def office(name,part,xml):
    with zipfile.ZipFile(base/name,'w',zipfile.ZIP_DEFLATED) as z:z.writestr(part,xml)
office('memo.docx','word/document.xml','<root><p><r><t>helloDOCX</t></r></p></root>')
office('sheet.xlsx','xl/worksheets/sheet1.xml','<root><row><c><v>helloXLSX</v></c></row></root>')
office('slides.pptx','ppt/slides/slide1.xml','<root><p><r><t>helloPPTX</t></r></p></root>')
(base/'note.txt').write_text('helloTXT','utf8')
try:
 for i in range(40):
    if proc.poll()!=None:raise RuntimeError('test port busy')
    try:
        if httpx.get(url,trust_env=False).status_code==200:break
    except Exception:time.sleep(.2)
 with sync_playwright() as w:
    b=w.chromium.launch(channel='chrome',args=['--no-proxy-server'])
    gen=b.new_page()
    gen.set_content('<p style="font-size:48px">helloPDF</p>')
    gen.pdf(path=base/'manual.pdf')
    gen.set_viewport_size({'width':3000,'height':1800})
    gen.set_content('<div style="text-align:center;font: bold 400px Arial;padding-top:500px;color:blue">T93Z6</div>')
    gen.screenshot(path=base/'test.png')
    p=b.new_page(viewport={'width':390,'height':844},is_mobile=True,has_touch=True)
    p.set_default_timeout(10000)
    errors=[]
    p.on('pageerror',lambda e:errors.append(str(e)[:120]))
    p.on('console',lambda m:print(m.type,m.text[:160]) if m.type=='error' else None)
    sent=[]
    p.on('request',lambda r:sent.append(1) if r.url.endswith('/api/chat') else None)
    p.goto(url+'#'+token)
    p.wait_for_selector('#input')
    p.click('#attach')
    with p.expect_file_chooser() as choose:p.click('#content .solid')
    assert choose.value.is_multiple()
    choose.value.set_files([base/f for f in ['memo.docx','sheet.xlsx','slides.pptx','note.txt']])
    p.wait_for_selector('.upload:nth-child(4)')
    assert p.evaluate("files.map(v=>v.data)")==['helloDOCX','helloXLSX','helloPPTX','helloTXT']
    p.locator('.inspect').first.click()
    assert p.inner_text('.preview')=='helloDOCX'
    p.click('#close')
    for i in range(4):p.locator('.removeFile').first.click()
    p.set_input_files('#file',base/'manual.pdf')
    p.wait_for_selector('.upload, #toast:not([hidden])')
    if not p.locator('.upload').count():raise RuntimeError(p.inner_text('#toast'))
    assert 'helloPDF' in p.evaluate('files[0].data')
    p.click('.removeFile')
    print('PASS preview/removal, DOCX XLSX PPTX text and PDF',flush=True)
    p.set_input_files('#file',base/'test.png')
    p.wait_for_selector('.upload')
    assert p.inner_text('#mode')=='临时'
    assert '2048' in p.inner_text('.upload') and p.evaluate("files[0].data.length")<=2097152
    p.fill('#input','Read the 5 characters in this picture. Return only those characters.')
    assert p.evaluate('document.documentElement.scrollWidth<=innerWidth')
    p.screenshot(path='evidence/图片压缩.png')
    assert not sent
    p.click('#send')
    p.wait_for_selector('.assistant button,#toast:not([hidden])',timeout=145000)
    assert p.locator('.assistant button').count(),p.inner_text('#toast')
    assert 'T93Z6' in p.inner_text('.assistant')
    assert not p.locator('.upload').count()
    p.screenshot(path='evidence/识图实聊.png')
    assert sqlite3.connect(base/'chat.db').execute('select count(*) from chats').fetchone()[0]==0
    p.click('#fresh')
    p.set_input_files('#file',dict(name='big.jpg',mimeType='image/jpeg',buffer=bytes(30*1024*1024+1)))
    p.get_by_text('原图最大 30 MB').wait_for()
    assert not errors,errors
    print('PASS downsize 3000 -> 2048, real Magpie DeepSeek vision, no saved chat, oversize rejected',flush=True)
    b.close()
finally:proc.terminate();proc.wait()
