"""复核 A25 视频、配乐、字幕、双窗帧与协议回读。只读交付物，校验结果写入项目核验目录。"""
from pathlib import Path
import bisect,csv,datetime,hashlib,json,os,re,subprocess,sys
root=Path(__file__).resolve().parents[1]
os.chdir(root)
assert not sys.flags.optimize
for k in ['TMP','TEMP','TMPDIR']:os.environ[k]=str(root/'临时')
src=root/'output/playwright/双窗'; rec=root/'运行记录/1218/A25'
out=root/'实测/终版'
out.mkdir(parents=True,exist_ok=True)
movie=root/'成片/四季同行-2.1.0-本机整合版-双人实录.mp4'
def read(path):return json.loads(path.read_text(encoding='utf-8-sig'))
def digest(path):
 with path.open('rb') as fp:return hashlib.file_digest(fp,'sha256').hexdigest()
def run(cmd):
 r=subprocess.run(cmd,capture_output=True)
 if r.returncode:
  print('工具退出',cmd[0],r.returncode,r.stderr.decode('utf-8','replace')[-1200:])
  r.check_returncode()
 return r
def verify():
 provenance=read(src/'实测.json')
 align=read(rec/'对时.json')
 game=root/'演示版'
 filelist=''.join(f'{digest(p)}  {p.relative_to(game).as_posix()}\n' for p in sorted(game.rglob('*')) if p.is_file())
 assert filelist.count('\n')==169 and filelist.encode('utf-8')==(rec/'演示版SHA256.txt').read_bytes()
 assert hashlib.sha256(filelist.encode('utf-8')).hexdigest()==provenance['sha256']
 assert read(game/'source/app/package.json')['version']=='2.1.0'
 assert (src/'实测.json').exists()
 for tr in align['tracks']:
  t=tr['id']; index=src/(t+'.json')
  assert digest(src/(t+'.mjpg'))==tr['sha256']
  assert digest(index)==tr['index_sha256']
  assert len(read(index))==tr['raw'] and tr['used']>2200
 e={s['name']:s for s in provenance['events']}
 assert e['ready']['sameRoom'] and e['camp']['players']==2 and not e['camp']['director'] and e['camp']['bots']==0
 assert all('花影回廊' in label for label in e['corridor']['labels']) and len(e['corridor']['labels'])==2
 assert e['armed']['tradePause'] and '向阳灵杖' in e['armed']['weapon']
 assert e['resume']['clocks']==['00:23']*2 and e['end']['clocks']==['00:24']*2
 assert e['result']['final']==[['00:26',102,'0 / 8']]*2 and e['result']['settlement']=='abandoned'
 for s in provenance['players']:
  assert not s['errors'] and s['counts']['choose']==2 and s['counts']['input']>90 and s['counts']['ability']>0
  assert not any('director' in t.lower() for t in s['counts'])
 inputs=read(src/'动作.json')
 assert {x[1] for x in inputs if x[2]=='click'}=={'A','B'}
 assert {x[1] for x in inputs if x[2]=='press' and x[3]=='q'}=={'A','B'}
 print('PASS 两个普通玩家、标准局、技能协作、两次选卡、暂停后恢复、主动结束及双端结算',flush=True)
 sha=digest(movie)
 assert sha=='9e6689c796e1d1eae76426f87b9d529282b209586dc6804ba0ab3396acceea68'
 result=json.loads(run(['ffprobe','-v','error','-show_entries','format=duration,size:stream=codec_name,codec_type,avg_frame_rate,width,height,pix_fmt,duration,nb_frames,sample_rate,channels','-of','json',movie]).stdout)
 video,audio=result['streams']
 assert int(video['nb_frames'])==align['frames']==2369 and video['avg_frame_rate']=='30/1'
 assert (video['codec_name'],video['width'],video['height'],video['pix_fmt'])==('h264',1920,1080,'yuv420p')
 assert audio['codec_name']=='aac' and audio['sample_rate']=='48000' and audio['channels']==2
 assert abs(float(video['duration'])-float(audio['duration']))<.01
 with movie.open('rb') as f:first=f.read(1024*1024)
 assert b'moov' in first and first.find(b'moov')<first.find(b'mdat')
 srt=movie.parent/'字幕源'/movie.with_suffix('.srt').name
 parts=srt.read_text(encoding='utf-8-sig').strip().split('\n\n')
 def ms(s):
  h,m,t,r=map(int,re.split('[:,]',s));return (h*3600+m*60+t)*1000+r
 pos=0
 for n,row in enumerate(parts,1):
  num,interval,line=row.splitlines()
  start,end=map(ms,interval.split(' --> '))
  assert int(num)==n and start==pos and end-start>1600 and re.search('[一-龥]',line)
  pos=end
 assert len(parts)==24 and abs(pos-1000*float(video['duration']))<=1
 assert not movie.with_suffix('.srt').exists()
 print('PASS 视频、音频、24 条字幕时码、快速起播头、文件摘要',flush=True)
 # Full A/V decode, independent thumbnail extraction and central combat-region frame hashes.
 seconds=[1.6,5.84,8.6,12.97,16.97,19.97,22.17,24.5,26.3,28.97,31.25,33.8,36.3,39.73,41.4,43.9,46.3,49.87,55.53,59.27,64.73,68.4,72.9,75.4]
 where="select='"+'+'.join(f'eq(n,{round(t*30)})' for t in seconds)+"'"
 cmd=['ffmpeg','-nostdin','-hide_banner','-loglevel','info','-y','-nostats','-xerror','-threads','6','-i',movie,
     '-map','0:v:0','-map','0:a:0','-af','ebur128=peak=true:framelog=verbose','-f','null','-',
     '-map','0:v:0','-vf',where,'-q:v','2','-threads','3','-fps_mode','vfr',out/'%02d.jpg',
     '-map','0:v:0','-vf','trim=start=35:end=63,crop=1380:484:270:278,scale=160:64,format=gray','-threads','2','-fps_mode','vfr','-f','framemd5',out/'战斗中央区域.framemd5']
 p=run(cmd)
 text=p.stderr.decode('utf-8','replace').replace('\r','')
 lines=[l for l in text.splitlines() if l.strip().startswith(('frame=','I:','Peak:'))]
 assert re.search(r'frame=\s*2369\b',text),lines
 summary=text.split('Summary:')[-1]
 level=float(re.search(r'I:\s+(-?[\d.]+)\s+LUFS',summary).group(1))
 peak=float(re.search(r'Peak:\s+(-?[\d.]+)\s+dBFS',summary).group(1))
 assert -25<level<-13 and -20<peak<0
 (out/'全长解码.log').write_text(text,encoding='utf-8')
 vals=[row.split(',')[-1].strip() for row in (out/'战斗中央区域.framemd5').read_text().splitlines() if row and not row.startswith('#')]
 assert len(vals)==840 and len(set(vals))>675
 print('PASS 全长解码',len(set(vals)),'个不同的战斗画面采样 /',len(vals),'帧，音量',level,peak,flush=True)
 assert all((out/f'{i:02d}.jpg').stat().st_size>8000 for i in range(1,25))
 run(['ffmpeg','-hide_banner','-loglevel','error','-y','-i',out/'%02d.jpg','-vf','scale=488:274,tile=4x6:padding=4','-frames:v','1','-q:v','2',out/'抽看.jpg'])
 (out/'采样时刻.txt').write_text('\n'.join(f'{i:02d}.jpg  {round(s*30)/30:.3f}s' for i,s in enumerate(seconds,1)),encoding='utf-8')
 log={'视频':movie.name,'sha256':sha,'全长解码退出码':p.returncode,'字幕条数':len(parts),'抽帧数':len(seconds),'音量LUFS':level,'真峰值dBTP':peak,'战斗区间秒':[35,63],'中心裁切后散列采样总帧数':len(vals),'中心裁切后散列不同帧数':len(set(vals)),'双端实测复核':True,'双路原片摘要一致':True,'演示版逐文件校验':169,'媒体信息':result}
 path=rec/'成片核验.json'
 path.with_suffix('.stage').write_text(json.dumps(log,ensure_ascii=False,indent=2),encoding='utf-8')
 path.with_suffix('.stage').replace(path)
 print('PASS',path)
if __name__=='__main__':verify()
