from pathlib import Path
root=Path(__file__).resolve().parents[1]
notes='''1.9.0 更新：野外狩猎与怪物图鉴

开局每人210金币。之后仅野外Boss掉金币，每60秒有效战斗时间随机新增1只，未击败的持续留场；每只固定掉50金币，拾取后全队每人获得50，不受难度倍率影响。普通怪、召唤随从和8只流程Boss均不掉金币，经验与流程Boss治疗保留。

怪物头顶不再显示名称、类型或季节文字。主菜单及游戏休整菜单新增“怪物图鉴”，按四季展示96个条目，含实际外观、基础数值、招式与克制属性。野外Boss用金色菱形标记，小地图同步显示。

弹幕速度随分钟增长，12分钟约1.52倍、24分钟约2.46倍；飞行距离保持原始射程的3倍。高速弹使用沿途碰撞检测。普通怪生命在8分钟后加速成长，24分钟的基础生命倍率约444倍，再叠加难度、人数和装备成长；满配角色也需要多次命中。Boss生命、伤害成长同步提高。

新增普攻、主动技能、命中和宠物攻击音效。按键与声音设置中可开关并调节战斗音量，与背景音乐独立；密集攻击限流，暂停或后台不播放攻击提示。

本次按要求不更新数值表，附带Excel保持1.7.1数据。
'''
p=root/'README.md';s=p.read_text(encoding='utf-8').replace('# 四季同行 1.8.0','# 四季同行 1.9.0',1);pos=s.index('\n')+1;s=s[:pos]+'\n'+notes+s[pos:];s=s.replace('每名玩家开局420金币','每名玩家开局210金币').replace('掉落金币全队同额获得','野外Boss掉落金币全队同额获得').replace('普通怪生命乘(1+0.14m)(1+0.22u)，Boss生命乘(1+0.0125m)(1+0.22u)；伤害乘(1+0.025m)(1+0.12u)','普通怪生命乘(1+0.22m+0.025m²)(1+0.08max(0,m-8)²)(1+0.22u)，Boss生命乘(1+0.025m+0.0015m²)(1+0.22u)；伤害乘(1+0.035m+0.0015m²)(1+0.12u)');p.write_text(s,encoding='utf-8')
(root/'DISTRIBUTION.txt').write_text('''四季同行 1.9.0 · Windows 64位免安装版

完整解压后双击“四季同行.exe”，再点击“打开本机营地”。不要只复制EXE，旁边资源与运行库必须保留。

'''+notes+'''
四张地图拼成4800×3200超大地图：左上春、右上夏、右下秋、左下冬。中央营地购买头、胸、腿、鞋、饰品、武器。重铸每件12金币，三次强化分别45/80/130金币，最高Lv.4。
每3分钟新增一只流程Boss，共8只，24分钟后全部登场；旧Boss不会消失，全部击败才通关。野外Boss不占这8只名额。
属性：破芽克春、寒潮克夏、燎原克秋、暖阳克冬。对普通怪无克制伤害12%，对Boss仅1%；匹配1至2件对Boss仍受额外75%抗性，3件起解除。对应一阶满套伤害390%、属性减伤75%。宠物遵循主人属性。
所有旅人存活且回到营地后才能开商店，交易时世界暂停。连续10秒未成功交易自动退出，20秒后可再进。金币与装备每局重置；结算铭文在局外培养角色，最高五星。
Q/E/R角色技、WASD移动、空格闪避、Esc休整。点击锁定并攻击倒地队友救援：首次200伤害，每倒一次增加100，第10倒封顶1100。活着的队友不受友伤。
角色、怪物和存活宠物互相碰撞。自己绿色血条、队友蓝色，灰色护盾在血条下方。普通蝙蝠持续3秒、无限穿透，长夜分支8/14/20秒；风灵召唤无数量上限，宠物死亡30秒复活，风旅者E立即复活并强化自己的全部灵宠。
联网使用20Hz增量状态、30Hz模拟，宠物与弹幕平滑显示。房主在启动器开启互联网联机，将链接和房间码给朋友；两人准备后开始。保持房主电脑与启动器运行。局域网可使用启动器显示的内网地址。
存档在AppData/Roaming/seasons-together/data，启动器可打开存档文件夹。发布包不包含私人存档。附带旧数值表仅供参考，修改Excel不会自动修改游戏。
''',encoding='utf-8')
p=root/'CONTRACT.md';s=p.read_text(encoding='utf-8').replace('1.8.0 implementation','1.9.0 implementation',1).replace('Starting personal gold420','Starting personal gold210').replace('Hostile flying projectiles multiply TTL by3 centrally; speed, damage and hit/boundary removal unchanged.','Hostile projectiles multiply speed by1+.025m+.0015m² and TTL by3/speedMultiplier; retain triple baseline range. Use swept collision for high-speed hits.');pos=s.index('\n')+1;s=s[:pos]+'''
Current 1.9 rules: startingGold210; only fieldBoss deaths create one coin pickup worth50, shared equally on pickup and independent of difficulty. Every60 active seconds spawns one persistent mini-type fieldBoss at a seeded random point in a random quarter, clear of camp and players. Field bosses have1800*(1+.35m) baseHP before difficulty/co-op and boss growth; they never advance scheduled boss progression. Eight three-minute phase bosses remain, no gold. Ordinary mobs retain XP/heal drops.
Growth m=min(24,floor(time/60)), u=max party mean paid ranks. Ordinary HP=(1+.22m+.025m²)*(1+.08max(0,m-8)²)*(1+.22u). Boss HP=(1+.025m+.0015m²)*(1+.22u). Damage=(1+.035m+.0015m²)*(1+.12u). Existing enemies preserve HP fraction as tiers change.
catalog.bestiary derives96 visual/stat entries from spawnEnemy; no instance IDs exposed in the guide or combat labels. Runtime IDs remain internal for networking/targeting. Shared canvas drawEnemy previews actual silhouettes; season tabs in menu/rest. attackSerial/attackSound synchronize player attack cues. CombatAudio handles4 simultaneous voices and90ms minimum spacing, saved mute/volume independent from music; paused/background cues disabled.
\n'''+s[pos:];p.write_text(s,encoding='utf-8')
