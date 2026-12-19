"""Local portrait optics. Input is RGB. Inverse depth is relative, not a metric distance."""
from pathlib import Path
import sys,os
import numpy as np,cv2
from PIL import Image
ROOT=Path(__file__).resolve().parent
sys.path.insert(0,str(ROOT/'runtime'))
cv2.setNumThreads(3)

def unit(x):return np.clip(x,0.,1.)
def smooth(x):
    x=unit(x)
    return x*x*(3.-2.*x)
def blur(x,s):
    return cv2.GaussianBlur(x,(0,0),max(.4,float(s)))
def resize(x,w,h):
    return cv2.resize(x,(w,h),interpolation=cv2.INTER_LINEAR)
def mono(x):
    return cv2.cvtColor(x,cv2.COLOR_RGB2GRAY)
def predict(rgb,kind,res=512):
    import onnxruntime as ort
    so=ort.SessionOptions()
    so.intra_op_num_threads=min(5,os.cpu_count() or 2)
    so.inter_op_num_threads=1
    so.log_severity_level=3
    session=ort.InferenceSession(str(ROOT/(kind+'.onnx')),so,providers=['CPUExecutionProvider'])
    h,w=rgb.shape[:2]
    matte=kind=='matte'
    align=32 if matte else 14
    scale=min((res if matte else 518)/min(h,w),(int(res*1.58) if matte else 868)/max(h,w))
    a,b=[max(align,round(n*scale/align)*align) for n in [w,h]]
    img=cv2.resize(rgb,(a,b),interpolation=cv2.INTER_LINEAR if matte else cv2.INTER_CUBIC)
    img=img.astype(np.float32)/255.
    if matte:img=img*2-1.
    else:img=(img-np.float32([.485,.456,.406]))/np.float32([.229,.224,.225])
    res=session.run(None,{session.get_inputs()[0].name:np.ascontiguousarray(img.transpose(2,0,1)[None])})[0].squeeze()
    if res.ndim!=2 or not np.isfinite(res).all():raise ValueError('invalid prediction')
    if not matte:
        lo,hi=np.percentile(res,(1,99))
        res=unit((res-float(lo))/max(.001,float(hi-lo)))
    return resize(res.astype(np.float32),w,h).clip(0,1)

def project(rgb,mask,r):
    # RGB guided filter. Solve the 3x3 covariance system per pixel analytically.
    def mean(a):return cv2.boxFilter(a,-1,(2*r+1,2*r+1))
    avg=mean(mask)
    x,y,z=cv2.split(rgb)
    mx,my,mz=mean(x),mean(y),mean(z)
    eps=.0021
    xx,yy,zz=mean(x*x)-mx*mx+eps,mean(y*y)-my*my+eps,mean(z*z)-mz*mz+eps
    xy,xz,yz=mean(x*y)-mx*my,mean(x*z)-mx*mz,mean(y*z)-my*mz
    gx,gy,gz=mean(x*mask)-mx*avg,mean(y*mask)-my*avg,mean(z*mask)-mz*avg
    aa=yy*zz-yz*yz;ab=xz*yz-xy*zz;ac=xy*yz-xz*yy
    bb=xx*zz-xz*xz;bc=xy*xz-xx*yz;cc=xx*yy-xy*xy
    det=np.maximum(xx*aa+xy*ab+xz*ac,1e-10)
    ax=(aa*gx+ab*gy+ac*gz)/det
    ay=(ab*gx+bb*gy+bc*gz)/det
    az=(ac*gx+bc*gy+cc*gz)/det
    return unit(mean(ax)*x+mean(ay)*y+mean(az)*z+mean(avg-ax*mx-ay*my-az*mz))
def box(x,r):
    k=max(1,round(r))*2+1
    return cv2.boxFilter(x,-1,(k,k))
