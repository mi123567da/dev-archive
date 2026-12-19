# 美术资源与来源

## 1.11.2 新增与纠正（2026-09-22）

| 资源 | 生成方式 | 用途 / 说明 |
| --- | --- | --- |
| `public/assets/final-boss-frames.png` | 内置 ImageGen，以既有四季怪物图集为画风和进化关系参考 | 春季花木守护者、夏季熔岩龙、秋季丰收菌冠王、冬季冰晶雪鸮四个最终 Boss；冬季明确禁止狼/犬特征 |
| `public/assets/wind-spirit-frames.png` | 内置 ImageGen，原创提示词 | 风灵悬浮、上下浮动和施法四帧；替代原 Canvas 几何球 |
| `public/assets/companion-dog-frames.png` | 内置 ImageGen，原创提示词 | 真正的宠物大狗待机、步态与扑咬四帧；与 Boss 资源完全分离 |
| `public/assets/camp-landmark.png` | 内置 ImageGen，原创提示词 | 中央营地商棚、篝火、锻造台透明位图地标 |
| `public/assets/ui-icons.png` | 内置 ImageGen，原创提示词 | 营地、集合、菜单、商人、锻造五格透明图标 |

最终 Boss 图集使用四个等宽单元格，保持同一落脚线和接近的视觉质量。春、秋最终形态分别沿用花木/菌冠与南瓜灯特征；冬季沿用小雪鸮和冰法师的羽毛、冰晶冠与鸟爪，不再使用狼形。风灵图集为一行四格、真实透明背景，不含文字、边框或场景。

此前误用于冬季 Boss 的冰犬资源已退出运行时，作为弃用参考移至 `docs/art-references/retired-ice-guardian-dog-frames.png`，不会打入游戏资源映射。

## 1.11.1 新增（2026-09-22）

| 资源 | 生成方式 | 用途 / 说明 |
| --- | --- | --- |
| `public/assets/small-monster-frames.png` | 内置 ImageGen，以 1.11.0 怪物图集第一行为身份参考 | 春季苔藓怪、夏季火蜥、秋季蘑菇人、冬季雪鸮各四帧，共 4×4 透明图集 |

PNG 检查为透明 RGBA。运行时按单元格读取 alpha 边界并切帧；普通小怪使用待机、左右步态与攻击帧。小怪最终提示词要求四行分别对应四季角色、四列对应待机/左步/右步/攻击，真实透明背景、无文字、无边框且角色不得跨格。

## 1.11.0 新增（2026-09-21 至 2026-09-22）

| 资源 | 生成方式 | 用途 / 说明 |
| --- | --- | --- |
| `public/assets/heroes-redrawn.png` | 内置 ImageGen，参考项目已有三名角色图 | 影、花、风三名角色统一透明图集，保留银发、服装与配色 |
| `public/assets/monsters-redrawn.png` | 内置 ImageGen，原创提示词 | 四季 × 普通/施法/重型三层级透明图集；通过程序类型表覆盖全部生产怪 |
| `public/assets/dragon-frames.png` | 内置 ImageGen，原创提示词 | 小火龙待机、两步行走、喷火攻击四帧透明图 |

运行时读取 alpha 边界并从共享图集裁切，不修改母图像素。怪物显示高度由代码中的固定等级表控制，保证普通怪 < 特殊怪 < 精英 < Boss；人物、怪物和幼龙按移动/攻击角度翻转。

小火龙最终提示词要求：一行四格、角色造型完全一致、橙黄色梨形身体、奶油色腹部和口鼻、短腿小翼、尾焰，依次为待机、左右步态和短距离喷火；真实透明背景，无文字、边框、地面或额外角色。

## 已使用素材

