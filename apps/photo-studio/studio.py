import os,sys,subprocess,threading,webbrowser,json,time,secrets,io,shutil,traceback,logging,urllib.request
from pathlib import Path
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
from logging.handlers import RotatingFileHandler
from datetime import datetime
from urllib.parse import urlsplit
BASE=Path(__file__).resolve().parent
HOME=Path((BASE/'home.txt').read_text(encoding='utf-8-sig').strip())
OUT=HOME/'成品'
LOOKS=json.loads((BASE/'lenskit'/'looks.json').read_text('utf-8-sig'))
STYLES={x['id'] for x in LOOKS}
def normalize(opts):
    if not isinstance(opts,dict):raise ValueError
    opts.setdefault('style','original')
    opts.setdefault('opticsOnly',False)
    if opts['style'] not in STYLES or type(opts['opticsOnly']) is not bool:raise ValueError
    for k in ('aperture','flash'):
        v=opts.setdefault(k,0)
        if type(v) is not int or not 0<=v<=100:raise ValueError
    if opts['opticsOnly']:
        opts.update(face=False,tile=False,features=False,mode='protect',brush=b'')
    return opts
WORK=BASE/'cache'/'jobs'
for d in (OUT,WORK):d.mkdir(exist_ok=True,parents=True)
PORT=8876
HOST=f'127.0.0.1:{PORT}'
URL='http://'+HOST
KEY=secrets.token_hex(24)
identity='photo-studio-v1'
logging.basicConfig(handlers=[RotatingFileHandler(BASE/'studio.log',maxBytes=300000,backupCount=1,encoding='utf8')],level=logging.INFO,format='%(asctime)s %(message)s')
lock=threading.RLock()
current={'phase':'idle'}
worker=None
cancelled=False
def update(**fields):
    with lock:current.update(fields)
def snapshot():
    with lock:return current.copy()

def prepare(raw,opts,job):
    import cv2,numpy as np
    from PIL import Image,ImageOps,ImageFilter,ImageCms
    normalize(opts)
    src=Image.open(io.BytesIO(raw),formats=['JPEG','PNG','WEBP'])
    if src.width*src.height>24000000 or min(src.size)<128 or max(src.size)>6*min(src.size):
        raise ValueError('请选用 2400 万像素以内、短边至少 128 像素、长宽比不超过 6 的照片')
    if getattr(src,'is_animated',False):raise ValueError('请使用静态照片')
    im=ImageOps.exif_transpose(src)
    alpha=im.convert('RGBA').getchannel('A') if im.mode in ('RGBA','LA') or 'transparency' in im.info else None
    if im.info.get('icc_profile'):
        try:
            im=ImageCms.profileToProfile(im,ImageCms.ImageCmsProfile(io.BytesIO(im.info['icc_profile'])),ImageCms.createProfile('sRGB'),outputMode='RGB')
        except Exception:im=im.convert('RGB')
    rgb=im.convert('RGB');rgb.info.clear()
    if alpha is not None:rgb.putalpha(alpha)
    rgb.save(job/'source.png',compress_level=2)
    w,h=rgb.size
    mask=Image.new('L',(w,h),255)
    if opts['brush']:
        buf=Image.open(io.BytesIO(opts['brush']),formats=['PNG'])
        if max(buf.size)>4096:raise ValueError('选区尺寸无效')
        mask=buf.convert('RGBA').getchannel('A').resize((w,h),Image.Resampling.BILINEAR)
        if opts['mode']=='protect':mask=ImageOps.invert(mask)
        # Feather only inward, leave unpainted pixels untouched.
        from PIL import ImageChops
        mask=ImageChops.darker(mask,mask.filter(ImageFilter.GaussianBlur(max(w,h)*.004)))
    faces=[]
    if opts['face']:
        preview=rgb.convert('RGB')
        preview.thumbnail((1200,1200))
        pw,ph=preview.size
        detector=cv2.FaceDetectorYN.create(str(BASE/'models'/'yunet.onnx'),'',(pw,ph),.72,.3,150)
        _,found=detector.detect(cv2.cvtColor(np.asarray(preview),cv2.COLOR_RGB2BGR))
        if found is not None:
            from PIL import ImageChops
            cover=np.full((ph,pw),255,np.uint8)
            for res in found:
                x,y,r,b=map(float,res[:4])
                faces.append([round(x/pw,4),round(y/ph,4),round(r/pw,4),round(b/ph,4)])
                if opts.get('features') and r>48:
                    pts=res[4:14].reshape(5,2)
                    # Keep landmarks and the edge of the face; blend a fraction of the detail on cheeks.
                    local=np.full_like(cover,255)
                    cv2.ellipse(local,(round(x+r*.50),round(y+b*.49)),(int(r*.63),int(b*.64)),0,0,360,92,-1)
                    for k,(u,v) in enumerate(pts[:3]):
                        axes=(round(.20*r),round(.105*b)) if k<2 else (round(.13*r),round(.13*b))
                        cv2.ellipse(local,(int(u),int(v)),axes,0,0,360,0,-1)
                    cv2.line(local,tuple(pts[3].astype(int)),tuple(pts[4].astype(int)),0,max(4,int(b*.21)))
                    np.minimum(cover,local,out=cover)
                else:
                    cv2.ellipse(cover,(round(x+r*.50),round(y+b*.49)),(int(r*.63),int(b*.64)),0,0,360,0,-1)
            blur=max(1.0,min(max(pw,ph)*.009,min(f[2]*pw for f in faces)*.038))
            softened=Image.fromarray(cover).filter(ImageFilter.GaussianBlur(blur)).resize((w,h),Image.Resampling.BILINEAR)
            mask=ImageChops.darker(mask,softened)
    if not mask.getbbox():raise ValueError('没有可精修的区域，请调整涂抹范围或人脸保护')
    mask.save(job/'mask.png')
    config={k:opts[k] for k in ('level','tile','seed','style','aperture','flash','opticsOnly')}
    (job/'job.json').write_text(json.dumps(config),'utf-8')
    return len(faces),w,h

