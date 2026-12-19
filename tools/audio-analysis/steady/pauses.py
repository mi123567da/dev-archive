import numpy as np,sys
from pathlib import Path
p=Path(__file__).resolve().parent
for name in sys.argv[1:]:
 data=np.load(p/(name+'.frames.npz'))
 a,b,f,g=[data[k] for k in ('a','b','f','g')]
 quiet=a<-52
 ii=np.flatnonzero(np.diff(np.r_[False,quiet,False])).reshape(-1,2)
 ss=[(i,j) for i,j in ii if i>15 and j-i>=11 and max(a[i-15:i])>-39]
 print(name,'n',len(ss),'active db',np.round(np.median(b[f>0]),1),'quiet dB [10,25,50,75,90]',np.round(np.percentile(a,[10,25,50,75,90]),2))
 print('tail quantiles 0-30,30-60,60-90,90-110ms', np.round(np.percentile([[np.mean(b[i+k:i+k+3]) for i,j in ss] for k in [0,3,6,9]],[50,85],axis=1),1))
 if name=='base':
    print([(round(i/100,2),j-i,round(np.mean(a[i:i+8])),np.round(b[i:i+12:2]).astype(int).tolist()) for i,j in ss][:12])
 idx=np.flatnonzero(abs(data['err'])>2)
 print('pitch',[(round(i/100,2),round(f[i]),round(g[i]),round(a[i])) for i in idx][:14])