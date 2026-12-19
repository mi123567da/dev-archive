from pathlib import Path
import json,re,hashlib
from datetime import datetime
root=Path(__file__).resolve().parents[1]
d=json.loads((root/'exports/balance-data.json').read_text(encoding='utf-8-sig'))
tables=[]
def sheet(name,headers,rows):
 tables.append({'name':name,'values':[headers]+[[json.dumps(v,ensure_ascii=False) if isinstance(v,(list,dict)) else v for v in row] for row in rows]})
sheet('阅读说明',['项目','说明'],[
 ['版本','1.7.1 风灵召唤数量无上限；地面花朵持续伤害、影弹无限穿透与往返、蝙蝠最长20秒；四季超大地图、营地装备、铭文五星、24分钟怪潮；导出于 '+datetime.now().strftime('%Y-%m-%d %H:%M')],
 ['数据依据','从当前 game.js / content.js / server.js / music-score.js 提取，非旧版本说明文档。'],
 ['时长','每180秒新增1只Boss，共8只；24分钟后停止新增，计时继续，清掉全部8只才通关。旧Boss永不因刷新而清除。'],
 ['用途','可在Excel/WPS筛选查看；这是导出报告，修改表格不会自动修改游戏。'],
 ['Boss实算','256行 = 16种遭遇模板 × 2类Boss × 4难度 × 单/双人；由实际引擎生成，伤害为接触伤害。'],
 ['公式记号','L=局内技能等级；P=角色伤害倍率；s=0（单关）；m=min(24,floor(有效秒/60))；u=队伍最高六部位额外等级均值。'],
 ['参数边界','伤害表未计目标易伤、护盾、装备或角色永久成长，除非列内特别说明。'],
 ['普通怪掉落','召唤随从无奖励；自爆怪自爆不掉奖励。Boss普通掉落逻辑不同，见奖励表。'],
 ['完整追溯','源代码数值附录列出战斗/内容/服务端所有包含数字的代码行，用于查阅细节与公式。'],
 ['验证','自动验证大地图、8波Boss边界、克制实际伤害、交易扣费、五星上限；数值仍可根据真人体验微调。']])
sheet('全局与角色',['项目','值或公式','单位或说明','来源'],[
 ['第8只Boss登场',1440,'有效秒；之后计时继续','RUN_RULES.duration'],['Boss刷新间隔',180,'有效秒','RUN_RULES.miniAt'],['关卡数',1,'四季四张原地图无缝拼接','catalog.stages'],['世界宽',4800,'世界单位','WORLD'],['世界高',3200,'世界单位','WORLD'],
 ['初始最大生命','120 + 角色星级*20 + 六部位装备生命','0星无装备=120','createGame'],['基础伤害倍率','1 + 角色星级*0.08 + 装备伤害加成','P','createGame'],['移速',230,'世界单位/秒','createGame'],['初露回血',1.4,'生命/秒','createGame'],['其余回血',.65,'生命/秒','createGame'],
 ['冲刺冷却',3.8,'秒','updatePlayers'],['冲刺持续',.19,'秒','updatePlayers'],['冲刺速度',900,'世界单位/秒','updatePlayers'],['冲刺无敌',.55,'秒','updatePlayers'],['受击保护',.6,'秒','hurtPlayer'],['减速移速倍率',.68,'倍','updatePlayers'],
 ['复活距离',105,'严格小于','updatePlayers'],['复活时间',3,'秒','updatePlayers'],['离开复活衰减',.8,'进度秒/秒','updatePlayers'],['复活生命',.55,'最大生命比例','updatePlayers'],['复活无敌',3,'秒','updatePlayers'],['升级治疗',12,'生命','levelIfReady'],
 ['自动技能槽',6,'个','choicesFor'],['自动技能等级上限',5,'级；3级选分支','choicesFor'],['角色路线',3,'阶；互斥路线','choicesFor'],['角色星级上限',5,'铭文升级；各角色独立','server.js'],
 ['实体上限','敌人240 / 投射物420 / 掉落180 / 效果160','保护性能','game.js'],['模拟/快照频率',30,'Hz；真实时间','server.js'],['断线等待上限',90,'秒，结束结算','server.js']])
