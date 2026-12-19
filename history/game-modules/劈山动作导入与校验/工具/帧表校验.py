"""P22 preflight. Does not mutate any delivered frame or game asset."""
from pathlib import Path
from PIL import Image
import csv, hashlib, json, re, math, copy, sys, shutil
root=Path(__file__).resolve().parent.parent
out=root/'运行记录/1218-08/P22'
incoming=root/'帧表入口'
owners={'P02','P03','P15','P16','P17','P18'}
symbol=re.compile(r'^[A-Za-z][A-Za-z0-9_]{0,55}$')
def require(x,msg):
    if not x:raise ValueError(msg)
def finite(x):return type(x) in (float,int) and math.isfinite(x)
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def encode(data):return json.dumps(data,ensure_ascii=False,allow_nan=False,indent=2).encode('utf8')
def checked(p,base):
    require(p.resolve().is_relative_to(base.resolve()) and p.is_file() and not p.is_symlink(),'资源不存在或越界')
    return p
def unique(pairs):
    require(len(dict(pairs))==len(pairs),'重复字段')
    return dict(pairs)
def parse(p):return json.loads(p.read_text(encoding='utf8'),object_pairs_hook=unique)
def verify_approval(data,approval,sha):
    require(isinstance(approval,dict) and approval.get('decision')=='accepted' and approval.get('table_sha256')==sha,'缺签收或摘要失配')
    require(isinstance(approval.get('reviewer'),str) and approval['reviewer'].strip() and approval.get('actor')==data['actor'],'签收人或角色缺失')
    require(set(approval.get('owners',[]))=={v['owner'] for v in data['clips'].values()},'签收范围不一致')
def inspect(data,base):
    require(isinstance(data,dict) and data.get('schema')=='P22/1' and symbol.fullmatch(data['actor']),'角色标识或版本不合法')
    h=data['world_height']
    require(finite(h) and 0<h<=10000,'角色尺度不合法')
    clips=data['clips']
    require(isinstance(clips,dict) and data['entry'] in clips and clips[data['entry']]['loop'] is True,'入口须为循环动作')
    total=0
    for key,c in clips.items():
        require(symbol.fullmatch(key) and c['owner'] in owners and c['facing'] in ('left','right'),key+' 岗位或方向错误')
        require(type(c['loop']) is bool and type(c['preempt']) is bool and c['next'] in clips and (not c['loop'] or c['next']==key),key+' 回切目标无效')
        require(finite(c['standing_px']) and c['standing_px']>0,key+' 尺度缺失')
        dims=c['canvas']
        require(type(dims) is list and len(dims)==2 and all(type(x) is int and 0<x<=8192 for x in dims),key+' 画布无效')
        fs=c['frames']
        require(isinstance(fs,list) and len(fs)==c['count'] and len(fs)>1,key+' 帧数不符')
        span=0
        hashes=set()
        for i,f in enumerate(fs):
            tag=key+'['+str(i)+'] '
            require(type(f['index']) is int and f['index']==i,tag+' 帧序不连续')
            require(type(f['ms']) is int and 0<f['ms']<=60000,tag+' 时长无效')
            span+=f['ms']
            require(type(f['events']) is list and all(symbol.fullmatch(v) for v in f['events']) and len(set(f['events']))==len(f['events']),tag+' 事件无效')
            name=f['file']
            require(re.fullmatch(r'(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_-]+\.png',name),tag+' 仅收包内 PNG')
            p=checked(base/name,base)
            require(digest(p)==f['sha256'],tag+' 文件摘要不符')
            with Image.open(p) as image:
                require(image.format=='PNG' and image.mode=='RGBA' and list(image.size)==dims and not getattr(image,'is_animated',False),tag+' 需要固定画布透明 RGBA PNG')
                mask=image.getchannel('A').point(lambda n:255 if n>18 else 0)
                rect=mask.getbbox()
                require(rect and mask.getextrema()==(0,255),tag+' 不透明或空图')
                require(min(rect[0],rect[1],dims[0]-rect[2],dims[1]-rect[3])>0,tag+' 轮廓触边，退回复核')
                pixels=hashlib.sha256(image.tobytes()).hexdigest()
                if pixels in hashes:
                    require(isinstance(f.get('hold_reason'),str) and f['hold_reason'].strip(),tag+' 重复帧需说明停留')
                hashes.add(pixels)
                def valid(pt,is_root=False):
                    return isinstance(pt,list) and len(pt)==2 and all(finite(x) and 0<=x<bound+int(is_root) for x,bound in zip(pt,dims))
                require(valid(f['root'],True) and f['root'][0]<=dims[0] and f['root'][1]<=dims[1],tag+' 脚底锚越界')
                require(type(f['hands']) is list and len(f['hands'])==2 and all(valid(pt) and mask.getpixel(tuple(map(int,pt))) for pt in f['hands']),tag+' 双手锚无效')
                require(type(f['grounded']) is bool and finite(f.get('lift',0)) and f.get('lift',0)>=0,tag+' 触地设置无效')
                if f['grounded']:require(abs(rect[3]+f.get('lift',0)-f['root'][1])<=2,tag+' 脚底漂移超过 2px')
        require(len(hashes)>=2,key+' 仅一张静态图')
        require(type(c['interrupt_ms']) is int and 0<=c['interrupt_ms']<=span,key+' 打断点无效')
        total+=len(fs)
        # Finite one-shots must lead to a stable loop.
        seen=set(); cursor=key
        while not clips[cursor]['loop']:
            require(cursor not in seen and clips[cursor]['next'] in clips,key+' 回切死环或断链')
            seen.add(cursor);cursor=clips[cursor]['next']
    return total