| 资源 | 来源 | 用途 / 权利说明 |
| --- | --- | --- |
| `public/assets/hero-shade-reference.jpg` | 用户提供的 `37C4079692DB8C3B47B2A3471577BC3C.jpg` | 黑斗篷银发主角原参考；保留原始图像，原始权利归原权利人 |
| `public/assets/hero-bloom-reference.jpg` | 用户提供的 `FCCCF566775908229AB31C3ECDAF304C.jpg` | 银发花冠主角原参考；保留原始图像，原始权利归原权利人 |
| `public/assets/hero-shade.png` | 内置 ImageGen 根据用户参考创作，2026-09-10 | 忠实Q版全身精灵；1254 × 1254 真透明 RGBA |
| `public/assets/hero-bloom.png` | 内置 ImageGen 根据用户参考创作，2026-09-10 | 忠实Q版全身精灵；1254 × 1254 真透明 RGBA |

所有生成均使用内置 ImageGen，未使用外部 API 或 CLI。生成图不标为第三方 CC0。原参考中的角色造型未重新宣称版权归属。

## 校验与集成

已查看两张原参考图，生成后目视检查服装、发色、花冠、全身构图与轮廓。最终 PNG 检查为 `Format32bppArgb`，左上角 alpha 为 0。黑斗篷第一次结果为不合格的棋盘格背景，通过内置 ImageGen 定向编辑获得真实透明图；不合格图不进入项目。未使用脚本抠图、去背景或修改图像像素。

`public/assets/manifest.json` 包含图像尺寸、透明通道与非透明主体 bounds，供 Canvas 从原图直接裁绘。黑斗篷 bounds 为 (344, 6, 607, 1244)，花冠 bounds 为 (190, 32, 926, 1199)。这些 bounds 为读取 alpha >= 32 像素所得，不修改原 PNG。

## 已查阅但未引入的网络素材