sheet('难度倍率',['ID','名称','生命倍率','伤害倍率','刷新倍率','奖励倍率'],[[v['id'],v['name'],v['hp'],v['damage'],v['spawn'],v['reward']] for v in d['difficulties'].values()])
sheet('四季遭遇与Boss',['模板','季节','专属怪','行为','精英Boss','最终Boss','普通怪池'],[[e['id']+1,d['catalog']['regions'][e['id']//4]['name'],e['featured']['name'],e['featured']['style'],e['miniBoss'],e['boss'],e['roster']] for e in d['catalog']['encounters']])
sheet('敌人基础',['种类','基础HP','基础移速','碰撞半径','基础接触伤害','基础XP','备注'],[[k,v['hp'],v['speed'],v['radius'],v['damage'],v['xp'],'未乘难度/分钟/关卡/人数倍率'] for k,v in d['enemies'].items()])
sheet('成长与奖励公式',['项目','公式或数值','说明'],[
 ['普通敌人HP','round(基础HP*难度HP*(1+m*0.14)*(1+u*0.22)*(双人?1.16:1))','m=min(24,floor(time/60))'],
 ['Boss HP','round(基础HP*难度HP*(1+m*0.0125)*(1+u*0.22)*(双人?1.6:1))','当前场上存活敌人同步成长，保留生命比例'],
 ['敌人接触伤害','基础伤害*难度伤害*(1+m*0.025)*(1+u*0.12)','普通怪与Boss共用'],['敌人移速','基础速度*(1+m*0.008)','普通怪与Boss共用'],
 ['普通刷新率','(3.8+min(12,time/60)*0.34)*难度刷新*(双人?1.35:1)*怪潮倍率','每秒；预算封顶5'],
 ['怪潮','time>60且time%90<18时倍率2，否则1','90秒周期'],
 ['局内升级XP','round(55+32*level+8*level^1.85)','每一级到下一级；共享经验、独立选择'],
 ['精英奖励','round(120*难度奖励)','共享金币；另220共享XP；存活者治疗最大HP40%'],
 ['最终Boss即时金币','round(180*难度奖励)','加入每位玩家局内金币；另500共享XP'],['普通金币掉率','tank 100%，其余65%','tank掉6枚金币，其余3枚'],['普通治疗掉率','4.5%','治疗12生命；非召唤且非自爆死亡'],['铭文结算','floor(击杀数/30)+击败Boss数*15+(胜利?40:0)','每位玩家获得；每局仅结算一次'],
 ['败北铭文','floor(击杀数/30)+击败Boss数*15','团灭保留已取得战绩'],['主动中止','floor(本次铭文*0.5)','离开/超时；金币不带出'],
 ['旅途经验','max(0,floor(time/8+kills/20)+(胜利?100:0))','服务端每局结算'],['旧档案旅人等级','180+等级*120','仅档案记录；新版战斗属性只由角色铭文星级增加']])
sheet('Boss全难度实算',['关卡','关卡名','季节','Boss','类型','难度','人数','登场秒','HP','接触伤害','移速','半径','基础XP字段','BGM ID'],[[b[k] for k in ['stage','stageName','season','name','kind','difficulty','players','time','hp','damage','speed','radius','xp','bgm']] for b in d['bosses']])
sheet('Boss招式',['招式','条件','数值','说明'],[
 ['招式循环','所有Boss','弹幕 → 地面爆炸 → 冲锋','phase%3'],['狂暴','最终Boss HP<50%','攻击冷却3.5→2.6秒','精英4.1秒'],
 ['弹幕伤害','所有季节','接触伤害*0.65','最终冲锋附加弹同倍率'],['夏弹数','精英/最终','7 / 11','扇形，相邻0.16弧度；速度230'],
 ['春秋弹数','精英/最终/狂暴最终','12 / 16 / 22','整圈；速度精英155/最终178'],['冬弹数','春秋基础上+4','16 / 20 / 26','速度122；存活6秒；减速1.4秒'],
 ['地爆伤害','全部','接触伤害*1.1','预警1.15秒，冬1.5秒'],['地爆半径','精英85/最终125','春×0.7；冬×1.25','春每人3点；夏2点；秋冬1点'],
 ['冲锋','精英/最终','速度540/650；预警0.85秒，持续0.72秒','最终附加5弹'],['秋季召唤','精英/最终','3 / 5只','首只tank，其余fast；招式一']])
rows=[]
for sk in d['catalog']['skills']:
 for level in range(1,6):
  variants=[None]+([b for b in sk['branches']] if level>=3 else [])
  for branch in variants:
   k=sk['id'];b=branch['id'] if branch else '';L=level
   damage={'flower':10+L*4,'shadowOrb':(24+L*9)*(1.5 if b=='dense' else 1),'bat':(26+L*10)*(1.5 if b=='fang' else 1),'star':(16+L*7)*(1.35 if b=='comet' else 1),'wind':(23+L*9)*(1.55 if b=='gale' else 1),'orbit':(12+L*5)*(1.65 if b=='reaper' else 1),'moon':(45+L*19)*(2 if b=='eclipse' else 1),'lightning':(19+L*9)*(1.75 if b=='thunder' else 1),'frost':(8+L*4)*(1.9 if b=='winter' else 1)}[k]
   cd={'flower':2.8-L*.16,'shadowOrb':1.2-L*.08,'bat':1.05-L*.06,'star':.78-L*.055,'wind':1.4-L*.085,'orbit':.16,'moon':3.8-L*.16,'lightning':2.9-L*.14,'frost':5.2-L*.15}[k]
   detail={'flower':f'半径{90+L*10+((L-2)*40 if b=="expanse" else 0)}；持续{10 if b=="garden" else 8}秒；每0.5秒伤害；最多{min(4,L-1) if b=="garden" else 1}朵；放置距离450；满额替换最旧花朵','shadowOrb':f'无限穿透，每程对同一敌人命中一次；持续{2*L if b=="echo" else 4}秒；速度{420 if b=="echo" else 300}；半径{26 if b=="dense" else 14}；'+(f'射出360后收回再射；最多{min(4,L-1)}次；不影响下次普攻' if b=='echo' else '直线飞行'),'bat':f'蝙蝠{1+L//2+(2 if b=="swarm" else 0)}只；自动追踪；利齿贯穿3；速度390；存活{min(20,8+(L-3)*6) if b=="enduring" else 2.6}秒；{"长夜命中不消失，同敌每1秒可再伤害" if b=="enduring" else "次数耗尽后消失"}','star':f'弹数{1+L//2+(2 if b=="seeker" else 0)}；穿透{4 if b=="comet" else 1}；TTL1.5秒', 'wind':f'弹数{5 if b=="tempest" else 2 if L>=4 else 1}；贯穿8；速度450', 'orbit':f'刃数{2+L//2+(2 if b=="guardian" else 0)}；半径{126 if b=="reaper" else 90}；同敌受击间隔0.42秒', 'moon':f'半径{90+L*11+(45 if b=="lunar" else 0)}；延迟0.62秒；月蚀目标血量<35%时再×1.65', 'lightning':f'目标数{2+L+(4 if b=="storm" else 0)}；跳跃距离290；惊雷首目标伤害再×1.5', 'frost':f'半径{110+L*10+(35 if b=="glacier" else 0)}；持续{5 if b=="glacier" else 3.2}秒；每0.5秒伤害脉冲；凛冬附加易伤'}[k]
   rows.append([sk['name'],L,branch['name'] if branch else '无分支',round(damage*1.2,4),round(cd,4),detail,'实际伤害×P；冷却按haste加速；环刃为检测周期'])
sheet('自动技能逐级',['技能','等级','分支','基础单次伤害','基础冷却秒','机制','计算说明'],rows)
sheet('角色主动技能',['角色','槽位','技能','基础冷却秒','效果'],[[c['name'],a['slot'],a['name'],a['cooldown'],a['description']] for c in d['catalog']['characters'] for a in c['abilities']])
sheet('角色路线',['角色','路线','阶数','说明'],[[c['name'],p['name'],i+1,text] for c in d['catalog']['characters'] for p in c['paths'] for i,text in enumerate(p['levels'])])
sheet('营地装备',['ID','部位','名称','克制季节','价格','基础生命','基础伤害加成','基础移速'],[[e[k] for k in ['id','slot','name','season','price','hp','power','speed']] for e in d['catalog']['merchantItems']])
sheet('属性克制与锻造',['项目','数值或公式','说明'],[
 ['开局金币',420,'每名玩家独立钱包；掉落金币全队同额获得；装备和金币每局重置'],
 ['营地坐标','2400,1600','安全圈半径155；敌人阻挡半径235；双方伤害隔离'],
 ['属性','破芽→春；寒潮→夏；燎原→秋；暖阳→冬','按敌人原生季节结算，跨区不改属性'],
 ['未克制伤害倍率',0.12,'没有对应季节装备'],['克制伤害倍率','0.6 + 匹配件数*0.55 + 匹配装备额外等级总和*0.08','一阶6件满套3.90倍，是无克制的32.5倍'],
 ['属性减伤','min(0.82,匹配件数*0.125+匹配装备额外等级总和*0.008)','一阶满套75%减伤，三阶满套上限82%'],
 ['最终受伤','基础伤害*3.2*(1-属性减伤)*(1-胸甲防御减伤)','护盾、技能减伤另算；玩家和宠物均适用'],
 ['重铸价格',12,'每件；保留强化等级，替换克制属性'],['强化费用','1→2级45；2→3级80；3→4级130','购买后可强化三次；最高4级；每次基础属性和被动增加原值30%'],
 ['治疗药剂',25,'仅营地；角色满血并治疗存活宠物；不复活宠物']])
sheet('装备被动与强化',['部位','价格','装备等级','累计强化金币','被动','被动值','单位','生命','攻击加成','移速'],[[slot['name'],slot['price'],level,sum(d['catalog']['campRules']['upgradeCosts'][:level-1]),slot['passive'],round(slot[slot['passiveStat']]*(1+(level-1)*.3)*(100 if slot['passiveUnit']=='%' else 1),3),slot['passiveUnit'],round(slot['hp']*(1+(level-1)*.3),3),round(slot['power']*(1+(level-1)*.3),3),round(slot['speed']*(1+(level-1)*.3),3)] for slot in d['catalog']['slots'] for level in range(1,5)])
sheet('怪物成长采样',['分钟','队伍强化均值','普通生命倍率','Boss生命倍率','伤害倍率','移速倍率'],[[m,u,round((1+m*.14)*(1+u*.22),4),round((1+m*.0125)*(1+u*.22),4),round((1+m*.025)*(1+u*.12),4),round(1+m*.008,4)] for m in [0,3,6,9,12,15,18,21,24] for u in range(4)])
sheet('角色铭文升星',['目标星级','本次铭文费用','累计生命加成','累计伤害加成'],[[i+1,cost,(i+1)*20,(i+1)*0.08] for i,cost in enumerate(d['catalog']['starCosts'])])
sheet('Boss时间线',['波次','登场秒','季节','角落','类型','规则'],[[i+1,(i+1)*180,d['catalog']['regions'][i%4]['name'],d['catalog']['regions'][i%4]['corner'],'精英' if i<4 else '最终','留场追击直到被击败；不因后续刷新而消失'] for i in range(8)])
sheet('升级经验',['当前等级','局内升下级经验','永久升下级经验'],[[i,round(55+32*i+8*i**1.85),180+i*120 if i<30 else '封顶'] for i in range(1,31)])
sheet('BGM清单',['ID','曲名或Boss','季节','种类','BPM','主音MIDI','音色','旋律音级','节奏落点','和弦级数'],[[t['id'],(d['catalog']['encounters'][t['stage']]['miniBoss' if t['kind']=='mini' else 'boss']+' · '+t['title']) if t['boss'] else t['title'],t['season'],t.get('kind','季节探索'),t['bpm'],t['root'],t['lead'],t['melody'],t['rhythm'],t['chords']] for t in d['musicTracks']])

sheet('主动技能与协作公式',['技能或参数','数值或公式','补充'],[
 ['主动伤害倍率','P*1.3','下列A=P*1.3；伤害另乘季节克制；路线等级0~3'],
 ['折影步','28*A*(1+追猎阶数*0.3)','距离230；命中宽75+敌半径；影印5秒；无敌0.5秒'],
 ['残影','2.5+守望阶数','秒；每人只留1个'],
 ['散影镖','26*A*(1+追猎阶数*0.2)','数量3/5/5/7；贯穿2/2/3/3；速度610；存活1.1秒'],
 ['守望飞镖定身','0.2+守望阶数*0.1','有守望时才生效；0.3/0.4/0.5秒'],
 ['影幕护身','护盾36+18*守望；持续3+守望','反击24*A*(1+追猎*0.35)；范围120+20*守望'],
 ['花庭','半径175+25*繁花；持续5+繁花','每0.65秒治疗5+2*繁花；普通敌冻结0.2秒'],
 ['荆棘花庭','(4+4*荆棘阶数)*A','仅荆棘路线附加脉冲伤害'],
 ['花种弹','52*A*(1+荆棘*0.3)','范围95+15*荆棘+20*繁花；减速1.2秒；速度420'],
 ['花种治疗','12+6*繁花','仅繁花，18/24/30'],
 ['花种荆棘区','(4+3*荆棘)*A，每0.5秒','2阶起留下2/3秒地面，减速0.6秒'],
 ['花瓣护盾','护盾30+14*繁花；持续4+繁花','范围240+35*繁花；3阶附加治疗12'],
 ['花瓣反击','(12+8*荆棘)*A','仅荆棘路线生效；范围120'],
 ['花影共鸣','伤害25；范围130；冷却2.5秒','打断0.45秒；击退48'],
 ['霜雷共振','伤害22；范围145；冷却4秒','打断0.65秒；需要两位不同玩家'],
 ['花影回廊','宽65；持续3秒；冷却5秒','每0.35秒打断0.25秒；清除路径敌弹'],
 ['凛冬易伤','伤害×1.2；持续1.2秒','每次霜域脉冲刷新；该次伤害后施加'],
 ['守护环刃','受伤×0.85','来自分支；在护盾吸收后计算']])


sheet('宠物成长',['宠物','等级','数量','每只生命','碰撞半径','基础每次伤害','攻击间隔秒','攻击距离'],[[{'dragon':'小火龙','dog':'大狗','spirit':'风之精灵'}[p['kind']],p['level'],('每次+1，无上限' if p['kind']=='spirit' else p['count']),round(p['hp'],2),p['radius'],round(p['damage'],2),p['cooldown'],p['range']] for p in d['petStats']])
sheet('角色联动',['名称','触发','效果'],[[c['name'],c['trigger'],c['description']] for c in d['catalog']['combos']])
sheet('风旅者与新怪规则',['项目','数值','说明'],[
 ['风影追猎','28×P范围伤害；半径120；冷却5秒','宠物命中存活影旅人的标记；自己所有宠物攻击间隔×0.75，持续4秒'],
 ['花风共生','范围210；旅人治疗12+护盾18（3秒）；灵宠治疗18；冷却6秒','自己宠物进入存活花旅人花庭；只治疗存活宠物'],
 ['宠物复活',30,'秒；暂停冻结；升级和重复召唤不能跳过；风旅者E可立即复活；不占自动技能槽'],
 ['Q守护',5,'冷却秒；召回自己的存活宠物；155范围23.4伤害；击退普通怪65；打断0.4秒'],
 ['E强化',20,'冷却秒；满血复活自己的所有死亡灵宠；存活宠物治疗100；10秒内伤害和最大HP翻倍；不叠加'],
 ['R唤灵',30,'冷却秒；每次新增1只永久风灵，数量无上限；每只独立30秒复活，新召唤不重置旧风灵；风灵最大HP=角色135%，继承回复、可消耗主人的护盾抵挡伤害'],
 ['御风兽群','25% / 50% / 75%','自己所有宠物伤害加成'],
 ['复苏之风','17 / 14 / 11秒；125 / 150 / 175治疗','E基础冷却与宠物治疗；沙漏另乘0.85'],
 ['火龙溅射','45 + 等级*8','世界单位；附近其他敌人受本次伤害45%'],
 ['激光怪','2分钟后，权重6','基础HP48，速度48，半径20，伤害14，XP12'],
 ['激光攻击','冷却5.5秒；预警1.2秒；持续1.4秒','射程700，半宽15，每0.7秒伤害；冻结/击杀取消光束'],
 ['毒液怪','1分钟后，权重7','基础HP38，速度59，半径19，伤害11，XP10'],
 ['投毒','冷却3.6秒；落点预警1秒；毒池4秒','半径72；每0.7秒造成接触伤害50%，附0.8秒减速'],
 ['毒液怪死亡自爆','预警0.9秒；半径110','造成接触伤害160%；尸体移除后仍结算，玩家可离开范围躲避'],
 ['绝境难度','HP×1.65 / 伤害×1.75 / 刷新×1.45 / 奖励×1.65','比逆旅更难；刷新率成长封顶12分钟，怪物数值封顶24分钟，Boss时间线24分钟，计时不封顶']])

source_rows=[]
for file in ['game.js','pets.js','campaign.js','content.js','server.js','public/world.js']:
 section='模块常量'
 for n,line in enumerate((root/file).read_text(encoding='utf-8-sig').splitlines(),1):
  m=re.search(r'(?:export )?function (\w+)',line)
  if m:section=m[1]
  if re.search(r'\d',line) and not line.lstrip().startswith('//'): source_rows.append([file,n,section,line.strip()])
sheet('源代码数值附录',['文件','行号','函数或区域','代码原文'],source_rows)
sheet('文件校验',['来源文件','SHA256'],[[f,hashlib.sha256((root/f).read_bytes()).hexdigest()] for f in ['game.js','pets.js','campaign.js','content.js','server.js','public/world.js','public/music-score.js']])
output=root/'exports/balance-tables.json'
output.write_text(json.dumps(tables,ensure_ascii=False),encoding='utf-8')
print(f'{len(tables)} table datasets exported; run node tools/export-balance.mjs to update Excel.')
