export const equipment = [
  {id:'prism',slot:'weapon',name:'穿星棱镜',icon:'✧',price:120,description:'星弹、风刃与散影镖额外贯穿一个敌人，弹道呈金色辉光。'},
  {id:'frostSeal',slot:'weapon',name:'霜纹刻印',icon:'❄',price:200,description:'技能命中附带短暂减速，命中处绽开冰晶。'},
  {id:'emberCore',slot:'weapon',name:'余烬晶核',icon:'✹',price:240,description:'四位角色主动技能的伤害提高 25%，适合专注主动技能的路线。'},
  {id:'mossCloak',slot:'armor',name:'苔纹披风',icon:'◈',price:160,description:'每 12 秒抵挡一次伤害；护罩破裂时有独立反馈。'},
  {id:'windBoots',slot:'armor',name:'归风长靴',icon:'➶',price:220,description:'闪避起点留下短暂霜风，减速追来的怪物。'},
  {id:'thornVest',slot:'armor',name:'荆棘软甲',icon:'♜',price:240,description:'最大生命增加 24；受到攻击时，对身边敌人反击 18 点伤害。'},
  {id:'gatherPendant',slot:'charm',name:'拾光坠',icon:'◇',price:100,description:'扩大经验、金币与治疗道具的吸取范围。'},
  {id:'kinBranch',slot:'charm',name:'共生枝',icon:'✿',price:180,description:'释放角色主动技时，为附近另一名存活玩家恢复 12 生命，至多每 6 秒触发一次。'},
  {id:'hourglass',slot:'charm',name:'晨露沙漏',icon:'⌛',price:260,description:'三个角色主动技能的冷却时间缩短 15%。'}
];

export const characters = [
  {id:'shade',name:'影猎',role:'男性弓箭手 · 远程 · 身法与连射',ability:'影步',cooldown:4,
    description:'男性弓箭手，自动射出速度为基础移速3.1倍、留场4秒且无限穿透的穿影箭；主动以影步拉开距离、连发三箭标记目标，并可用箭幕抵挡近身威胁。',
    abilities:[
      {slot:'primary',name:'影步',icon:'➶',cooldown:4,description:'朝移动方向迅速侧步 230 距离，途中射出的箭命中会标记目标；留下短暂诱饵吸引普通怪。'},
      {slot:'secondary',name:'三连箭',icon:'➶',cooldown:2.5,description:'沿瞄准方向齐射 3 支箭；每支箭可穿透多个目标并留下影印，追猎路线可增加箭数与穿透。'},
      {slot:'utility',name:'箭幕护身',icon:'⌁',cooldown:6,description:'展开 3 秒箭幕，吸收伤害并对贴近的敌人反击。'}
    ],
    paths:[
      {id:'hunt',name:'追猎',icon:'✦',description:'强化影步突进与远程齐射，适合主动追击。',levels:['影步伤害 +30%；三连箭变为 5 支、伤害 +20%。','影步伤害 +60%；箭伤 +40%，每支再贯穿一个敌人。','影步伤害 +90%；齐射增至 7 支、伤害 +60%；箭幕反击也随路线增强。']},
      {id:'watch',name:'守望',icon:'◈',description:'强化诱饵、箭矢打断与箭幕护盾，适合救援和控场。',levels:['诱饵持续 3.5 秒；箭矢短暂定身；箭幕护盾升至 54 点、持续 4 秒。','诱饵持续 4.5 秒；箭矢定身更久；箭幕护盾 72 点、持续 5 秒，反击范围扩大。','诱饵持续 5.5 秒；箭幕护盾 90 点、持续 6 秒，反击范围达 180。']}
    ]
  },
  {id:'bloom',name:'花医',role:'治疗 · 控场 · 接力',ability:'花庭绽放',cooldown:5.5,
    description:'自动在目标脚下种下持续伤害的花，可升级花朵范围或同时留场数量。主动展开花庭治疗并短暂打断普通怪、投出减速花种、为队友加上花瓣护盾。',
    abilities:[
      {slot:'primary',name:'花庭绽放',icon:'✿',cooldown:5.5,description:'展开 5 秒花庭，每 0.65 秒为范围内队友恢复 5 点生命，并使普通怪减速并短暂打断；影猎穿过可形成花影回廊。'},
      {slot:'secondary',name:'花种弹',icon:'❋',cooldown:3,description:'按当前瞄准方向或最近敌人投出花种，命中后在 95 范围内造成基础 67.6 点伤害并减速；无目标时朝面向投掷。荆棘路线留伤害区，繁花路线治疗范围内队友。'},
      {slot:'utility',name:'花瓣护盾',icon:'❀',cooldown:6.5,description:'为自己和 240 范围内队友提供 4 秒、30 点护盾；同类护盾不叠加，护盾耗尽或时间结束后消失。'}
    ],
    paths:[
      {id:'thorns',name:'荆棘',icon:'♧',description:'花庭增加持续伤害，花种强化爆发，护盾获得反击。',levels:['花庭每次脉冲造成 10.4 伤害；花种伤害 +30%、范围增大；花瓣护盾获得反击。','花庭脉冲伤害 15.6；花种伤害 +60%，留下 2 秒荆棘区；护盾反击更强。','花庭脉冲伤害 20.8；花种伤害 +90%，荆棘区持续 3 秒；护盾反击再次强化。']},
      {id:'verdant',name:'繁花',icon:'✿',description:'扩大持续治疗，花种兼顾治疗，强化全队护盾。',levels:['花庭扩大、持续 6 秒，每次治疗 7；花种爆裂可治疗队友 18；护盾升至 44 点。','花庭持续 7 秒，每次治疗 9；花种治疗 24；护盾 58 点、持续 6 秒。','花庭持续 8 秒，每次治疗 11；花种治疗 30；护盾 72 点、持续 7 秒、施放时治疗队友 12。']}
    ]
  }
];

