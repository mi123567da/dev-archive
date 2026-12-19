from pathlib import Path
import numpy as np, soundfile as sf, sys
from tail import SpeechTail
p=Path(__file__).resolve().parent
def try_tail(name):
    tag='232337' if name.endswith('_m') else '231923'
    x=sf.read(next(Path('logs').glob('*'+tag+'*原声.wav')),dtype='float32')[0]
    y=sf.read(p/(name+'.wav'),dtype='float32')[0]
    x=np.pad(x,(0,len(y)-len(x)))
    n=2880
    data=np.load(p/(name+'.frames.npz'))
    voiced=data['f']>0
    raw=data['a']
    near=data['near']
    for depth in (6,8,10):
        proc=SpeechTail(480,1920)
        z=np.concatenate([proc.process(x[i:i+n],y[i:i+n],-52,depth) for i in range(0,len(y),n)])
        def db(sig):
            return 10*np.log10(1e-12+np.mean(sig[2160:2160+len(raw)*480].reshape(-1,480)**2,axis=1))
        change=db(z)-db(y)
        print(name,depth,'dB reduction during pauses 10/50/90',np.round(np.percentile(change[near],[10,50,90]),2),'voiced >1dB',sum(voiced&(change<-1)), 'voiced >-47 drop>1dB',sum(voiced&(raw>-47)&(change<-1)), 'weak impact',np.round(np.mean(change[(raw>-52)&(raw<=-47)]),3))
        assert not np.any(abs(z)>abs(y)+1e-6) and np.isfinite(z).all()
        proc=SpeechTail(480,1920)
        n2=len(x)//480*480
        np.testing.assert_allclose(proc.process(x[:n2],y[:n2],-52,depth),z[:n2],atol=1e-6)
for name in sys.argv[1:]:try_tail(name)