def run(raw,opts,ident):
    global worker
    job=WORK/ident
    job.mkdir()
    started=time.monotonic()
    try:
        faces,w,h=prepare(raw,opts,job)
        del raw
        update(faces=faces,percent=2,message='准备启动精修引擎',width=w,height=h)
        with lock:
            if cancelled:raise InterruptedError
            worker=subprocess.Popen([str(BASE/'env'/'Scripts'/'python.exe'),'-B','-u',str(BASE/'engine.py'),str(job)],cwd=BASE,
                creationflags=subprocess.CREATE_NO_WINDOW,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,
                stdin=subprocess.DEVNULL,encoding='utf8',errors='replace',env={**os.environ,'PYTHONUTF8':'1','PYTHONNOUSERSITE':'1'})
        last=''
        for line in worker.stdout:
            if line.startswith('@['):
                p,msg=json.loads(line[1:])
                update(percent=p,message=msg)
            else:
                last=(last+line)[-3500:]
                logging.info(line.rstrip())
        rc=worker.wait()
        with lock:
            if cancelled:raise InterruptedError
            if rc!=0:
                if 'portrait-not-found' in last:raise ValueError('请选择一张人像轮廓清晰、背景可见的照片，或恢复默认后只做精修')
                if 'out of memory' in last.lower():raise ValueError('显存不足，请关闭其他占用显卡的程序或关闭结构加强重试')
                raise RuntimeError('engine error '+str(rc))
            prefix='光效_' if opts['opticsOnly'] else '精修_'
            name=prefix+datetime.now().strftime('%Y%m%d_%H%M%S')+'_'+ident[:5]+'.png'
            partial=OUT/('.'+name+'.part')
            try:
                shutil.copyfile(job/'result.png',partial)
                partial.replace(OUT/name)
            finally:partial.unlink(missing_ok=True)
            update(phase='done',name=name,percent=100,message='光效完成' if opts['opticsOnly'] else '精修完成',elapsed=round(time.monotonic()-started,1))
    except InterruptedError:update(phase='cancelled',message='已取消，本次未保存')
    except Exception as e:
        logging.exception('job failed')
        msg='精修未完成，请检查照片格式和显卡，详情见 studio.log'
        if isinstance(e,ValueError) and str(e)[:1] in '请没选':msg=str(e)
        update(phase='error',message=msg)
    finally:
        with lock:
            if current.get('id')==ident:worker=None
        for f in ('source.png','mask.png','job.json','result.png'):(job/f).unlink(missing_ok=True)
        try:job.rmdir()
        except OSError:pass