def estimate(rgb,weight,r):
    # Normalised convolution at two scales extrapolates clean colour behind fuzzy boundaries.
    val=rgb*weight[:,:,None]
    num=box(val,r)
    denom=box(weight,r)
    rescue=unit(1.-denom*6.)*.38
    num+=box(val,4*r)*rescue[:,:,None]
    denom+=box(weight,4*r)*rescue
    return np.where((denom>.0001)[:,:,None],num/np.maximum(.0001,denom[:,:,None]),rgb),denom
def refine(im,coarse,mid,fine):
    h,w=coarse.shape
    r=max(2,round(min(w,h)/305))
    # Keep semantic context from the small pass. High resolution is only reliable at contours.
    coarse_mid=.35*coarse+.65*mid
    k=2*round(r*4.0)+1
    band=cv2.dilate(coarse_mid,None,iterations=k//2)-cv2.erode(coarse_mid,None,iterations=k//2)
    use=unit(band*2.0)
    support=unit(1.55-np.abs(fine-mid)*1.28)
    m=coarse_mid+use*support*(.72*fine+.28*mid-coarse_mid)
    # A consensus between the larger passes can reject a nearby object merged at 512 px.
    agreed=unit(1.-np.abs(mid-fine)*3.)*use
    m+=(.55*mid+.45*fine-m)*agreed*.65
    rgb=np.float32(im)/255.
    g=project(rgb,m,r)
    m=unit(.49*m+.51*g)
    m=unit((m-.007)/.986)
    # Re-project ambiguous pixels between nearby reliable foreground and background colour.
    # Only trust projections with a convincing colour separation and small reconstruction error.
    fg,fw=estimate(rgb,smooth((m-.86)/.12),r+1)
    bg,bw=estimate(rgb,smooth((.14-m)/.12),r+1)
    line=fg-bg
    contrast=np.sum(line*line,axis=2)
    t=unit(np.sum((rgb-bg)*line,axis=2)/np.maximum(.0001,contrast))
    err=np.sum((rgb-bg-t[:,:,None]*line)**2,axis=2)
    strength=smooth(contrast/.055)*unit(np.minimum(fw,bw)*38.)*np.exp(-err/.018)
    conf=unit(np.minimum(m,1-m)*16)
    m+=.54*strength*conf*np.clip(t-m,-.33,.33)
    return unit(m)

def vitmatte(im,mask,model=None):
    import onnxruntime as ort
    so=ort.SessionOptions()
    so.intra_op_num_threads=min(6,os.cpu_count() or 2)
    so.inter_op_num_threads=1
    so.log_severity_level=3
    session=ort.InferenceSession(str(model or Path(__file__).resolve().parent/'vitmatte.onnx'),so,providers=['CPUExecutionProvider'])
    h,w=mask.shape
    ratio=min(1.,1408/max(h,w), (1480000/(h*w))**.5)
    W,H=[round(v*ratio) for v in (w,h)]
    fine=resize(mask,W,H)
    r=max(5,round(min(W,H)/71))
    # Two high-confidence anchor regions, plus an unknown band around the contour.
    lo=cv2.erode(fine,None,iterations=r)
    hi=cv2.dilate(fine,None,iterations=r)
    trimap=np.where(lo>.91,1.,np.where(hi<.09,0.,128./255)).astype('float32')
    rgb=cv2.resize(im,(W,H),interpolation=cv2.INTER_AREA)
    x=np.dstack([np.float32(rgb)/127.5-1,trimap])
    x=np.pad(x,[(0,(-H)%32),(0,(-W)%32),(0,0)])
    value=session.run(None,{session.get_inputs()[0].name:np.ascontiguousarray(x.transpose(2,0,1)[None])})[0].squeeze()[:H,:W]
    if not np.isfinite(value).all():raise ValueError('bad alpha')
    poly=unit(np.where(trimap==1,1.,np.where(trimap==0,0.,value))).astype(np.float32)
    return resize(poly,w,h)

def fields(im,notify=lambda *args:None):
    notify(9,'识别人物与背景')
    coarse=predict(im,'matte',512)
    notify(20,'校正发丝和衣物边界')
    mid=predict(im,'matte',768)
    fine=predict(im,'matte',1024)
    alpha=refine(im,coarse,mid,fine)
    del coarse,mid,fine
    if np.mean(alpha>.66)<.004 or np.mean(alpha<.25)<.004:raise ValueError('portrait-not-found')
    notify(32,'细化半透明轮廓')
    vi=vitmatte(im,alpha)
    # The 4-channel trimap model favours contiguous shapes. Keep a part of the
    # original hair matte only near plausible edge details, not isolated labels.
    if np.mean(np.abs(vi-alpha))<.06:
        trust=unit(1.12-1.35*np.abs(alpha-vi))
        residual=alpha-box(alpha,2)
        fine=unit(vi+.135*trust*(alpha-vi)+.17*trust*residual)
        alpha=unit(.79*fine+.21*project(np.float32(im)/255.,fine,2))
        alpha=unit((alpha-.004)/.992)
    notify(51,'估计前后距离与焦点')
    depth=predict(im,'depth')
    h,w=alpha.shape
    # Keep spatial depth local. Do not let the estimated depth of the subject
    # leak into the background or jump discontinuously directly behind fine hair.
    focus=float(np.median(depth[alpha>.66]))
    r=max(3,round(min(w,h)/110))
    outside=smooth((.24-alpha)/.22)
    den=box(outside,r)
    ratio=unit(1.0-3.0*den)*.45
    d=(box(depth*outside,r)+ratio*box(depth*outside,3*r))/np.maximum(.0001,den+ratio*box(outside,3*r))
    d=np.where(den+ratio*box(outside,3*r)>.001,d,depth)
    back=float(np.percentile(d[alpha<.25],8))
    far=unit((focus-d)/max(.20,focus-back))
    return alpha,depth,far



def disc(radius):
    # Antialiased circular pupil, slight rim on bigger highlights.
    k=int(np.ceil(radius))
    u,v=np.ogrid[-k:k+1,-k:k+1]
    d=np.sqrt(u*u+v*v)
    a=unit(radius+.5-d)*(1.+.18*smooth((d/radius-.7)/.3))
    return (a/a.sum()).astype('float32')

def defocus(plate,alpha,depth,far,amount):
    h,w=alpha.shape
    sz=min(w,h)/1080.
    focus=float(np.median(depth[alpha>.65])) if np.any(alpha>.65) else .72
    front=smooth((depth-focus-.03)/.52)
    plane=blur(np.maximum(far,.65*front),max(1.,sz*2.5))
    # Return to zero circle of confusion on the focal plane. Model the aperture
    # response continuously even when the largest radius is below a pixel.
    max_r=sz*20.0*amount**1.58
    radius=max_r*unit(plane*1.02)**1.10
    power=1.84
    lin=plate**power
    y=mono(plate)
    nb=blur(y,max(1.5,max_r*.57))
    key=smooth((y-.60)*3.3)*smooth((.63-nb)*2.4)*smooth((y-nb-.08)*2.45)
    # Attribute flare to small lights only, never to the protected contour.
    spec=1.+4.05*amount*key*(1.-alpha)
    vis=1.-alpha
    base=np.dstack((lin*spec[:,:,None],np.ones_like(vis)))*vis[:,:,None]
    accum=lin.copy()
    last=lin
    prev=0.
    # Small pupil steps retain variation between near and medium depths.
    for r in np.linspace(.86,max(.86,max_r),max(1,min(8,round(max_r**.72+1)))):
        z=cv2.filter2D(base,-1,disc(float(r)),borderType=cv2.BORDER_REFLECT)
        current=np.where(z[:,:,3:4]>.004,z[:,:,:3]/np.maximum(z[:,:,3:4],.004),last)
        frac=unit((radius-prev)/max(1e-5,float(r-prev)))[:,:,None]
        accum+=(current-last)*frac
        prev=r
        last=current
    # A camera resolves slight noise even in a defocused background. Match the input's
    # smooth-region noise floor rather than transporting edges from the source.
    out=unit(accum)**(1./power)
    texture=y-blur(y,.85)
    local=box(texture*texture,4)
    sel=(alpha<.04)&(y>.06)&(y<.92)
    if sel.any():
        noise=min(.0055,float(np.percentile(local[sel],20))**.5*.71)
        if noise>.00025:
            n=np.random.default_rng(83491).standard_normal(y.shape,dtype=np.float32)
            out+=((noise*n)*smooth((radius-.5)/2.8))[:,:,None]
    return unit(out),radius

def exposure(rgb,alpha,depth,far,flash,style):
    # Change light gradually with scene distance. Areas at the same distance
    # as the person still receive light. Preserve blacks, practicals and ambient hue.
    h,w=alpha.shape
    yy,xx=np.ogrid[0:h,0:w]
    r2=(((xx/w-.5)*1.68)**2+((yy/h-.413)*1.38)**2).astype('float32')
    y=mono(rgb)
    ambient=rgb.copy()
    if style=='indoor':
        ambient*=np.float32([1.011,1.,.990])
    if style=='window':
        ambient*=np.float32([1.033,1.011,.968])
        side=1 if np.mean(y[:,:w//2])>np.mean(y[:,w//2:]) else -1
        ambient+=(.065+side*(.5-xx/w)*.37)[:,:,None]*(rgb*(1-rgb))
    if style=='day':
        ambient+=.033*rgb*(1-rgb)
    ambient=unit(ambient)
    fg=ambient.copy()
    size=min(w,h)/1080.
    far=unit(far)
    point=unit(1.-.36*r2)
    lights=smooth((y-.68)/.31)*smooth((.76-blur(y,max(2.,size*11)))/.48)
    if style in ('night','dusk'):
        grade=unit(.22+.78*far)*(1.-.75*lights)
        if style=='night':
            tint=np.float32([.84,.788,.722])
            grade*=1.18
        else:
            tint=np.float32([.84,.923,1.026])
        ambient*=1.+grade[:,:,None]*(tint-1.)
    if flash:
        # The flash and the existing light share a gentle roll-off. No shifted copy
        # of the silhouette: it would paint an invented dark outline on shelves.
        near=unit(1.-far)
        reach=point*near**2.5
        strength=flash*(.89+.11*flash)
        dark=strength*(.105+.304*far+.042*r2)
        if style in ('dusk','night'):dark*=.87
        ambient*=(1.-dark*(1.-.91*lights))[:,:,None]
        ambient+=((.39*strength*reach)[:,:,None]*ambient*(1.-ambient))
        # Use existing contours, never sharpen through the hair/sky boundary.
        broad=blur(y,max(2.,14.*size))
        reflected=unit(.63+.25*broad+.1*depth)
        light=point*strength*reflected
        sheen=smooth((y-.36)*2.8)*unit((y-broad)*2.8)
        fg+=light[:,:,None]*(.67+.13*sheen)[:,:,None]*fg*(1.-fg)
    return unit(fg),unit(ambient)

def separate(rgb,alpha):
    # Estimate unoccluded background colours. Use all original detail on pure
    # exterior pixels. Recover the foreground as a premultiplied residual later.
    r=max(2,round(min(alpha.shape)/315.))
    est,den=estimate(rgb,smooth((.12-alpha)/.11),r)
    confidence=unit(den*80.)
    borrow=smooth(alpha/.095)*confidence
    plate=rgb+(est-rgb)*borrow[:,:,None]
    return unit(plate)

def process(rgb,alpha,depth,far,apl,flash,style):
    plate=separate(rgb,alpha) if apl else rgb
    if not flash and style in ('original','flash','balance'):
        fg=rgb
        env=plate
    else:
        fg,_=exposure(rgb,alpha,depth,far,flash,style)
        _,env=exposure(plate,alpha,depth,far,flash,style)
    if apl:
        env,radius=defocus(env,alpha,depth,far,apl)
    else:radius=np.zeros_like(alpha)
    # Work in differences on the input display RGB matte, preserving source pixels
    # when B' == B. Avoid a second alpha multiply on already mixed image I.
    # I + a*dF + (1-a)*(B' - B)   where I = a*F + (1-a)*B.
    # Physical aperture integration above uses linearised intensities.
    subject_delta=fg-rgb
    bg_delta=env-plate
    if flash or style in ('night','dusk'):
        # Diffuse the exposure difference in a narrow band, independently of texture.
        # This suppresses a hard boundary even where colours are ambiguous.
        px=max(.8,min(alpha.shape)/460.)
        inner=blur(alpha,px*1.8)
        matte=unit(.80*alpha+.20*inner)
        subject_delta*=unit(.67+.33*inner)[:,:,None]
        if not apl:
            return unit(rgb+subject_delta*matte[:,:,None]+bg_delta*(1.-matte[:,:,None])),radius
    # Reconstruct only the premultiplied foreground. The observation may contain
    # a sharp fragment of background, so attenuate implausible residuals using
    # local foreground colour and a confidence-weighted least squares solution.
    if not apl:
        return unit(rgb+subject_delta*alpha[:,:,None]+bg_delta*(1.-alpha[:,:,None])),radius
    r=max(2,round(min(alpha.shape)/290.))
    prior,conf=estimate(rgb,smooth((alpha-.84)/.14),r)
    af=alpha[:,:,None]
    residual=rgb-af*prior-(1.-af)*plate
    err=np.sqrt((residual*residual).mean(axis=2))
    trust=unit(conf*48.)*smooth((err-.014)/.085)
    # Report data term in the input's own colour space. Where the observations
    # agree, F+B are exact. Otherwise, split residual by matte confidence.
    k=(1.-alpha)**2/(alpha**2+(1.-alpha)**2)
    suppression=unit(conf*60.)*smooth((err-.028)/.15)
    attenuation=np.maximum(k*trust, (1.-smooth((alpha-.47)/.49))*suppression)*smooth((radius-.18)/1.45)
    recovered=rgb-residual*attenuation[:,:,None]
    shift=bg_delta*(1.-af)+subject_delta*af
    value=unit(recovered+shift)
    # Limit colour spikes only within the soft matte and only under defocus.
    uncertain=smooth((1.-alpha)*4)*smooth(alpha*6)*smooth(radius/3.)*suppression
    envelope=blur(value,.92)
    excess=value-envelope
    value-=.52*uncertain[:,:,None]*(excess-np.clip(excess,-.053,.053))
    return unit(value),radius
def render(im,opts,notify=lambda *args:None,precomputed=None):
    cv2.setNumThreads(3)
    apl,flash,style=opts['aperture']/100.,opts['flash']/100.,opts['style']
    if not apl and not flash and style in ('original','flash','balance'):return im.copy()
    w,h=im.size
    scale=min(1.,(3400000/(w*h))**.5,3200/max(w,h))
    size=(round(w*scale),round(h*scale))
    proxy=im.convert('RGB').resize(size,Image.Resampling.LANCZOS)
    arr=np.asarray(proxy)
    alpha,depth,far=precomputed if precomputed is not None else fields(arr,notify)
    notify(59,'校正边缘颜色和现场光比')
    rgb=np.float32(arr)/255.
    notify(70,'按距离计算焦外过渡' if apl else '保留原始景深')
    out,radius=process(rgb,alpha,depth,far,apl,flash,style)
    notify(94,'合成原尺寸照片')
    if size==(w,h):
        final=Image.fromarray(np.rint(unit(out)*255).astype(np.uint8))
    else:
        result=np.array(im.convert('RGB'))
        hi=1.
        if apl:
            core=cv2.erode(alpha,np.ones((3,3),np.uint8))
            retain=unit(1.-smooth(radius/.95)*(1.-smooth(core/.95)))
            hi=resize(retain,w,h)
        for k in range(3):
            correction=result[:,:,k].astype('float32')-resize(rgb[:,:,k],w,h)*255
            result[:,:,k]=np.clip(np.rint(255*resize(out[:,:,k],w,h)+hi*correction),0,255)
        final=Image.fromarray(result)
    if 'A' in im.getbands():final.putalpha(im.getchannel('A'))
    return final
