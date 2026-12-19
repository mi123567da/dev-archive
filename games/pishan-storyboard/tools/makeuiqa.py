from pathlib import Path
root=Path('导演台')
v=(root/'verify.py').read_text(encoding='utf8')
o=(root/'look.py').read_text(encoding='utf8')
v=v[:v.index('def variants')]
v=v[:v.index('from demo import')]+"""from ink import WD,OUT
DEMO=OUT
TEMP=WD/'tmp'/'offcheck'
WORK=WD/'screening'/'web'
for d in [TEMP,WORK]:d.mkdir(exist_ok=True,parents=True)
"""+o[o.index('def open_browser'):o.index('if __name__==')]+v[v.index('from playwright'):]
v=v.replace("'试拍/第一场 门戏.mp4'","'两道门.mp4'").replace("'试拍/02.mp4'","'两道门/先听见刀.mp4'")
ix=v.index("    eq(p.locator('#fileList a')")
end=v.index("    for c in s['chapters']:",ix)
v=v[:ix]+"""    eq(p.locator('#fileList a').evaluate_all("list=>list.map(a=>a.getAttribute('href'))"),[t['url'] for t in s['links']])
    eq(p.locator('#fileList button').count(),6)
    p.locator('#fileList button').last.click()
    assert waitvideo(p)[3].endswith('Flow原片/B03.mp4')
    for i,t in enumerate(s['flow']):
        p.locator('#source').select_option(str(20+i))
        st=waitvideo(p)
        assert st[3].endswith(t['url']),(t,st)
        eq(st[1],[16,60,8,8.010884,8.010884][i])
"""+v[end:]
v+=r"""
def run():
 s=json.loads((WD/'数据.json').read_text(encoding='utf8'))
 with sync_playwright() as pw:
  br=open_browser(pw)
  try:
   for name in (sys.argv[1:] or ['desktop','mobile','viewports','allshots']):
    if name=='viewports':viewports(br)
    else:globals()[name](br,s)
    assert not errors and not network and not missing,(errors[:3],network[:2],missing[:2])
    (WORK/(name+'.json')).write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
  finally:
   print('uncaught',errors[:2],'network',network[:2],'missing',missing[:2],flush=True)
   br.close()
if __name__=='__main__':run()
"""
Path('uiqa.py').write_text(v,encoding='utf8')