characters.push({id:'gale',name:'风伴',role:'召唤 · 强化',ability:'归队',cooldown:2.5,
 description:'普攻释放追踪蝙蝠，最多召来 3 只风灵，与小火龙和大狗一起战斗，召回、治疗并强化自己的宠物。',
 abilities:[
 {slot:'primary',name:'归队',icon:'〰',cooldown:2.5,description:'召回自己所有存活宠物到身边并令它们立即准备攻击；身边 155 范围造成 23.4 点伤害并击退普通敌人。'},
 {slot:'secondary',name:'强化',icon:'✧',cooldown:10,description:'立即满血复活自己的所有死亡宠物，并治疗存活宠物 100 点生命；10 秒内，所有自有宠物的伤害和最大生命提高 50%。'},
 {slot:'utility',name:'唤灵',icon:'❋',cooldown:15,description:'每次召来 1 只新的永久风灵，最多 3 只；每只风灵生命为自身最大生命的 135%，死亡 30 秒后复活。新召唤不重置旧风灵的血量或复活计时。'}],
 paths:[
 {id:'tempest',name:'御风兽群',icon:'✦',description:'提高自己所有宠物的伤害。',levels:['宠物伤害 +10%。','宠物伤害 +20%。','宠物伤害 +30%。']},
 {id:'renewal',name:'复苏之风',icon:'❀',description:'缩短E强化冷却并提高宠物治疗量。',levels:['E冷却8.5秒；治疗125生命。','E冷却7秒；治疗150生命。','E冷却5.5秒；治疗175生命。']}]});