def sample():
    game=root/'隔离工程/assets/hero_actions_v2'
    base=incoming/'旧图自测'
    base.mkdir(parents=True,exist_ok=True)
    data={'schema':'P22/1','fixture':True,'actor':'chenxiang_test','world_height':72,'entry':'idle','clips':{}}
    portrait=parse(game/'portrait_manifest.json')
    for k,owner,h,timing,interrupt,marks in [
        ('idle','P02',410,[133,134,133,133],0,{0:['breathe']}),
        ('walk','P02',410,[67,66,67,66],0,{0:['left_contact'],2:['right_contact']}),
        ('sword','P03',450,[100,70,90,120],260,{0:['windup'],1:['swing'],2:['pass'],3:['recover']}),
        ('hurt','P03',596,[50,70,80,100],300,{0:['impact'],3:['recover']})]:
        folder=base/k
        folder.mkdir(exist_ok=True)
        fs=[]
        for i,ms in enumerate(timing):
            row=portrait[k][i]
            p=game/row['file']
            dest=folder/p.name
            if not dest.exists():shutil.copyfile(p,dest)
            require(digest(p)==digest(dest),'自测副本与旧图不一致')
            with Image.open(dest) as im:size=list(im.size)
            fs.append({'index':i,'file':k+'/'+p.name,'sha256':digest(p),'ms':ms,'root':[size[0]/2,row['bottom']],
                'hands':row['hands'],'grounded':True,'events':marks.get(i,[])})
        loop=k in ('idle','walk')
        data['clips'][k]={'owner':owner,'facing':'left','standing_px':h,'canvas':size,'loop':loop,'next':k if loop else 'idle',
            'interrupt_ms':interrupt,'preempt':k=='hurt','count':len(fs),'frames':fs}
    table=base/'frames.json'
    content=encode(data)
    require(not table.exists() or table.read_bytes()==content,'自测表已另行修改，停止覆盖')
    if not table.exists():table.write_bytes(content)
    inspect(data,base)
    results=[['旧图回归四动作','通过','16 个样本帧，仅供接口回归']]
    def reject(label,func):
        try:func()
        except ValueError as e:
            results.append([label,'已拒绝',str(e)])
            return
        raise AssertionError('误收 '+label)
    reject('缺少签收',lambda:verify_approval(data,{},digest(table)))
    reject('签收摘要过期',lambda:verify_approval(data,{'decision':'accepted','table_sha256':'0'*64},digest(table)))
    for label,edit in [
        ('缺一帧',lambda c,f:c['frames'].pop()),('帧号断序',lambda c,f:f.update(index=3)),
        ('文件缺失',lambda c,f:f.update(file='lost.png')),('越界路径',lambda c,f:f.update(file='../bad.png')),
        ('摘要错误',lambda c,f:f.update(sha256='0'*64)),('脚底漂移',lambda c,f:f.update(root=[256,300])),
        ('手部越界',lambda c,f:f.update(hands=[[1,3],[50,6000]])),('无效时长',lambda c,f:f.update(ms=0)),
        ('重复事件',lambda c,f:f.update(events=['fire','fire'])),('同组画布不一',lambda c,f:c.update(canvas=[512,512])),
        ('零尺度',lambda c,f:c.update(standing_px=0)),('错误方向',lambda c,f:c.update(facing='omni')),
        ('回切断链',lambda c,f:c.update(next='lost')),('回切死环',lambda c,f:c.update(next='sword')),
        ('打断越界',lambda c,f:c.update(interrupt_ms=1200)),('重复图无说明',lambda c,f:f.update({k:v for k,v in c['frames'][0].items() if k in ('file','sha256','hands','root')}))]:
        altered=copy.deepcopy(data)
        clip=altered['clips']['sword']
        edit(clip,clip['frames'][1])
        reject(label,lambda:inspect(altered,base))
    with (out/'拒收测试.csv').open('w',encoding='utf-8-sig',newline='') as file:
        w=csv.writer(file)
        w.writerow(['项目','结果','信息'])
        w.writerows(results)
    print('PREFLIGHT',len(results),'cases,',len(results)-1,'expected rejections')
def accept(folder):
    require(re.fullmatch(r'[A-Za-z0-9_-]{1,60}',folder),'包名须为英文、数字、下划线或短横线')
    base=incoming/folder
    require(base.resolve().parent==incoming.resolve() and base.is_dir() and not base.is_symlink(),'包位置错误')
    table=checked(base/'frames.json',base)
    data=parse(table)
    require(data.get('fixture',False) is False,'回归样本不可转正')
    verify_approval(data,parse(checked(base/'approval.json',base)),digest(table))
    count=inspect(data,base)
    print('READY',data['actor'],count,'frames',digest(table))
if __name__=='__main__':
    if sys.argv[1:]==['--self-test']:sample()
    elif len(sys.argv)==2:accept(sys.argv[1])
    else:raise SystemExit('请指定帧表入口中的包名或 --self-test')