class Handler(BaseHTTPRequestHandler):
    def log_message(self,*args):pass
    def send(self,obj,status=200,kind='application/json; charset=utf-8'):
        if not isinstance(obj,bytes):obj=json.dumps(obj,ensure_ascii=False).encode()
        self.send_response(status)
        for key,value in [('Content-Type',kind),('Cache-Control','no-store'),('X-Content-Type-Options','nosniff'),('X-Frame-Options','DENY'),
            ('Content-Security-Policy',"default-src 'self'; img-src 'self' blob: data:; style-src 'self' 'unsafe-inline'; script-src 'self' 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'"),('Content-Length',str(len(obj)))]:
            self.send_header(key,value)
        self.end_headers()
        try:self.wfile.write(obj)
        except (ConnectionResetError,BrokenPipeError):pass
    def do_GET(self):
        if self.headers.get('Host')!=HOST:return self.send({},403)
        path=urlsplit(self.path).path
        if path=='/health':return self.send({'app':identity})
        if path=='/':
            html=(BASE/'index.html').read_text('utf-8-sig').replace('__KEY__',KEY)
            html=html.replace('__LOOKS__',json.dumps(LOOKS,ensure_ascii=False).replace('<',r'\u003c'))
            return self.send(html.encode(),kind='text/html; charset=utf-8')
        if path=='/favicon.ico':return self.send(b'',204)
        if self.headers.get('X-Studio')!=KEY:return self.send({},403)
        s=snapshot()
        if path=='/status':return self.send(s)
        if path=='/image/'+s.get('id','-') and 'name' in s and (OUT/s['name']).is_file():
            return self.send((OUT/s['name']).read_bytes(),kind='image/png')
        return self.send({},404)
    def do_POST(self):
        global cancelled
        if self.headers.get('Host')!=HOST or self.headers.get('X-Studio')!=KEY or self.headers.get('Origin',URL)!=URL:return self.send({},403)
        try:
            if self.path=='/open':
                os.startfile(str(OUT));return self.send({})
            with lock:
                if self.path=='/stop':
                    if current['phase']=='busy':
                        cancelled=True
                        if worker and worker.poll() is None:worker.terminate()
                    return self.send({})
                if current['phase']=='busy':return self.send({'error':'已有照片正在处理'},409)
                if self.path=='/exit':
                    self.send({});threading.Thread(target=self.server.shutdown,daemon=True).start();return
            if self.path!='/run':return self.send({},404)
            n=int(self.headers.get('Content-Length','0'))
            split=int(self.headers['X-Size'])
            if not 0<split<=n<=50*1024**2:return self.send({'error':'文件超过 50 MB'},413)
            try:opts=normalize(json.loads(self.headers['X-Options']))
            except (TypeError,ValueError,KeyError):return self.send({'error':'请恢复默认后重新选择光效参数'},400)
            if opts['level'] not in [0,1,2] or opts['mode'] not in ['protect','only']:raise ValueError
            self.connection.settimeout(40)
            raw=self.rfile.read(split)
            opts.update(brush=self.rfile.read(n-split),seed=secrets.randbelow(2**31))
            if not opts['brush'] and opts['mode']=='only':return self.send({'error':'请先涂出需要精修的范围'},400)
            with lock:
                if current['phase']=='busy':return self.send({'error':'已有照片正在处理'},409)
                ident=secrets.token_hex(8);cancelled=False
                current.clear()
                update(phase='busy',id=ident,message='正在读取照片',percent=1,face=opts['face'],tile=opts['tile'],level=opts['level'],opticsOnly=opts['opticsOnly'],style=opts['style'],aperture=opts['aperture'],flash=opts['flash'])
                threading.Thread(target=run,args=(raw,opts,ident),daemon=False).start()
                return self.send(snapshot())
        except Exception:
            logging.exception('request failed')
            self.send({'error':'无法读取这张照片，请换用 JPG、PNG 或 WebP'},400)

if __name__=='__main__':
    try:server=ThreadingHTTPServer(('127.0.0.1',PORT),Handler)
    except OSError:
        try:
            check=urllib.request.build_opener(urllib.request.ProxyHandler({})).open(URL+'/health',timeout=3)
            assert json.load(check)['app']==identity
            webbrowser.open(URL)
        except Exception:
            import ctypes
            ctypes.windll.user32.MessageBoxW(0,'本机端口 8876 被其他程序占用，请先释放该端口。','映室',16)
    else:
        # Remove only stale inputs created by interrupted jobs of this application.
        for old in WORK.iterdir():
            if old.is_dir() and not old.is_junction() and not old.is_symlink() and len(old.name)==16 and all(c in '0123456789abcdef' for c in old.name):
                try:
                    for filename in ('source.png','mask.png','job.json','result.png'):(old/filename).unlink(missing_ok=True)
                    old.rmdir()
                except OSError:pass
        logging.info('ready on localhost')
        if '--quiet' not in sys.argv:threading.Timer(.4,webbrowser.open,args=[URL]).start()
        server.serve_forever()
        server.server_close()

