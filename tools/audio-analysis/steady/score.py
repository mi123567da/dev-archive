from pathlib import Path
import parselmouth as pm
import numpy as np, soundfile as sf
import scipy.ndimage as nd, sys, json
p=Path(__file__).resolve().parent
def env(x,n=480):
    return 10*np.log10(1e-12+np.mean(x[:len(x)//n*n].reshape(-1,n)**2,axis=1))
def pitch(x,src):
    snd=pm.Sound(x,sampling_frequency=48000)
    v=snd.to_pitch_ac(time_step=.01,pitch_floor=66 if src else 112,pitch_ceiling=405 if src else 700,voicing_threshold=.51)
    f=np.zeros(len(x)//480)
    f[np.rint((v.xs()-.005)*100).astype(int)]=v.selected_array['frequency']
    return f
def score(name):
    song=name.endswith('_m')
    tag='232337' if song else '231923'
    x=sf.read(next(Path('logs').glob('*'+tag+'*原声.wav')))[0]
    y=sf.read(p/(name+'.wav'))[0] if not name.startswith('old') else sf.read(next(Path('logs').glob('*'+tag+'*变声.wav')))[0]
    a=env(x,240)
    b=env(y,240)
    lag=int(np.argmax([np.corrcoef(np.clip(a,-60,-15),np.clip(b[k:k+len(a)],-60,-15))[0,1] for k in range(32)]))
    y=y[lag*240:lag*240+len(x)]
    a,b=env(x),env(y)
    f,g=pitch(x,True),pitch(y,False)
    stable=(f>0)&(a>-47)
    both=stable&(g>0)
    err=np.zeros_like(f)
    err[both]=12*np.log2(g[both]/f[both]/2)
    away=(np.abs(err)>2)&both
    quiet=(a<-53)&(nd.maximum_filter1d(a,7)<-49)
    near=(nd.maximum_filter1d(a,41,origin=20)>-40)&quiet
    trailing=(g>0)&near&(b>-61)
    cont=both[1:]&both[:-1]
    abnormal=(np.abs(np.diff(err))>1.5)&cont
    ret=dict(item=name,lag=lag*5,raw=int(stable.sum()),detected=int(both.sum()),hz=round(np.median(g[both]),1),med=round(np.median(np.abs(err[both])),3),p90=round(np.percentile(np.abs(err[both]),90),3),over2=int(away.sum()),jumps=int(abnormal.sum()),tailFrames=int(near.sum()),tail90=round(float(np.percentile(b[near],90)),2) if near.any() else None,tonalTail=int(trailing.sum()),uvVoiced=int(((f==0)&(g>0)&(b>-48)).sum()),peak=round(abs(y).max(),3))
    print(ret,flush=True)
    if (p/(name+'.pitch.npy')).exists():
        t=np.load(p/(name+'.pitch.npy'))[:,:,-12:-6].transpose(1,0,2).reshape(2,-1)
        print('pitch fill 10ms frames',np.sum((t[0]==0)&(t[1]>0)),'of',np.sum(t[0]==0), 'voiced',np.sum(t[0]>0),'jump',sum((abs(np.diff(np.log2(t[1]+1e-6)))>3/12)&(t[1,1:]>0)&(t[1,:-1]>0)))
    if (p/(name+'.ms')).exists():
        ms=np.loadtxt(p/(name+'.ms'))[5:]
        ret.update(p95ms=round(float(np.percentile(ms,95)),2),late=int((ms>=60).sum()))
    (p/(name+'.score.json')).write_text(json.dumps(ret,indent=2))
    np.savez(p/(name+'.frames.npz'),a=a,b=b,f=f,g=g,err=err,near=near)
for name in sys.argv[1:]:score(name)