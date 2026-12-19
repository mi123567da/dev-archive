"""Offline 60 Hz Godot take -> unaltered full-frame MP4 + motion checks + full decode."""
from pathlib import Path
import sys, os, csv, json, hashlib, math, subprocess as sp, shutil, itertools, fractions
from collections import OrderedDict
work=Path(sys.argv[1]).resolve(strict=True)
os.chdir(work)
def write(path,raw):
    Path(path).write_text(raw,encoding="utf-8")
def dump(path,obj):
    write(path,json.dumps(obj,ensure_ascii=False,indent=2)+"\n")
def load(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))
def rows(path):
    with open(path,encoding="utf-8",newline="") as fh:return list(csv.DictReader(fh))
def check(ok,msg):
    if not ok:raise RuntimeError(msg)
def sha(path):
    with open(path,'rb') as fh:return hashlib.file_digest(fh,'sha256').hexdigest()
def f(r):return int(r['f'])
def val(r,k):return float(r[k])
def tr(r,k):return r[k]=='true'
def delta(a,b,k):return val(b,k)-val(a,k)
def bytag(tag,shot=None):
    found=[r for r in R if r["tag"]==tag and (not shot or shot==r["shot"])]
    check(found,"Missing action "+tag)
    return found
def run(args):
    print(sp.list2cmdline(args),flush=True)
    return sp.run(args,stdin=sp.DEVNULL,stdout=sp.PIPE,stderr=sp.PIPE,encoding="utf-8",
                  errors="replace",timeout=1300,creationflags=getattr(sp,'CREATE_NO_WINDOW',0))
R=rows("trace.csv")
events=rows("events.csv")
evidence=load("evidence.json")
log=Path("engine.log").read_text(encoding="utf-8")
n=len(R)
check(evidence['exit']==0 and evidence['sha256']==evidence['sha256_after'] and 
      "TRACE_DONE frames="+str(n)+" arrows=4 bad=false" in log and "ERROR:" not in log,"engine trace failed")
check(1440<=n<=1800 and list(map(f,R))==list(range(n)),"frame count/index")
paths=sorted(Path("frames").glob("*.jpg"))
dry="--dry" in evidence["cmd"]
probe="--probe" in evidence["cmd"]
if not dry and not probe:check(len(paths)==n and all(p.stem==f"{i:05d}" and p.stat().st_size>0 for i,p in enumerate(paths)),"capture missing")
shots={k:list(rows) for k,rows in itertools.groupby(R,lambda r:r['shot'])}
check(list(shots)==['trail','altar','bow','cliff','low','lotus'] and sum(map(len,shots.values()))==n,"cut count")
titles=['山脚按 C 缓步，松 C 起跑，再按 C 收步','东峰背斧缓步上坡，起跑停步，跃过射坛','主峰满弓与短按对照，换角度连放两箭','山脚西侧两次下穿，贴壁松方向蹬出，向右离墙','沿山道跑上阶，低行贴坡，松 Shift 起跑','从莲灯古道入口挥剑接绳，追第二环，折返落地']
cuts=[]
for (k,rr),title in zip(shots.items(),titles):
    check(all(delta(a,b,"tick")==1 and delta(a,b,"draw")==1 for a,b in zip(rr,rr[1:])), k+" skipped simulation frame")
    check(all(70<val(r,'cx')<1210 and 95<val(r,'cy')<680 and int(r["rescues"])==0 for r in rr),k+" subject off frame or recovered")
    max_step=max(math.hypot(delta(a,b,'x'),delta(a,b,'y')) for a,b in zip(rr,rr[1:]))
    check(max_step<25.5,k+" unexpected discontinuity")
    cuts.append(dict(shot=k,title=title,start=f(rr[0]),stop=f(rr[-1])+1,frames=len(rr),max_step=round(max_step,3),
                     tick_first=int(rr[0]['tick']),tick_last=int(rr[-1]['tick'])))
def anyinput(shot,name,on):
    return [e for e in events if e["input"]==name and e["shot"]==shot and tr(e,"down")==on]
def riseandfall(name):
    rr=shots[name]
    i0=int(anyinput(name,"Shift",True)[0]["frame"])
    i1=int(anyinput(name,"Shift",False)[0]["frame"])
    rmove=[r for r in rr if r["paint"]=="crawl" and val(r,"axis")>0.9]
    check(len(rmove)>75 and all(tr(r,"ground") and tr(r,"shift") and val(r,"stoop")>.99 for r in rmove),name+" lost floor")
    check(R[i0]["paint"]=="stoop" and R[i1]["paint"]=="stoop" and val(R[i0+9],"stoop")>=.99 and val(R[i1+8],"stoop")<.01, name+" crouch transition")
    deg=[abs(math.degrees(val(r,"rotation"))) for r in rmove]
    return dict(down=i0,up=i1,moving_ticks=len(rmove),climb_y=round(-delta(rmove[0],rmove[-1],"y"),2),
                angle_range=[round(min(deg),2),round(max(deg),2)])
