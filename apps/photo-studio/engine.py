"""Offline SDXL refinement. One job per process so that idle UI uses no GPU memory."""
import os,sys,json,time,math
from pathlib import Path
BASE=Path(__file__).resolve().parent
os.environ.update(HF_HUB_OFFLINE='1',TRANSFORMERS_OFFLINE='1',HF_HUB_DISABLE_TELEMETRY='1',
                  HF_HOME=str(BASE/'cache'),PYTHONDONTWRITEBYTECODE='1')
sys.path.insert(0,str(BASE/'core'))
weights=BASE/'models'
def parts(n,size=1024):
    if n<=size:return [0]
    count=math.ceil((n-size)/(size-224))
    return [round((n-size)*i/count/8)*8 for i in range(count+1)]

def process(job):
    info=json.loads((job/'job.json').read_text('utf8'))
    def notify(p,msg):
        print('@'+json.dumps([int(p),msg]),flush=True)
    style=info.get('style','original')
    if info.get('opticsOnly'):
        from PIL import Image
        from lenskit.optics import render
        with Image.open(job/'source.png') as original:
            final=render(original,info,notify)
            notify(97,'正在保存光效成品')
            final.save(job/'result.png',compress_level=3)
        return
    notify(3,'正在准备本机显卡')
    import torch, numpy as np,cv2
    from PIL import Image
    import comfy.sd,comfy.sample,comfy.controlnet
    if not torch.cuda.is_available():raise RuntimeError("CUDA unavailable")
    cv2.setNumThreads(3)
    original=Image.open(job/'source.png')
    w,h=original.size
    strength=info['level']
    denoise=[.12,.19,.26][strength]
    blend=[.48,.68,.85][strength]
    seed=info['seed']
    # Only the residual is scaled back. Output pixels outside the selection stay original.
    ratio=min(1.,math.sqrt(3950000/(w*h)),3500/max(w,h))
    if max(w,h)<832:ratio=min(832/max(w,h),2.0)
    W,H=[max(256,round(n*ratio/8)*8) for n in (w,h)]
    src=np.array(original.convert('RGB').resize((W,H),Image.Resampling.LANCZOS))
    mask=Image.open(job/'mask.png').convert('L')
    roi=np.array(mask.resize((W,H)))
    xs=parts(W);ys=parts(H)
    windows=[(x,y) for y in ys for x in xs if roi[y:y+1024,x:x+1024].max()>0]
    if not windows:raise RuntimeError("empty mask")
    torch.cuda.reset_peak_memory_stats()
    notify(8,'正在加载写实模型')
    model,clip,vae,_=comfy.sd.load_checkpoint_guess_config(str(weights/'RealVisXL_V5.0_fp16.safetensors'),disable_dynamic=True)
    def encode(t):
        return clip.encode_from_tokens_scheduled(clip.tokenize(t),show_pbar=False)
    if style=='original':
        pos=encode('a candid photograph, true to life, natural light, authentic fine details, subtle realistic skin texture, individual strands of hair, natural fabric texture, balanced colors')
        neg=encode('plastic skin, airbrushed, overprocessed, oversaturated, harsh outlines, excessive sharpening, artifacts, fake texture, doll, painting, CGI, watermark, text')
    else:
        looks=json.loads((BASE/'lenskit'/'looks.json').read_text('utf-8-sig'))
        look=next(v for v in looks if v['id']==style)
        description=look['pos']
        # When the user turns an effect off, don't put it back through conditioning.
        if not info.get('flash') or not info.get('aperture'):
            parts_pos=description.split(', ')
            parts_pos=[part for part in parts_pos if
                (info.get('flash') or not any(x in part for x in ('flash','fill','cast shadow','specular'))) and
                (info.get('aperture') or not any(x in part for x in ('bokeh','defocus','depth separation','receding','shallow','fast normal','softness')))]
            description=', '.join(parts_pos)
        pos=encode(description+', preserved facial features, natural fine skin and fabric texture, realistic detail')
        neg=encode('plastic skin, airbrushed, overprocessed, oversaturated, harsh outlines, sharpening halos, artifacts, repeated patterns, fake texture, doll, painting, CGI, synthetic blur, smeared hair, distorted face')
    tile=None
    if info['tile']:
        notify(16,'正在加载结构约束模型')
        tile=comfy.controlnet.load_controlnet(str(weights/'xinsir_tile_sdxl_1.0.safetensors'),model)
        if tile is None:raise RuntimeError("invalid controlnet")
    delta=np.zeros((H,W,3),np.float32)
    total=np.zeros((H,W,1),np.float32)
    for index,(x,y) in enumerate(windows):
        piece=src[y:y+1024,x:x+1024]
        ph,pw=piece.shape[:2]
        pixels=torch.from_numpy(piece.copy()).float().unsqueeze(0)/255.
        latent=vae.encode(pixels)
        noise=comfy.sample.prepare_noise(latent,seed+index)
        positive,negative=pos,neg
        if tile is not None:
            cn=tile.copy().set_cond_hint(pixels.movedim(-1,1),.58,(0.,1.),vae=vae)
            def apply(c):return [[a,dict(b,control=cn,control_apply_to_uncond=False)] for a,b in c]
            positive,negative=apply(pos),apply(neg)
        def progress(i,clean,noisy,steps):
            notify(20+72*(index+(i+1)/steps)/len(windows),f'精修第 {index+1}/{len(windows)} 个区域 · {i+1}/{steps} 步')
        output=comfy.sample.sample(model,noise,18,4.2,'dpmpp_2m','normal',positive,negative,latent,
                                   denoise=denoise,callback=progress,disable_pbar=True,seed=seed+index)
        result=vae.decode(output)[0].float().cpu().numpy()*255.
        if not np.isfinite(result).all() or result.max()<1:raise RuntimeError('VAE output invalid')
        def fade(n,first,last):
            v=np.ones(n,np.float32);r=min(n//2,192)
            ramp=np.sin(np.linspace(.001,np.pi/2,r,dtype=np.float32))**2
            if not first:v[:r]=ramp
            if not last:v[-r:]=ramp[::-1]
            return v
        window=np.outer(fade(ph,y==0,y+ph==H),fade(pw,x==0,x+pw==W))[:,:,None]
        delta[y:y+ph,x:x+pw]+=(result-piece)*window
        total[y:y+ph,x:x+pw]+=window
    notify(94,'正在合成原尺寸照片')
    delta/=np.maximum(total,1e-8)
    # Suppress slow changes to lighting and hue from the VAE round trip.
    delta-=cv2.GaussianBlur(delta,(0,0),7)*.86
    delta=np.clip(delta,-46,46)*blend
    canvas=np.array(original.convert('RGB'))
    alpha=np.asarray(mask)
    for k in range(3):
        diff=cv2.resize(delta[:,:,k],(w,h),interpolation=cv2.INTER_CUBIC)
        canvas[:,:,k]=np.clip(np.rint(canvas[:,:,k]+diff*(alpha.astype('float32')/255.)),0,255)
    final=Image.fromarray(canvas)
    if 'A' in original.getbands():final.putalpha(original.getchannel('A'))
    if style!='original' or info.get('aperture') or info.get('flash'):
        from lenskit.optics import render
        final=render(final,info,lambda p,msg:notify(94+p*.045,msg))
    final.save(job/'result.png',compress_level=3)
    print('PERF',torch.cuda.get_device_name(),torch.cuda.max_memory_allocated()//1048576,'MiB',W,H,len(windows),flush=True)
    notify(99,'正在保存成品')
if __name__=='__main__':
    job=Path(sys.argv[1]).resolve()
    sys.argv=sys.argv[:1]
    if json.loads((job/'job.json').read_text('utf8')).get('opticsOnly'):
        process(job)
    else:
        import torch
        with torch.inference_mode():process(job)