characters.push({id:'blade',name:'刀客',role:'近战 · 锁敌追击 · 单人生存',ability:'回风斩',cooldown:3,
 description:'点击敌人即可锁定并自动贴近挥刀，普攻横扫身边敌群；主动技兼顾清场、追击与格挡，适合单人直面敌潮。',
 abilities:[
 {slot:'primary',name:'回风斩',icon:'刃',cooldown:3,description:'横扫125范围敌人并击退普通怪，适合被包围时打开缺口。'},
 {slot:'secondary',name:'踏叶追锋',icon:'➶',cooldown:3.5,description:'向锁定或最近敌人突进最多 300 距离，沿途造成基础 58×技能倍率伤害，并获得 0.65 秒无敌。'},
 {slot:'utility',name:'守势反刃',icon:'盾',cooldown:6,description:'获得 42 点护盾，持续 3 秒；受击时反击 135 范围内敌人，基础造成 18×技能倍率伤害，并立即恢复 10 点生命。'}],
 paths:[
 {id:'duelist',name:'孤锋',icon:'✦',description:'强化贴身爆发和追击频率。',levels:['刀击与主动伤害 +20%，追锋冷却缩短0.5秒。','刀击与主动伤害 +40%，回风斩范围扩大。','刀击与主动伤害 +60%，追锋冷却再缩短0.5秒。']},
 {id:'bulwark',name:'镇守',icon:'◈',description:'强化护盾、回复与控场，容错更高。',levels:['守势护盾 +20、治疗 +8，回风斩击退增强。','守势护盾 +40、治疗 +16，格挡时间延长。','守势护盾 +60、治疗 +24，回风斩短暂定身普通怪。']}]} );
export const petBranches=[
 {id:'dragon',name:'小火龙',icon:'♨',description:'召唤1只小火龙；5级成长中体型、生命、伤害和火焰范围逐渐增加。'},
 {id:'dog',name:'大狗',icon:'🐕',description:'召唤大狗；每升级增加1只，最多5只；生命与伤害也小幅提升。'}];

const rows = [
  ['芽跃灵','leaper','grunt fast charger','跃入预警圆圈，落地冲击','芽冠猎手','林径老树'],
  ['花粉蝶','sprayer','grunt ranged bomber','三束花粉呈扇形飞散','花粉织者','百花庭主'],
  ['苔镜狙手','sniper','tank warden ranged','直线蓄力后射出高速光刺','断碑石像','苔镜巨像'],
  ['古樱孢母','splitter','hexer charger summoner','倒下后分裂为三只不掉奖励的幼体','枝冠侍从','古樱守望者'],
  ['流萤游侠','orbiter','fast ranged hexer','绕侧面游走并发射交叉弹','萤岸钳卫','流萤巨螯'],
  ['烈日沙蝎','trap','tank bomber charger','在目标周围埋下两处延迟爆点','砂脊巨蜥','沙洲日轮'],
  ['焰环祭司','spiral','warden ranged summoner','旋转弹环向四周扩散','熔火祭守','熔火神像'],
  ['余烬羽医','healer','hexer charger tank','周期治疗附近普通怪，优先处理','灼翼近卫','赤焰炎龙'],
  ['金叶镰蝠','orbiter','fast bomber ranged','侧绕后抛出交错叶刃','古道叶兽','金叶骑士'],
  ['夜市瓜童','splitter','bomber summoner grunt','分裂成追击幼体，打断行进路线','灯笼卫长','夜宴南瓜王'],
  ['暮色鸦眼','sniper','warden ranged hexer','预警后发射两束狙击暗羽','墓园守望','暮鸦领主'],
  ['祭坛荆医','healer','tank hexer charger','持续为护卫提供治疗支援','丰收祭司','枯林鹿王'],
  ['跃雪狐','leaper','fast charger grunt','跃入雪圈，落地短暂减速','雪松兽卫','初雪巨狼'],
  ['冰镜铃灵','spiral','ranged warden bomber','慢速冰弹形成旋转封路环','冰湖行者','冰镜女王'],
  ['长夜霜蛛','trap','hexer summoner fast','双重雪印延迟炸开，封住退路','古堡门卫','长夜摄政'],
  ['王冠雪鸮','sprayer','warden ranged charger','五束冰羽扇形散射','王冠守卫','永冬之王']
];
export const encounters = rows.map(([name,style,roster,description,miniBoss,boss],id)=>({
  id,featured:{id:`stage-${id}-special`,name,style,description},roster:roster.split(' '),miniBoss,boss,
  description:`${name}出没 · ${description}`
}));
export const careerThreshold = level => 180 + level * 120;