walk=[]
for tag,kind,gear in [('soft','stride',False),('stride_out','sprint',False),('soft_again','stride',False),('axe_climb','stride',True),('axe_run','sprint',True)]:
    rr=bytag(tag)
    slow=kind=='stride'
    check(all(tr(t,'ground') and tr(t,'slow')==slow and t['look']=='1' and t['paint']==kind and 
              t['texture'].endswith('/'+kind+'_'+t['frame']+'.png') and val(t,'vx')==(84 if slow else 390) and
              int(t['grip'])==(3 if gear else 0) and tr(t,'back')==gear for t in rr),tag+' gait, axe or contact')
    cells=len({o['frame'] for o in rr})
    check(cells>=(26 if tag=='soft_again' else (33 if slow else 16)) and -delta(rr[0],rr[-1],'y')>16,tag+' missing poses or slope')
    walk.append(dict(action=tag,first=f(rr[0]),frames=len(rr),clip=kind,cells=cells,axe_on_back=gear,
                     distance_x=round(delta(rr[0],rr[-1],'x'),2),rise=round(-delta(rr[0],rr[-1],'y'),2)))
check(all(t['paint']=='rest' and not tr(t,'back') and int(t['grip'])==3 for t in bytag('altar_hold')),'axe at rest')
check(all(tr(t,'ground') for t in R[:480]) and sum(t['paint']=='stride' for t in R[:480])==316 and sum(t['paint']=='sprint' for t in R[:480])==142,'opening eight seconds')
check(all(t['page']==('lotus' if t['shot']=='lotus' else 'game') and (t['shot']=='lotus' or abs(val(t,'zoom')-1920*1.2/1164)<.01) for t in R),'gameplay or zoom')
check(sum(e['input']=='Enter' and tr(e,'down') for e in events)==6 and len(anyinput('lotus_prep','L',True))==1,'menu input')
check(len(anyinput('cliff','Space',True))==3 and len(anyinput('cliff','S',True))==2,'drop and neutral kick')
crawl=riseandfall("low")
check(crawl["angle_range"][1]>30 and crawl["climb_y"]>95 and all(tr(t,'ground') for t in shots['low']),"slope or low contact")
launch=bytag("launch")[0]
land=next(r for r in shots['altar'] if f(r)>f(launch) and tr(r,"ground"))
check(not tr(launch,"ground") and val(launch,"vy")<0 and delta(launch,land,"x")>100 and tr(shots['altar'][-1],"ground"),"jump landing")
wall=bytag("on_wall")
push=bytag("push")[0]
turn=next(r for r in bytag("turn") if r["paint"]=="flight")
check(all(r["wall"]=="-1" and r["look"]=="-1" and r["paint"]=="wall" for r in wall) and 
      all(val(r,'axis')==0 for r in bytag('turn')+bytag('push')) and val(push,"lock")>0 and
      val(push,'vx')>0 and val(push,"vy")<0 and turn["look"]=="1" and val(turn,"vx")>0,"neutral wall kick")
check(all(r['look']=="1" for r in shots["cliff"] if f(r)>=f(turn)),"direction flicker")
start=anyinput("bow","RMB",True)
end=anyinput("bow","RMB",False)
check(len(start)==len(end)==4 and start[0]["x"]==start[1]["x"] and start[0]["y"]==start[1]["y"],"mouse aim")
ballistic=[]
for i,(a,b) in enumerate(zip(start,end)):
    l,r=int(a["frame"]),int(b["frame"])
    check(r-l==[60,5,30,12][i] and all(tr(o,"drawing") for o in R[l:r]),"RMB charge")
    p=R[r]
    check(tr(p,"bullet") and int(p["shots"])==i+1 and abs(val(p,"q")-(r-l)/60)<.002,"arrow release")
    data=dict(start=l,release=r,held=r-l,aim_xy=[round(val(a,k),3) for k in ("x","y")],
              gravity=round(val(p,"g"),4),charge=round(val(p,"q"),5),initial_v=[round(val(p,k),3) for k in ("bvx","bvy")])
    if i<2:
        # Compare at the same horizontal distance, never interpolate movie images.
        d=390.
        q=next(o for o in R[r:r+40] if tr(o,"bullet") and delta(p,o,"bx")>=d)
        prev=R[f(q)-1]
        y=delta(p,prev,'by')+delta(prev,q,'by')*(d-delta(p,prev,'bx'))/delta(prev,q,'bx')
        data.update(dx=d,dy=round(y,3),drop_from_tangent=round(y-d*val(p,"bvy")/val(p,"bvx"),3),
                    sample_frames=[f(prev),f(q)])
    ballistic.append(data)