2026-09-10 查阅 [Kenney Tiny Dungeon](https://kenney.nl/assets/tiny-dungeon) 与 [Kenney Roguelike/RPG pack](https://kenney.nl/assets/roguelike-rpg-pack)。官方页面均将资源许可标为 Creative Commons CC0。两者为 16 × 16 像素风，本作主角为手绘风，因此当前未下载、未混用，也不存在第三方素材转授权声明。

## 最终生成提示词

### 黑斗篷主角初次生成（参考图驱动）

Use case: stylized-concept. Asset type: transparent full-body 2D game character sprite for a cooperative top-down roguelite. Input image: reference image for character identity and outfit, not background. Create exactly one faithful chibi full-body game sprite of this silver-haired hooded character, preserving charcoal black large hood and short cape, silver gray eyes, silver side-swept hair, muted gray-green robe with pale center panel, slim brown belts, black boots, calm neutral expression. Hand-painted anime fantasy style, clear thin dark outlines, soft shading, recognizable silhouette at small scale. Gently three-quarter front-facing view with a slight top-down angle, standing idle with both hands visible and feet separated. The entire body and hood fit inside the square canvas with ample empty padding. Scene/backdrop: genuinely transparent alpha background, no scenery, no ground, no checkerboard drawing. Keep face and clothing identity of reference, no new weapons, no text, no lettering, no border, no watermark. The figure should fill about 85 percent of the image height. Render as game-ready transparent PNG.

### 黑斗篷主角透明背景修正（采用的最终版本）

Use case: background-extraction. Edit target: the attached hooded character PNG. Change only the background. Remove ALL the gray and white checkerboard pixels completely and replace the entire background outside the character by TRUE TRANSPARENCY with alpha=0. Output must be PNG RGBA with actual transparent alpha channel, not RGB, not a checkerboard illustration, not an opaque white backdrop. Preserve exactly the existing whole silver-haired hooded chibi character, colors, face, outfit, shading, outlines, dimensions and placement. No ground, no shadow, no extra elements, no text. The finished character is to be drawn over dynamic game terrain; therefore no visible rectangle and no visible checkerboard may be present. Preserve the character pixels and only extract the background.

### 银发花冠主角（参考图驱动）

Use case: stylized-concept. Asset type: transparent full-body 2D game character sprite for a cooperative top-down roguelite. Input image: reference image for character identity and outfit, not background. Create exactly one faithful chibi full-body game sprite of this silver-haired blue-flower-crowned character, preserving long flowing pale silver hair, dark blue and white flower crown with golden side ornaments, blue eyes, white and very pale blue dress with wide sleeves, ornate golden collar and centered blue gemstone, pale bare feet with delicate golden anklets, calm gentle expression. Hand-painted anime fantasy style, clear thin dark outlines, soft shading, recognizable silhouette at small scale. Three-quarter front-facing view with a slight top-down angle, standing idle with both hands visible and feet separated. Whole body and crown fit in square canvas with padding, figure fills about 85 percent of image height. Output TRUE TRANSPARENT PNG RGBA with alpha=0 outside the figure. No backdrop, no opaque checkerboard illustration, no opaque white backdrop, no ground, no drop shadow. Keep the reference identity and outfit, no new weapons, no lettering, no text, no watermark, no extra person.


## 2026-09-11 音乐与怪物扩充

- `public/music.js`：本项目新编写的四季五声音阶动机、和弦进行、低音与轻打击乐，Web Audio 本地实时合成；未使用外部录音或商业曲目。音乐在用户手势后启动，有独立开关和音量。
- 冲锋怪、爆裂怪、召唤怪及其四季色彩、轮廓和预警由 `public/app.js` 的 Canvas 代码绘制，没有新增外部图片。

- 后续增加盾卫、缚藤术士、护盾弧线、缠绕/冲阵连线、花庭/回廊、残影和协作技图案，均使用 Canvas 代码绘制。人物沿用原 PNG，通过行走节奏、倾斜、轻微缩放与残像实现动作反馈；未宣称使用新绘制的逐帧动画素材。

## 2026-09-14 鼠标指针

- `public/assets/cursor-normal.png`（常态指针）与 `public/assets/cursor-aim.png`（瞄准准星）由用户提供的 `jimeng-…鼠标指针UI套件…png` 提取。该源图为 RGB、米色背景（约 250,245,239，非真正透明），通过边界洪泛抠出两个指针并转为 RGBA 透明背景；原始权利归原权利人。
- `public/assets/cursor-manifest.json` 记录两张图的尺寸与热点坐标（常态为箭尖、瞄准为十字中心），供 Canvas 定位绘制。游戏中鼠标悬停在敌人上时切换为瞄准准星，其余为常态指针。

## 2026-09-15 准星修复

- 旧准星裁剪范围错误，仅保留右半边，已替换。cursor-aim.png 使用内置 ImageGen 根据用户原图重新提取完整四叶准星，保留白色十字、中心圆与绿色光效，输出真正透明 RGBA；不再使用旧洪泛抠图结果。
- 新准星 1254 × 1254，热点 (626, 628)，与可见十字交点对齐。悬停敌人切换准星的行为沿用。

## 2026-09-15 独立首领配乐

public/music-score.js 包含4首季节曲、16关共32首独立首领旋律，public/music.js 使用 Web Audio 本地合成旋律、和弦、低音、鼓点与回声，无外部录音。精英/最终首领按关卡独立编排；切曲淡入淡出、击败后回季节曲，暂停降低音量、静音和后台隐藏遵循原设置。36首均通过浏览器离线音频渲染检查（非静音、数值有效、无削波）。

## 2026-09-16 风之旅者与宠物

- public/assets/hero-gale.png 直接使用用户文件夹提供的 7306ACE98D52E0D336F62F0B53ADBD40(1)(1).png，原始752×1340 RGBA，已目视检查并读取alpha主体范围(74,28,647,1240)，未修改图片像素。原始权利归原权利人。
- 小火龙、大狗、风之精灵、棱光射手、毒囊投手与对应攻击预警采用本项目Canvas绘制，沿用已有敌人的绘制方式。火龙体型随等级缩放、大狗增加实体数量。

## 1.5.0 四季大地图与营地
四区地形渐变、道路、季节植被、商人棚屋、锻造台、篝火及属性标记均以项目原有Canvas绘制方式实现；未引入外部图片或新的第三方模型。保留原有三名角色素材。

## 1.7.0 普攻特效
地面花朵、范围圆环、影弹与拖尾均由游戏现有Canvas绘制代码生成，无新增外部图片素材。
