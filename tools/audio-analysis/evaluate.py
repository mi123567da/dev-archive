from pathlib import Path
import numpy as np, json, scipy.signal as ss, soundfile as sf
bench=Path(__file__).resolve().parent
raw,rate=sf.read(next(Path("logs").glob("*233944_312656_原声.wav")))
def stats(y):
    x=ss.resample_poly(y,1,3)
    frames=np.lib.stride_tricks.sliding_window_view(x,800)[::320]
    energy=10*np.log10(np.mean(frames**2,axis=1)+1e-12)
    spec=np.abs(np.fft.rfft(frames*np.hanning(800),1600))**2
    ac=np.fft.irfft(spec)[:,:255]
    ac/=np.maximum(1.e-12,ac[:,:1])
    ii=ac[:,40:245].argmax(1)+40
    voiced=(ac[np.arange(len(ii)),ii]>.48)&(energy>max(-55,np.percentile(energy,95)-29))
    return energy,16000/ii,voiced,spec
e0,f0,v0,_=stats(raw)
result={}
print("source f0 Hz (10/50/90)",np.round(np.percentile(f0[v0],[10,50,90])))
for p in sorted(bench.glob('*.ms')):
    name=p.stem
    cfg=json.loads(p.with_suffix('.json').read_text('utf-8'))
    x,s=sf.read(p.with_suffix('.wav'))
    assert s==48000 and np.isfinite(x).all()
    ts=np.loadtxt(p)[5:]
    e,_,_,_=stats(x)
    n=len(e0)
    lag=max(range(0,18),key=lambda i:np.corrcoef(np.clip(e[i:i+n],-60,0),np.clip(e0,-70,0))[0,1])
    e,f,v,spec=stats(x[960*lag:960*lag+len(raw)])
    paired=v&v0
    diff=12*np.log2(f[paired]/f0[paired])-cfg['pitch']
    soft=(e0<-46)&v0
    weak=(np.arange(n)>=800)&(np.arange(n)<1000)&v0
    def fraction(m): return round(100*v[m].mean(),1)
    z=spec[v].sum(axis=0)
    bms=round(1000*cfg['block_time'])
    row=dict(hz=np.round(np.percentile(f[v],[10,50,90])).tolist(),clipping=int((np.abs(x)>=.94999).sum()),peak_db=round(20*np.log10(np.max(np.abs(x))),2),aligned_ms=20*lag,voiced_match=fraction(v0),quiet_match=fraction(soft),weak16to20=fraction(weak),pitch_error_median=round(np.median(abs(diff)),2),pitch_gt3=round(100*np.mean(abs(diff)>3),1),bands_db=np.round([10*np.log10(z[a:b].sum()/z.sum()) for a,b in [(8,30),(30,80),(80,200),(200,450),(450,790)]],1).tolist(),cpu_ms=np.round(np.percentile(ts,[50,95,99,100]),1).tolist(),overruns=int((ts>bms).sum()),display_ms=round(4*bms+cfg['crossfade_length']*1000+11.5))
    result[name]=row
    print(name,row)
(bench/'metrics.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf-8')