check(abs(ballistic[0]["drop_from_tangent"])<3 and ballistic[1]["drop_from_tangent"]>50 and ballistic[1]['dy']>35 and 
      ballistic[2]['initial_v'][1]<-600 and ballistic[3]['start']-ballistic[2]['release']==9 and ballistic[3]['initial_v'][1]<-200,"projectile paths")
lot=shots["lotus"]
tethers=[]
for idx in [0,1]:
    rows_=[r for r in lot if int(r["ring"])==idx]
    check(len(rows_)>=6 and rows_[0]["event"]=="pull" and R[f(rows_[-1])+1]["event"]=="cast","ring "+str(idx))
    check(all(r["paint"]=='line' and "/line_" in r["texture"] for r in rows_),"rope texture")
    tethers.append(dict(ring=idx,pull=f(rows_[0]),cast=f(rows_[-1])+1))
k0=int(anyinput("lotus","K",True)[0]["frame"])
e0=tethers[0]["pull"]
end0=next(f(r) for r in lot if f(r)>e0 and tr(r,"ground"))
check(e0-k0==5 and all(r["paint"]=="sword" for r in R[k0:e0]) and tr(R[e0],"arc") and 
      all(r["paint"] in ("line","flight") and "sword" not in r["texture"].lower() and "axe" not in r["texture"].lower()
       for r in R[e0:end0]) and tr(lot[-1],"ground") and lot[-1]["paint"]=="rest","sword to rope")
digest=hashlib.sha256()
for p in paths:digest.update(bytes.fromhex(sha(p)))
result=dict(pack=evidence['pack'],input_type=evidence["mode"],input_sha256=evidence['sha256'],script_sha256=evidence['trace_sha256'],
            raw_frame_hash_chain=digest.hexdigest() if paths else None,frames=n,fps=60,duration_s=round(n/60,6),cuts=cuts,low=crawl,walk=walk,run_mode="dry" if dry else ("probe" if probe else "capture"),
            forward_jump=[f(launch),f(land)],wall=dict(contact=f(wall[0]),kick=f(push),right=f(turn)),arrows=ballistic,
            sword=k0,land_after_rope=end0,tethers=tethers)
dump("motion.json",result)
lines=["# 六镜动作索引","","帧号从 0 开始，时间按 60 fps 换算。"+("本次为无图排练。" if dry else ("本次仅采少量校验帧。" if probe else "所有镜头保留游戏原生界面。"))+"","","| 时间（秒） | 帧号（含末帧） | 动作 |","|---|---|---|"]
for c in cuts:lines.append(f"| {c['start']/60:.3f}–{c['stop']/60:.3f} | {c['start']}–{c['stop']-1} | {c['title']} |")
lines+=["",f"- 前八秒中，C 缓步 316 帧，跑步 142 帧，余下 22 帧起步或停稳。背斧上坡从第 {walk[3]['first']} 帧开始，随后跑至台心。",f"- 射坛起跳在第 {f(launch)} 帧，右岸第 {f(land)} 帧接地。",f"- 第 {f(push)} 帧松开 A 按空格，第 {f(turn)} 帧转向右。此时尚未按 D。",f"- 第 {crawl['down']} 帧按下 Shift，第 {crawl['up']} 帧松开，完整低行 {crawl['moving_ticks']} 帧。",f"- 第 {k0} 帧开始挥剑，第 {e0} 帧牵第一环，第 {end0} 帧落地，第 {tethers[1]['pull']} 帧牵第二环。",""]
for i,d in enumerate(ballistic):
    detail=(f"向右行进 390 个世界单位时，相对初始射线下坠 {d['drop_from_tangent']} 个世界单位。" if i<2 else ("第三箭向右上方仰射。" if i==2 else "上一箭离弦 9 帧后重新按下右键。"))
    lines.append(f"- 第 {d['start']} 帧按右键，第 {d['release']} 帧放箭，蓄力 {d['held']}/60 秒。"+detail)
write("动作索引.md","\n".join(lines)+"\n")
if dry or probe:
    check(not paths if dry else 0<len(paths)<n,"expected dry or sparse frames")
    print("MOTION_VERIFIED",n,result['duration_s'],result['run_mode'])
    sys.exit(0)
