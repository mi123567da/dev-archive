"""Build the offline review from real Godot samples. No raster assets are written."""
import csv,json,hashlib,base64,statistics,collections,re
from pathlib import Path
from PIL import Image
import numpy as np
root=Path(__file__).resolve().parent.parent
game=root/'隔离工程'
out=root/'运行记录/1218-08/P22'
def read(p):return json.loads(p.read_text(encoding='utf-8-sig'))
def rows(name,header,lines):
    with (out/name).open('w',encoding='utf-8-sig',newline='') as f:
        w=csv.writer(f)
        w.writerow(header.split(','))
        w.writerows(lines)
def load(name):
    with (out/name).open(encoding='utf-8-sig') as f:
        return list(csv.DictReader(f))
def label(v):return ' '.join(str(int(x)) for x in v)
def missing(trace):
    # Match ordered occurrences, never just set membership, across two loops.
    expect=trace['expected']; missed=[]; index=0
    for t,tag,key,f in trace['seq']:
        if f not in expect[index:]: raise AssertionError((key,t,f,label(expect)))
        match=expect.index(f,index)
        missed.extend(range(index,match))
        index=match+1
    missed.extend(range(index,len(expect)))
    return '、'.join((f'第{i//16+1}圈·' if len(expect)>16 else '')+str(expect[i]) for i in missed)
raw=load('逐帧盘点.csv')
measure={r['动作']:r for r in load('原始尺度.csv')}
trace=read(out/'Godot轨迹.json')
assert not trace['failures'] and len(raw)==100 and trace['checks']>=1500
sets=trace['poses']
traces=trace['traces']
assets=game/'assets/hero_actions_v2'
wup=72/410
clips=read(assets/'portrait_manifest.json')
def url(p): return '../../../隔离工程/'+p.relative_to(game).as_posix()
def asset(p):return 'data:image/png;base64,'+base64.b64encode(p.read_bytes()).decode('ascii')
for r in raw:
    k=r['动作']; i=int(r['帧号']); p=assets/r['资源']
    if p.suffix=='.tres':p=p.with_name('axe_atlas.png')
    sets[k][i].update({'src':url(p),'crop':list(map(int,r['图集区域'].split())) if r['图集区域'] else [0,0,int(r['宽']),int(r['高'])],
        'hands':clips[k][i]['hands'],'height':int(r['轮廓高']),'yerr':int(r['底差px'])})
sword=read(game/'sword/sword_grip_contract.json')
bow=read(game/'assets/weapon_bow/runtime.json')
bow_contract=read(game/'bow/bow_body_contract.json')
weapon=game/'assets/sword/held_weapon.png'
sheet=game/'assets/hero/bow_body/raw-body-final.png'
history=[]
baseline={r['相对路径']:r['SHA256'] for r in load('依赖清单.csv')}
for path,old in [(sheet,bow_contract['body_source_sha256']),(weapon,sword['held_weapon']['final_asset_sha256'])]:
    rel=path.relative_to(game).as_posix()
    now=hashlib.sha256(path.read_bytes()).hexdigest()
    assert now==baseline[rel],rel
    history.append([rel,old,now,'相同' if now==old else '历史摘要不同，08 源件与隔离副本一致。限旧图测试'])
