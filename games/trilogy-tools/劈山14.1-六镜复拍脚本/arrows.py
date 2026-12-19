"""Extract observed arrow motion from the six-shot replay. Never generate frames."""
import csv,sys,json,hashlib,shutil
from pathlib import Path
src=Path(sys.argv[1]).resolve(strict=True)
out=src/'四箭'
out.mkdir(exist_ok=True)
def read(path):
    with (src/path).open(encoding='utf8',newline='') as f:return list(csv.DictReader(f))
def sha(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def verify(ok,why):
    if not ok:raise RuntimeError(why)
R=read('trace.csv')
e=[r for r in read('events.csv') if r['input']=='RMB']
verify(len(e)==8,'four complete RMB cycles')
verify((e[0]['x'],e[0]['y'])==(e[2]['x'],e[2]['y']),'aim mismatch')
results=[]
samples=[]
pairs=[]
for j in range(4):
    on,off=e[2*j:2*j+2]
    a,b=int(on['frame']),int(off['frame'])
    verify(on['down']=='true' and off['down']=='false' and b-a==[60,5,30,12][j],'release')
    trace=[r for r in R if r['shot']=='bow' and r['shots']==str(j+1) and r['bullet']=='true']
    verify([int(x['f']) for x in trace]==list(range(b,b+len(trace))) and len(trace)>16,'tracking gap')
    first=trace[0]
    x,y,vx,vy=map(float,[first[k] for k in ('bx','by','bvx','bvy')])
    verify(abs(float(first['q'])-(b-a)/60)<.001 and first['drawing']=='false','charge or no release')
    points=[]
    for t in trace:
        dx=float(t['bx'])-x
        dy=float(t['by'])-y
        drop=dy-vy*dx/vx
        points.append((int(t['f']),dx,dy,drop))
        samples.append([j+1,b,int(t['f']),int(t['f'])-b,*[t[k] for k in ['bx','by','bvx','bvy','q','g']],round(dx,5),round(dy,5),round(drop,5)])
    def at(d):
        right=next(i for i,p in enumerate(points) if p[1]>=d)
        l,r=points[right-1:right+1]
        f=(d-l[1])/(r[1]-l[1])
        return dict(bracket=[l[0],r[0]],delta_y=round(l[2]+(r[2]-l[2])*f,4),drop=round(l[3]+(r[3]-l[3])*f,4))
    result=dict(arrow=j+1,press=a,release=b,release_s=round(b/60,4),held=b-a,aim=[float(on['x']),float(on['y'])],
        charge=float(first['q']),gravity=float(first['g']),initial_velocity=[vx,vy],last_sample=points[-1][0],samples=len(points),x300=at(300))
    if j<2:result['x390']=at(390)
    results.append(result)
    pairs.append(points)
    for idx in [b-1,b,b+1]:
        original=src/f'frames/{idx:05}.jpg'
        target=out/original.name
        shutil.copyfile(original,target)
        verify(sha(original)==sha(target),'raw image')
with (out/'逐帧轨迹.csv').open('w',encoding='utf-8-sig',newline='') as f:
    w=csv.writer(f)
    w.writerow(['arrow','release_f','frame','elapsed_frames','world_x','world_y','velocity_x','velocity_y','charge','gravity','delta_x','delta_y','drop_from_tangent'])
    w.writerows(samples)
(out/'松手与轨迹.json').write_text(json.dumps(results,ensure_ascii=False,indent=2),'utf8')
print([(x['release'],x['last_sample'],x.get('x390',x['x300'])) for x in results])

# Exact measured samples define the curves. The plate contains no composite frames.
names=['满弓','短按','上仰','再次搭弓']
colors=['#fdce79','#64e8ce','#f69584','#acbffe']
html=['''<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>主峰四箭</title><style>
body{font:16px/1.65 system-ui;color:#e4e8ed;background:#0b1625;max-width:1400px;margin:auto;padding:2.5vw}h1,h2{font-weight:600;color:#ffe3ac}h2{font-size:21px}img{width:100%;display:block;margin:4px 0 14px}a{color:#96dcf2}.pair,.three{display:grid;grid-template-columns:1fr 1fr;gap:16px}.three{grid-template-columns:repeat(3,1fr)}svg{display:block;width:100%;max-width:710px}summary{cursor:pointer}table{border-collapse:collapse;text-align:left}td,th{padding:7px 14px;border-bottom:1px solid #39516c}small{color:#aec2d4} @media(max-width:780px){.pair,.three{grid-template-columns:1fr}td,th{padding:4px}}
</style><body><h1>主峰四箭</h1><p>实际按下与松开鼠标右键，角色在同一处站立。前两箭瞄准同一个屏幕点。点击画面可查看原始全幅。</p>
<h2>同一横向距离，观察画面右端箭头</h2><div class="pair">''']
def img(f,label):
    original=src/f'frames/{f:05}.jpg'
    target=out/original.name
    if not target.exists():shutil.copyfile(original,target)
    verify(sha(original)==sha(target),'image byte comparison')
    return f'<a href="{target.name}">{label} · 第 {f} 帧<img loading="lazy" alt="{label}" src="{target.name}"></a>'
for j in range(2):
    p=min(pairs[j],key=lambda p:abs(p[1]-390))
    html.append(img(p[0],f'{names[j]}，前行 {p[1]:.2f}'))
html.append(f'''</div><p>水平前进 390 个世界单位时，相对初始射线的向下偏移分别为 {results[0]["x390"]["drop"]:.3f} 和 {results[1]["x390"]["drop"]:.3f}。上图取距离最近的实际帧，数值由相邻时刻的位置折算。</p><div class="pair"><div><h2>相对发射点的实测弹道</h2><svg viewBox="-56 -346 500 468" role="img" aria-label="四箭实测世界坐标，两轴同尺度，向下为正">''')
for x in range(0,401,100):
    html.append(f'<path d="M{x} -330V90" stroke="#39516c"/><text x="{x}" y="108" fill="#aec2d4" text-anchor="middle" font-size="13">{x}</text>')
for y in range(-300,51,50):
    html.append(f'<path d="M0 {y}H420" stroke="#39516c"/><text x="-8" y="{y+5}" fill="#aec2d4" text-anchor="end" font-size="13">{y}</text>')
for pts,c in zip(pairs,colors):
    xy=' '.join(f'{x:.4f},{y:.4f}' for _,x,y,_ in pts if x<=415)
    html.append(f'<polyline fill="none" stroke="{c}" stroke-width="2" points="{xy}"/>')
    for f,x,y,_ in pts:
        if x<=415:html.append(f'<circle fill="{c}" cx="{x:.4f}" cy="{y:.4f}" r="2.1"><title>第 {f} 帧</title></circle>')
html.append('''</svg><small>世界坐标横向向右、纵向向下为正，每个圆点对应一次物理采样。图中只显示前 415 个横向单位。</small></div><div><h2>按键与采样</h2><table><tr><th>箭</th><th>按下</th><th>松手</th><th>蓄力帧</th><th>末样本</th></tr>''')
for name,c,r in zip(names,colors,results):
    html.append(f'<tr><td style="color:{c}">{name}</td><td>{r["press"]}</td><td>{r["release"]}</td><td>{r["held"]}</td><td>{r["last_sample"]}</td></tr>')
html.append('''</table><p>以 60 Hz 逐帧记录当前最新一支箭，直到下一箭、箭消失或该镜结束。末样本不代表落点。帧号从 0 开始。</p><p><a href="逐帧轨迹.csv">逐帧数据 CSV</a>　<a href="松手与轨迹.json">详细参数 JSON</a></p></div></div>''')
for name,r in zip(names,results):
    html.append(f'<h2>{name} · 松手时间 {r["release_s"]:.3f} 秒</h2><div class="three">')
    html.extend(img(r['release']+k,label) for k,label in [(-1,'松手前'),(0,'松手'),(1,'松手后')])
    html.append('</div>')
(out/'四箭对照.html').write_text('\n'.join(html)+'</body></html>','utf8')