ffmpeg=shutil.which('ffmpeg')
ffprobe=shutil.which('ffprobe')
check(ffmpeg and ffprobe,"missing ffmpeg.exe / ffprobe.exe")
output="动作实拍.mp4"
common=[ffmpeg,"-nostdin","-hide_banner","-loglevel","error","-xerror"]
encode=common+["-n","-framerate","60","-start_number","0","-i","frames/%05d.jpg","-map","0:v:0","-an","-sn","-dn",
    "-vf","scale=in_range=full:out_range=tv:in_color_matrix=bt601:out_color_matrix=bt709,format=yuv420p",
    "-colorspace","bt709","-color_primaries","bt709","-color_trc","bt709","-fps_mode","passthrough",
    "-c:v","libx264","-threads","6","-crf","15","-preset","fast","-movflags","+faststart",output]
def stage(label,args):
    result=run(args)
    dump(label+".json",dict(cmd=args,exit=result.returncode,stdout=result.stdout,stderr=result.stderr))
    check(result.returncode==0 and not result.stderr.strip(),label+" failed: "+result.stderr[:550])
    return result.stdout
if "--check-existing" not in sys.argv:stage("encode",encode)
info=json.loads(stage("probe",[ffprobe,"-v","error","-show_streams","-show_format","-count_frames","-of","json",output]))
dump("ffprobe.json",info)
check(len(info["streams"])==1,"unexpected additional tracks")
v=info["streams"][0]
check(v["codec_type"]=="video" and v["codec_name"]=="h264" and v["pix_fmt"]=="yuv420p" and
    (v["width"],v["height"])==(1280,720) and fractions.Fraction(v["avg_frame_rate"])==60 and 
    int(v["nb_read_frames"])==n and int(v['nb_frames'])==n and abs(float(v["duration"])-n/60)<.001,"wrong video format")
decode=stage("decode",common+["-progress","pipe:1","-nostats","-i",output,"-map","0:v:0","-f","null","NUL"])
last=dict(line.split("=",1) for line in decode.splitlines() if "=" in line)
check(int(last["frame"])==n and last["progress"]=="end" and int(last["dup_frames"])==int(last["drop_frames"])==0,"incomplete full decode")
# Inspect representative frames decoded from the encoded file, separate from the movie.
picks=sorted(set([0,7,54,101,130,131,167,213,214,261,289,323,416,417,444,476,f(launch)+21,f(land),f(bytag("creep")[70]),f(bytag("rise")[4]),f(wall[-1]),f(push),f(turn),f(turn)+5,
    ballistic[0]["release"]-1,ballistic[0]["release"]+10,ballistic[1]["release"]-1,ballistic[1]["release"]+24,
    ballistic[1]["release"]+29,ballistic[2]["release"]-1,ballistic[3]["start"],ballistic[3]["release"]+5,k0+3,e0,e0+6,tethers[0]["cast"]+4,tethers[1]["pull"]+5,
    tethers[1]["cast"]+14,n-1]+[x["start"] for x in cuts]+[b["release"]+j for b in ballistic for j in (-1,0,1,5,10,16)]+[n for b in ballistic[:2] for n in b["sample_frames"]]+[f(launch)+13,f(launch)+32,f(bytag("creep")[105]),f(bytag("climb")[30]),end0]))
folder=Path("decoded")
folder.mkdir(exist_ok=True)
expr="select="+"+".join(f"eq(n\\,{i})" for i in picks)
stage("sample",common+["-y","-i",output,"-vf",expr,"-fps_mode","passthrough","-frame_pts","1","-enc_time_base","1:60","decoded/%05d.png"])
check(all((folder/f"{i:05d}.png").exists() for i in picks),"sample extraction failed")
report=dict(file=output,sha256=sha(output),pack_sha256=evidence['sha256'],trace_sha256=evidence['trace_sha256'],
    verification_sha256=sha(Path(__file__).resolve()),size_bytes=Path(output).stat().st_size,codec=v["codec_name"],resolution=[v["width"],v["height"]],
    fps=v["avg_frame_rate"],tracks=len(info['streams']),audio_tracks=0,subtitle_tracks=0,duration=v["duration"],
    physics_frames=n,raw_frames=len(paths),probe_frames=int(v["nb_read_frames"]),decode_frames=int(last["frame"]),
    duplicates=int(last["dup_frames"]),dropped=int(last["drop_frames"]),decoded_samples=picks,checks="passed")
dump("验收.json",report)
print("MOVIE_VERIFIED",n,report["duration"],report["sha256"],flush=True)