rows('历史摘要比对.csv','贴图,早期合约SHA256,08及副本SHA256,结论',history)
assert [int(f['index']) for f in bow['clips']['bow_release']['frames']]==bow_contract['event_frame_order']
assert [int(f['duration_ms']) for f in bow['clips']['bow_release']['frames']]==bow_contract['event_durations_ms']
ext=[]
for key in ['bow6','sword6']:
    poses=[]
    defs=sword['clips']['body_wave1_6']['frames'] if key=='sword6' else sorted(bow['clips']['bow_release']['frames'],key=lambda v:v['index'])
    for i,f in enumerate(defs):
        sw=key=='sword6'
        p=game/f['body_frame_source'][6:] if sw else sheet
        grip=f['main_hand_px'] if sw else [102.25,275]
        crop=[0,0,512,512] if sw else [i%3*512,i//3*512,512,512]
        rgba=np.asarray(Image.open(p).convert('RGBA'))[crop[1]:crop[1]+512,crop[0]:crop[0]+512]
        m=rgba[:,:,3]>18
        if not sw:
            a=rgba[:,:,:3].astype(np.float32)/255
            # Same smoothstep thresholds as bow/chroma_key.gdshader.
            q=np.clip((np.minimum(a[:,:,0],a[:,:,2])-a[:,:,1]-.137)/(.627-.137),0,1)
            m=rgba[:,:,3]*(1-q*q*(3-2*q))>18
        yy,xx=np.where(m)
        assert m[int(grip[1]),int(grip[0])]
        dy=int(yy.max())+1-480
        h=int(yy.max()-yy.min()+1)
        pos={'src':url(p) if sw else '@bow','crop':crop,'hands':[grip],'scale':wup,'origin':[256,480],'raw':[256,480],
            'height':h,'ground':True,'yerr':dy,'i':i,
            'weapon':url(weapon if sw else game/'assets/weapon_bow'/f['file']),'angle':f.get('rotation_deg',0)}
        if not sw:
            pos['nock']=[grip[0]+f['string_nock_px'][0]-256,grip[1]+f['string_nock_px'][1]-256]
            if i<3:pos['hands'].append(pos['nock'])
        for face,sign in [('left',1),('right',-1)]:
            pos[face]=[[round((x-256)*sign*wup,5),round((y-480)*wup,5)] for x,y in pos['hands']]
        poses.append(pos)
        ext.append([key,i,p.relative_to(game).as_posix(),label(crop),f['duration_ms'],*grip,h,dy,hashlib.sha256(rgba.tobytes()).hexdigest()])
    sets[key]=poses
rows('弓剑外层.csv','动作,采样索引,图源,图集区域,时长ms,主手X,主手Y,轮廓高,基线像素差,RGBA_SHA256',ext)
config={
'axe_live':('开山斧 · 命中','axe','attack_started → active → recovery → idle','30、60、120 Hz 分别在 367、350、342 ms 命中。第 2 帧下劈，第 3 帧收斧。斧形按原脚本几何示意。'),
'idle':('呼吸','idle','着地且静止 → idle','两次呼吸。以 410 个原像素对应 72 个世界单位，作为站立参照。'),
'walk':('行走','walk','195 世界单位/秒 → walk','按真实路程推进相位。走跑互切保持同一相位。'),
'run':('奔跑','run','390 世界单位/秒 → run','第 7、15 帧保留 16 原像素的腾空高度。'),
'crawl':('低姿爬行','crawl','crouch + 150 世界单位/秒 → crawl','左侧沿用 320 像素原点，右侧按 512 画布居中。60 Hz 两圈完整，30 Hz 仍漏样。第 6、7、14、15 帧触边。'),
'jump':('跳跃 · 起落','jump','rise → airborne → fall → land','速度驱动，从第 2 帧起跳。第 0、1 帧仅供静态查看。移动落地只用第 11、12 帧。'),
'wall':('攀墙 · 蹬离','wall','贴墙 → 停留 → 下滑 → 蹬离','前 3 帧将主手对至距根节点 15 单位的碰撞面，第 3 帧蹬离。'),
'hurt':('受击','hurt','player_damaged → hurt → idle','受击抢占攻击表现，恢复后回到移动状态。沿用 08 旧图。'),
'bow6':('弓 · 默认六拍','bow6','bullet_fired → bow_release → idle','顺序为 3、4、5、0、1、2。前半段放箭，后半段搭箭。蓝圈表示弦上搭箭点。'),
'sword6':('剑 · 默认六拍','sword6','sword_swung → body_wave1_6 → idle','第 3、4 拍沿用同一身体，剑角不同。第 3 号源图依原表未使用。'),
'axe':('斧 · 独立四帧','axe','play_action(axe) → idle','独立动作时长 500 ms。默认战斗的 880 ms 节拍见开山斧命中。'),
'shoot':('弓 · 通用四帧','shoot','play_action(shoot) → idle','通用层与洞窟姿势参考。默认关卡使用六拍弓。'),
'sword':('剑 · 通用四帧','sword','play_action(sword) → idle','通用层与洞窟姿势参考。默认关卡使用六拍剑。')}
# Both players contact the same 9-HP target. Only the displayed pose changes.
for rate in (30,60,120):
    physical=(out/('physics'+('' if rate==60 else str(rate))+'.stdout.txt')).read_text(encoding='utf-8-sig')
    assert 'failures=0' in physical
    for labelname,ident in [('original','axe_08'),('candidate','axe_live')]:
        seq=json.loads(re.search('AXE '+labelname+r' 1 hit=.*? poses=(.*)',physical)[1])
        stop=next(i for i,row in enumerate(seq) if row[1][0]=='idle')
        traces[ident+'@'+str(rate)]={'ticks':seq[stop][0],'seq':[[t,*f] for t,f in seq[:stop]],'expected':[0,1,2,3]}
    order=lambda k:[f[3] for f in traces[k+'@'+str(rate)]['seq']]
    assert order('axe_live')==[0,1,2,3]
    assert json.loads(re.search(r'CRAWL 1 (\[.*\])',physical)[1])==order('crawl')
metrics=trace['metrics']
matrix=[]; issues=[]; align=[]; timing=[]
for key,(cn,k,trigger,note) in config.items():
    poses=sets[k]
    heights=[p['height'] for p in poses]
    scales={round(p['scale'],8) for p in poses}
    assert len(scales)==1
    corrected=poses[0]['scale']
    ref=metrics['standing'].get(k,410)
    assert abs(corrected*ref-72)<.001
    bits=[]
    for rate in (30,60,120):
        event=traces.get(key+'@'+str(rate))
        if not event: bits.append('未测');continue
        gap=missing(event)
        order=[v[-1] for v in event['seq']]
        bits.append(f'{len(order)}/{len(event["expected"])}')
        timing.append([key,rate,event['ticks'],round(event['ticks']*1000/rate,3),label(event['expected']),label(order),gap or '无',' '.join(str(v[0]) for v in event['seq'])])
        if gap: issues.append([key,str(rate)+' Hz','漏显示',gap,'每秒采样不足，按原速度记录。未修改物理、伤害或弹道'])
    event=traces[key+'@60']
    matrix.append([cn,key,trigger,len(poses),poses[0]['crop'][2],ref,round(corrected,7),round(72/410*statistics.median(heights),2),round(corrected*statistics.median(heights),2),*bits,label(v[-1] for v in event['seq']),note])
    if key!='axe_live':
        for p in poses:
            align.append([k,p['i'],*p['raw'],*p['origin'],round(p['scale'],7),round(p['height']*wup,4),round(p['height']*p['scale'],4),
                round(p['yerr']*p['scale'],4) if p['ground'] else '空中',*p['left'][0],*p['right'][0],*(p['left'][1] if len(p['left'])>1 else ['','']),*(p['right'][1] if len(p['right'])>1 else ['',''])])
for rate in (30,60,120):
    event=traces['crawl_08@'+str(rate)]
    gap=missing(event)
    timing.append(['crawl_08',rate,event['ticks'],round(event['ticks']*1000/rate,3),label(event['expected']),label(v[-1] for v in event['seq']),gap or '无',' '.join(str(v[0]) for v in event['seq'])])
    if gap:issues.append(['crawl_08',str(rate)+' Hz','原版漏显示',gap,'调整接触点后 60/120 Hz 两圈完整，30 Hz 仍有漏样'])
issues.extend([
['主角资源','全部','缺文件','0/100','原生角色 100 帧均可解码，另核对默认弓剑各 6 拍'],
['bow6 / sword6','早期合约','文件摘要差异','弓身体图集、持剑贴图','见历史摘要比对.csv。副本与 08 原件一致，历史来源不作本次签收'],
['jump','全部','输入响应规则','0、1','旧表为蓄力姿势，实机从 2 起跳，不延迟输入'],
['jump','移动落地','恢复缩短','13、14、15','静止落地显示 11–15，移动落地 11、12 后接步态'],
['sword6','全部','明确复用','源03闲置，拍3与4复用源04','按原剑柄合约，两拍剑角分别 −38°、−15°'],
['crawl','原帧','轮廓触边','6、7、14、15','P02/P03 核对脚部与衣摆，P22 不补绘，不判为缺文件'],
['P02','新版','待签收','呼吸、起步、走、跑、急停、转身','当前旧版按步态及翻转切换，起停和转身无独立新帧'],
['P03','新版','待签收','互动、受击、恢复、技能、剧情','含弓剑与斧击时钟，旧动作仅用于测接口'],
['P15','新版','待签收','小怪待机、察觉、移动、前摇、出招、受击、退场','旧版为程序绘制，仅测三类敌人的逻辑与信号'],
['P16','新版','待签收','NPC 呼吸、转头、交谈、走动、劳作、获救','只实测三名工人撤离脚位，未验证对话视线和手部接触'],
['P17','新版','待签收','夔牛两阶段、守关角色','只实测旧版两阶段切换和守关受击、死亡、重置'],
['P18','新版','待签收','起跳、顶点、轻重落地、挂壁、翻越、滑翔','旧图复用跳跃、挂壁和滑翔姿势，无完整新帧']])
rows('逐动作播放矩阵.csv','动作,代号,触发及回切,源槽,画布边长,估计站高px,世界单位每px,原轮廓高中值,候选轮廓高中值,30Hz实测比预期,60Hz实测比预期,120Hz实测比预期,60Hz播放顺序,说明',matrix)
rows('漏帧清单.csv','动作或岗位,条件,类别,帧号从0起或范围,处理与边界',issues)
rows('帧序实测.csv','动作,Hz,采样次数,采样毫秒,预期顺序,实测顺序,漏显示,切换时钟tick',timing)
rows('锚点实测.csv','动作,序号,原锚X,原锚Y,候选锚X,候选锚Y,世界单位每px,原轮廓高,候选轮廓高,扣除腾空后脚底差,左主X,左主Y,右主X,右主Y,左辅X,左辅Y,右辅X,右辅Y',align)
assert len(align)==112 and len(matrix)==13
assert all(not missing(traces[key+'@60']) for key in config)
assert missing(traces['crawl_08@60'])=='第1圈·9、第2圈·7' and missing(traces['bow6@30'])=='0'
payload={'sets':sets,'config':config,'traces':traces,'bow':asset(sheet),'blade':sword['held_weapon']['texture_to_actor_uniform_scale']}
template=(root/'工具/回放模板.html').read_text(encoding='utf8')
html=template.replace('__P22_DATA__',json.dumps(payload,ensure_ascii=False,separators=(',',':')).replace('</','<\\/'))
(out/'动作回放.html').write_text(html,encoding='utf8')
print(f'{len(matrix)} tracks, {len(align)} slots, {len(timing)} timing cases, {len(issues)} observations')
