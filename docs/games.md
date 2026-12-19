# 游戏与互动作品上手指南

[返回仓库首页](../README.md) · [浏览游戏目录](../games/)

只想先玩一局，可以打开[像素算法小游戏](../games/pixel-algorithms/像素算法小游戏.html)。在 GitHub 上点击 HTML 文件链接会看到源码。请先把项目下载并解压，用浏览器打开本地文件。

- **直接打开网页**　[像素算法小游戏](#像素算法小游戏) · [弓索捷径](#弓索捷径) · [数字对决](#数字对决) · [取件码消消乐](#取件码消消乐)
- **启动本机服务**　[雨中磨坊](#雨中磨坊) · [四季同行](#四季同行)
- **编译或补齐资源**　[迷宫](#迷宫) · [劈山](#劈山) · [云钟山境](#云钟山境)
- **制作工具**　[劈山分镜与矢量绘制](#劈山分镜与矢量绘制) · [三作合集工具](#三作合集工具)

## 先找到仓库根目录

在资源管理器里打开能同时看到 `README.md` 和 `games` 的文件夹，右键选择「在终端中打开」。下文以 Windows 上的 PowerShell 7 为例。可以先运行以下命令，确认能列出 11 个项目目录。

```powershell
Get-ChildItem -LiteralPath '.\games' -Directory
```

- **中文路径**　保留路径两侧的半角引号和原文件名，尤其是空格和「·」。`games/` 下含中文的 `.ps1` 脚本均使用带 BOM 的 UTF-8，编辑时请保留这个编码。读写外部中文文件时，优先用 PowerShell 7。
- **键盘输入**　游戏里按字母键没反应时，先点一下画面，再切到英文输入。
- **文件写入**　安装依赖、编译和生成文件时请用可写的项目副本，逐行执行，遇到报错先停下。下文的界面与输出是按源码列出的预期结果。

## 直接打开网页

这四个项目都有独立 HTML，使用启用了 JavaScript 的新版 Edge 或 Chrome 即可。下面的命令每次选一条，在仓库根目录执行。也可以按链接中的路径找到本地文件并双击。

### 像素算法小游戏

```powershell
Invoke-Item -LiteralPath '.\games\pixel-algorithms\像素算法小游戏.html'
```

[游戏和算法源码](../games/pixel-algorithms/像素算法小游戏.html)都在同一页。用方向键或 WASD 移动绿色方块，让它与蓝色方块重叠。看到「按 E 互动」后按 E，从随机出现的三种运算里选一种。选好后查看计算结果，蓝色方块会换位置。初始数字是 10，选「+ 10 后 ÷ 2」时结果仍是 10。想改运算就找 `algorithmPool`。刷新会从 10 重新开始。

### 弓索捷径

```powershell
Invoke-Item -LiteralPath '.\games\bow-route\劈山·弓索捷径.html'
```

[弓索捷径试走页](../games/bow-route/劈山·弓索捷径.html)用来练跳台、下穿和乘索。按 A、D 移动，空格跳跃，空中再按一次可二段跳。在灯座前按 E，乘索时按空格松手。卡住时按 Q 回到最近的稳固落脚点，按 M 查看行程。页面关闭后进度清空。

这个版本用简化地形，Godot 工程见[劈山](#劈山)。[行走逻辑](../games/bow-route/源码/行走.js)和[画面绘制](../games/bow-route/源码/画面.js)分开保存。`源码/界面.html` 是模板，[重新打包](../games/bow-route/源码/打包.py)还需 Python 3 和缺失的 `资料/` 目录，里面应有 `乙案.json`、地图 CSV 和许可文件。

[路线复验脚本](../games/bow-route/复验.ps1)要求 PowerShell 7，默认还会读取归档未提供的 `运行记录/1218/P12/`。只想试走时直接打开上面的 HTML 即可。

### 数字对决

```powershell
Invoke-Item -LiteralPath '.\games\digit-duel\优化版\数字对决-优化版.html'
```

在[四位数人机对战页](../games/digit-duel/优化版/数字对决-优化版.html)开始前，先在纸上写一个四位数，可以重复，也可以用 0 开头。在「你的猜测」中用**半角数字**猜电脑的数。轮到电脑猜时，点选数字和位置都对的位数。例如你写了 `0012`，电脑猜 `0312`，就选 `3`。记录区会更新猜测和候选数。终局输入纸上的数复核，复核通过才计入正式战绩。

- 研究算法可从 [Node.js 选数逻辑](../games/digit-duel/core.cjs)、[C++ 求解器](../games/digit-duel/优化版/solve.cpp)和[预计算决策树](../games/digit-duel/优化版/tree.txt)入手。[日志复现脚本](../games/digit-duel/run.cjs)缺同目录的 `game.json`，[网页构建脚本](../games/digit-duel/优化版/build.cjs)缺 `备份/digit-duel.html`。
- Android 目录保留了 [2.0 网页](../games/digit-duel/Android/assets/index.html)、[2.1 网页](../games/digit-duel/Android/v21/assets/index.html)和 [2.2 分享版](../games/digit-duel/Android/v21/share/assets/index.html)。归档缺少 `build/resources.zip` 和 `build/dex/classes.dex`，也没有现成的 APK。打包需备好这些输入、签名配置、Node.js、JDK、Android SDK 36 和 Build Tools 36.0.0。
- [2.1 打包脚本](../games/digit-duel/Android/v21/build.ps1)用 UTF-8 读取应用清单，直接更新普通图标和圆形图标的属性，重复处理同一份清单不会追加同名属性。生成图标还需 Python 和 Pillow。[2.2 分享版脚本](../games/digit-duel/Android/v21/share/build.ps1)会读取上一级的 `AndroidManifest.xml`，没有指定读取编码。建议用 PowerShell 7，以便保留中文应用名。它还需要 2.1 生成的 `icons.zip`。

### 取件码消消乐

```powershell
Invoke-Item -LiteralPath '.\games\pickup-match\取件码消消乐-Neon版.html'
```

[Neon 版](../games/pickup-match/取件码消消乐-Neon版.html)和[优化版](../games/pickup-match/取件码消消乐-优化版.html)都是取件清单。先试着点示例项右侧的对勾，查看「已取」数量。再点「添加取件码」，手动填一条测试码。首次添加会替换示例，图片识别结果也可以手动改。

清单保存在当前浏览器，不同文件之间不一定共享记录。换设备、移动 HTML 或清理浏览器数据前，请在设置里点「导出清单备份」。备份内含取件码，请妥善保管。

[Neon 界面源码](../games/pickup-match/Neon/src/)供修改参考，[Python 打包脚本](../games/pickup-match/Neon/package.py)还要读取归档未提供的 `output/` 中的脚本、字体和识别模型。[Neon 复验脚本](../games/pickup-match/Neon/verify-release.ps1)还依赖缺失的 `Neon/photo_test.py`，不影响打开现有网页。

## 启动本机服务

先装好 Node.js。下面两个项目都要保持终端运行，退出时回到终端按 Ctrl+C。只关闭浏览器标签页会让服务继续运行。

### 雨中磨坊

[第一章网页](../games/rainy-mill/source/index.html)的标题是「雨夜磨坊」。它通过浏览器模块加载 3D 场景，需要支持 WebGL 的浏览器。Three.js 已放在 `source/vendor/`，直接用[本机服务器](../games/rainy-mill/tools/serve.mjs)预览，无需先安装 npm 依赖。

```powershell
node '.\games\rainy-mill\tools\serve.mjs' 8137
```

在浏览器打开 `http://127.0.0.1:8137/`，点「走入雨夜」。用 WASD 移动、拖动鼠标环视、按 E 互动。跟着左上角的任务提示探索，在右侧核对三条线索，让水车重新转起来。若提示 `EADDRINUSE`，把命令和网址中的 `8137` 一起换到空闲端口。直接双击 `source/index.html` 可能只出现标题页。

**截图和录制（可选）**　[流程检查](../games/rainy-mill/tools/smoke.mjs)与[录制工具](../games/rainy-mill/tools/record.mjs)支持中文和带空格的目录。两个脚本固定访问 `127.0.0.1:8137`，请让服务在 8137 端口保持运行。另开一个终端，回到仓库根目录，使用 Node.js 20 或更高版本和 npm。首次使用需安装工具依赖和 Chromium。

```powershell
$tools = '.\games\rainy-mill\tools'
npm.cmd --prefix $tools ci
& "$tools\node_modules\.bin\playwright.cmd" install chromium
npm.cmd --prefix $tools run smoke
npm.cmd --prefix $tools run record
```

`smoke` 会自动操作页面并把截图写进 `tools/shots/`。只需要截图时可跳过最后一行。`record` 会将视频写进 `tools/video/`，并在 `tools/` 下保存封面 `cover_raw.png` 和记录视频位置的 `video_path.txt`。再次运行前请保存想保留的同名文件。

### 四季同行

这是支持单人和同机双人的动作游戏。合集标为 14.1，[网页应用的版本](../games/seasons-together/source/app/package.json)是 2.1.0。准备 Node.js 22 或更高版本和 npm。归档没有附带 `node_modules`。第一行用 `--prefix` 把 `ws` 安装到应用目录，首次安装通常需要联网。后两行检查并启动[演示服务](../games/seasons-together/demo.mjs)。

```powershell
npm.cmd --prefix '.\games\seasons-together\source\app' install --no-package-lock
node '.\games\seasons-together\demo.mjs' --check
node '.\games\seasons-together\demo.mjs' --open
```

第二行检查首页和客户端资源，检查通过时会显示 `PASS` 并退出。第三行启动的服务会持续运行。没有自动打开网页时，复制终端显示的完整 `127.0.0.1` 地址，端口会变化。演示版和开发版都只接受本机连接。

- **单人**　选角色，点「单人挑战」→「舞台演示」→「简单」→「单人出发」。这局时长 3 分 30 秒。用 WASD 移动，鼠标瞄准，Q、E、R 放技能，空格闪避。
- **同机双人**　用两个独立标签页打开同一演示地址，各选「双人组队」。一方创建房间，另一方输入房间码加入，双方准备后由房主出发。
- **保留进度**　关闭演示标签页会失去临时身份。需要存档时，另用 `node '.\games\seasons-together\dev.mjs' --open` 启动[开发版](../games/seasons-together/dev.mjs)。数据写到项目下的 `local-09/`。两人使用开发版时分开使用普通窗口与无痕窗口。更多操作见[游玩说明](../games/seasons-together/使用说明.md)，其中提到的便携包和运行环境不在这里。

## 编译或补齐资源

### 迷宫

想用中文界面，选 [Windows 图形版源码](../games/maze/源码_图形界面版/迷宫游戏_图形界面版.cpp)。用 Visual Studio 安装程序添加「使用 C++ 的桌面开发」和 Windows SDK。从开始菜单打开 **Developer PowerShell for Visual Studio**。输入 `Set-Location -LiteralPath` 和一个空格，接着粘贴带引号的仓库根目录路径，按回车后再编译。

```powershell
$src = '.\games\maze\源码_图形界面版\迷宫游戏_图形界面版.cpp'
$libs = 'user32.lib', 'gdi32.lib', 'comctl32.lib'
cl.exe /std:c++17 /utf-8 /EHsc $src /Femaze-gui.exe $libs /link /SUBSYSTEM:WINDOWS
.\maze-gui.exe
```

编译后在根目录启动 `maze-gui.exe`。在中文窗口中点「随机生成」，用方向键或 WASD 移动。按 H 看下一步提示，F 看深度优先搜索过程，G 自动寻路。到出口后可以对照实际步数与最短步数。

[Visual Studio 解决方案](../games/maze/visual-studio/migong.sln)只包含英文控制台版，使用 C++17、v142 工具集和 Windows 10 SDK。打开后按 Ctrl+F5。也可以单独编译[控制台单文件源码](../games/maze/实验三_迷宫游戏_源码.cpp)。

第一次看到 `Input rows and columns` 时，按下面的顺序输入，每行按一次回车。

```text
8 8
1
42
2
```

这会生成 8×8 迷宫，随机种子是 42。最后的 `2` 选择自动求路，查看 `Path steps` 和坐标序列。回到菜单后输入 `1` 手动玩，每次输入一个小写 `w`、`a`、`s` 或 `d` 再回车。`h` 提示，`q` 退回菜单，`0` 退出程序。

### 劈山

[劈山 14.1](../games/pishan/README.md)是横版探索游戏，包含地图、战斗、剧情和存档。按项目说明使用 Godot 4.7.2 标准版。

1. 先看[地图素材清单](../games/pishan/assets/map/mossy-cavern/art-manifest.json)的 `runtime_assets`。归档保留了导入设置，缺少 8 张原图。请从有权使用的原工程补回 `games/pishan/assets/map/mossy-cavern/`，保留原文件名，参见[素材说明](../games/pishan/notices/Mossy-Cavern.txt)。
2. 用 Godot 项目管理器导入 `games/pishan/` 下的[项目文件 project.godot](../games/pishan/project.godot)。等待资源导入完成后按 F5，启动的是[旅程主场景](../games/pishan/maps/painted_session.tscn)。
3. 标题菜单可进入「操作设置」。A、D 移动，空格跳跃，E 互动，M 查看路线，Tab 打开旅程。**编辑器与成品共用存档**，有旧进度时选「继续旅程」。确认开启新旅程会覆盖旧进度。

缺少的文件是 `column.png`、`edge.png`、`fern.png`、`hanging.png`、`rock-edge.png`、`rock.png`、`stalk.png` 和 `stone-fill.png`。同名的 `.png.import` 只记录导入方式。暂时没有素材时，可先用[弓索捷径](#弓索捷径)练习跳跃。

### 云钟山境

这是 3D 山寺漫游。优先看[轻行版工程说明](../games/yunzhong/轻量优化/工程说明.md)和[轻行版构建脚本](../games/yunzhong/轻量优化/源码/build.cjs)。目录里的 `源码/index.html` 含模型和脚本占位符，游玩入口要先构建生成。

**先补解码模块。** 轻量优化目录保留了两份 GLB 模型、六张贴图、`levels.json` 和 `rocks.json`。[场景代码](../games/yunzhong/轻量优化/源码/scenery.js)还直接导入 `games/yunzhong/轻量优化/构建工具/meshoptimizer/meshopt_decoder.mjs`。归档缺少这个目录，`npm ci` 只安装锁定的 Three.js、esbuild 及其依赖。请先恢复原工程配套的 `构建工具/meshoptimizer/`。

准备 Node.js 和 npm，补齐后再运行以下命令。

```powershell
$src = '.\games\yunzhong\轻量优化\源码'
npm.cmd --prefix $src ci
npm.cmd --prefix $src run build
Invoke-Item -LiteralPath '.\games\yunzhong\轻量优化\双击游玩.html'
```

构建成功后用支持 WebGL 的浏览器点「入山」，WASD 行走，拖动鼠标环视，G 引路，E 敲钟。重新生成网格数据还需原高模全景 GLB，普通构建可沿用现有数据。

另外三个目录用于研究不同版本。它们各自按相对路径查找素材。

- [基础版](../games/yunzhong/基础版/源码/build.cjs)缺本版 `模型/山中坐像.glb`。
- [高模版](../games/yunzhong/高模版/源码/build.cjs)缺本版坐像、古钟模型和岩石材质。
- [行走版](../games/yunzhong/行走版/源码/build.cjs)还缺 `源码/levels.json`、`源码/rocks.json` 和解码模块。脚本备用路径指向 `云钟山境-高模/模型`，归档中的 `高模版` 目录也没有这些模型。

## 制作工具

### 劈山分镜与矢量绘制

先读[十九章剧本](../games/pishan-storyboard/制作/剧本.md)，再用[分镜数据](../games/pishan-storyboard/制作/story.json)查对应镜号。以下两个示例用 Python 3 标准库即可，输出都在仓库根目录。

**生成可检索的导演手册。** [生成器](../games/pishan-storyboard/制作/导演手册生成器.py)会替换同名输出，请先选一个尚未使用的文件名。

```powershell
$dir = '.\games\pishan-storyboard\制作'
python -B -X utf8 "$dir\导演手册生成器.py" "$dir\story.json" '.\导演手册.html'
```

生成后，终端应显示 `126 镜` 和文件名。用浏览器打开 `导演手册.html`，按章节和镜号查找镜头。

**导出一镜画格。** [画格导出脚本](../games/pishan-storyboard/矢量绘制/导出画格.py)读取矢量绘制目录下的镜表。镜号 `1706` 长 8 秒，按每秒 12 幅计算，应在新目录 `1706-SVG/` 中得到 `0000.svg` 至 `0095.svg`。再次导出时用 `--output` 指定另一个新目录。

```powershell
python -B -X utf8 '.\games\pishan-storyboard\矢量绘制\导出画格.py' 1706
```

[接片脚本](../games/pishan-storyboard/接片.py)依赖 Python 3.10 或更高版本、FFmpeg 和 FFprobe。即使只做素材检查也要有 `无字幕版.mp4` 和 `声音/全片.wav`。归档未提供这两份文件，也缺默认合成全片所需的字幕和题字图。

### 三作合集工具

[合集目录](../games/trilogy-tools/)保存启动器、画册和复拍脚本。先根据想做的事选入口。完整游戏、便携启动文件和录好的影片要另备。

**编译 Windows 启动器。** [构建脚本](../games/trilogy-tools/山行三作-启动器源码/build.ps1)使用 64 位 Windows 的 .NET Framework 4.x、C# 编译器和 WPF。它会先编译并运行图标生成器，再在启动器源码目录写入 `开始游戏.exe`。

```powershell
& '.\games\trilogy-tools\山行三作-启动器源码\build.ps1'
```

[启动器入口清单](../games/trilogy-tools/山行三作-启动器源码/src/Launcher.cs)按合集目录寻找 `劈山/劈山.exe`、`四季同行/四季同行.cmd`、`四季同行/四季同行-存档版.cmd`、`云钟山境/双击游玩.html` 和 `看游戏.html`。仅生成启动器仍会提示缺少对应文件。预览图另放在 `实机画面/`。

**阅读画册和复拍脚本。** 下面的工具都需要配套输入。想直接玩游戏，可转到[劈山](#劈山)、[四季同行](#四季同行)或[云钟山境](#云钟山境)。

- [画册生成器](../games/trilogy-tools/山行三作-画册源码/生成.py)用 Python 3 合并模板、样式和交互脚本。缺同目录的 `试弓实测.json`，无法生成 `看游戏.html`。
- 劈山复拍需 Windows、Python 3.11 或更高版本、Godot、FFmpeg 和 FFprobe。[六镜复拍](../games/trilogy-tools/劈山14.1-六镜复拍脚本/复拍.ps1)需用 `-MainPack` 提供匹配的 EXE 或 PCK，用 `-Godot` 指定引擎，目标是 `动作实拍.mp4` 和 `验收.json`。[古道四镜](../games/trilogy-tools/劈山14.1-古道复拍脚本/offline.py)还缺 `sha256.json` 和 `shots.json`，检查阶段就会读取它们。
- [四季同行复拍](../games/trilogy-tools/四季同行-复拍脚本/shoot.py)需要匹配的 14.1 应用、Node.js、Python、Playwright 与 Chromium、NumPy、Pillow、FFmpeg 和 FFprobe。缺少 `141原件.json`，无法核对原件并生成实战视频。
