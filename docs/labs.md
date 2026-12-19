# 实验与练习上手指南

[返回项目索引](../README.md) · [浏览全部实验](../labs/)

- **先看效果**　用浏览器打开[网页计数器](#网页计数器)、[单页主页](#单页主页)或[栈的演示](#栈的演示)。
- **练习编程**　从 [C 与 C++](#基础练习与复数计算器)、[C#](#四个控制台工程)、[数据结构](#数据结构)或 [MATLAB 音频](#声音合成与混音)选一项。
- **需要补文件**　[Godot 场景](#入门场景)缺贴图，[衍射微课](#衍射微课)缺时间轴和音频，[视频超分](#图像与视频超分辨率)需要自备图片并训练或补齐模型权重。

## 路径与中文显示

在本地打开含 `README.md` 和 `labs` 的仓库根目录。下面各节的 PowerShell 命令都从这里开始。网页链接在 GitHub 上显示源码，要体验交互，请用浏览器打开下载后的 HTML 文件。文中列出的输出供你按示例输入核对。

路径含中文或空格时保留命令中的引号。链接里的 `%20` 代表一个空格，输入本地路径时用实际空格，例如 `C sharp`。在 PowerShell 中查看 UTF-8 源码可用 `Get-Content -LiteralPath '文件路径' -Encoding UTF8`。

`labs/c-and-cpp` 中有 26 份旧源码可用 GBK 打开。若中文显示为乱码，先用编辑器的“通过编码重新打开”选择 GBK，避免直接保存乱码。也可在根目录使用 Python 3 预览转码清单。默认只预览，不写文件。

```powershell
python -X utf8 docs/prepare_labs.py
```

确认清单后，加上 `--output` 并指定一个尚不存在的新目录。工具仅把这 26 份 GBK 编码的 C/C++ 源码另存为 UTF-8，保留目录层次。原件不变，其余文件不会复制。

```powershell
python -X utf8 docs/prepare_labs.py --output "../实验 UTF8 副本"
```

新文件位于 `../实验 UTF8 副本/c-and-cpp/` 及其子目录。转码只改变编码，源码中的语法和逻辑问题仍要单独处理。

**源文件正常，终端却显示乱码时**，先确认终端字体支持中文。对于输出 UTF-8 的 C/C++ 程序，可先在同一终端运行 `chcp.com 65001`，再启动程序。切换终端编码不会改变源文件的编码。

## 网页计数器

[计数器源码](../labs/web/index.html)把样式和点击事件放在同一个文件里。用启用 JavaScript 的浏览器打开即可，无需安装包或启动服务器。

```powershell
Invoke-Item -LiteralPath '.\labs\web\index.html'
```

初始值是 `0`。点击两次“加 1”应显示 `2`，刷新后回到 `0`。要改成每次加 2，找到页尾的 `click` 处理函数，同时改掉按钮文字和算式。

## 单页主页

[响应式主页模板](../labs/homepage/index.html)演示页内导航、滚动效果和卡片布局。使用支持 JavaScript 和 `IntersectionObserver` 的现代浏览器，所需样式和脚本都在页面内。

```powershell
Invoke-Item -LiteralPath '.\labs\homepage\index.html'
```

点“查看示例”跳到“布局示例”。把浏览器窗口从宽屏缩到 900 像素以内，三张卡片应改为单列。联系区的按钮只会回到顶部，发布自己的主页前需自行填写链接。

## 基础练习与复数计算器

### 单文件练习

安装 GCC 并确认在 PowerShell 里可以调用 `gcc`，再编译 [Hello World](../labs/c-and-cpp/code/Hello%20World.c)。命令会在当前目录生成可执行文件，注意避开已有同名文件。

```powershell
gcc -std=c11 ".\labs\c-and-cpp\code\Hello World.c" -o ".\lab-hello.exe"
.\lab-hello.exe
```

预期打印 `Hello World`。替换源文件路径即可换题，每次只编译一题。试试[整数四则运算](../labs/c-and-cpp/code/整数四则运算.c)，输入 `7 2`，四行结果依次为 `9`、`5`、`14`、`3`。最后一项用整数除法，第二个数不能为零。[乘法口诀表](../labs/c-and-cpp/code/乘法口诀表.c)输入 `3` 后应输出三行，最后一项为 `3*3=9`。

[旧题集](../labs/c-and-cpp/devcpp练习/)混有草稿。以下三例适合先读代码。

- [质数判断函数](../labs/c-and-cpp/devcpp练习/f1求质数.c)缺少 `main`，循环变量 `i` 也未声明。
- [文件名带 111 的水仙花数草稿](../labs/c-and-cpp/devcpp练习/水仙花数%20%20%20111.c)有多余的右花括号，导致 `return` 落在函数外。
- [整数加法](../labs/c-and-cpp/devcpp练习/整数加法.c)虽然扩展名是 `.c`，内容却使用 C++，末尾还有无限循环。

### Windows 复数计算器

用 Visual Studio 打开 [ConsoleApplication1 解决方案](../labs/c-and-cpp/ConsoleApplication1/ConsoleApplication1.sln)。安装“使用 C++ 的桌面开发”、MSVC v142 和 Windows 10 SDK。[工程配置](../labs/c-and-cpp/ConsoleApplication1/ConsoleApplication1/ConsoleApplication1.vcxproj)使用 C++17 和 UTF-8，需要一起构建计算逻辑、控制台和窗口代码。

按 `Ctrl+F5`，在[控制台菜单](../labs/c-and-cpp/ConsoleApplication1/ConsoleApplication1/ConsoleApplication1.cpp)选 `2`，回车后输入半角表达式 `(1+2i)*(3-4i)`，预期得到 `11+2i`。选 `4` 可打开[桌面计算器](../labs/c-and-cpp/ConsoleApplication1/ConsoleApplication1/calculator_ui.cpp)，选 `0` 退出。窗口标题和部分错误提示使用英文，`division by zero` 表示除数为零。

## 四个控制台工程

[labs/csharp](../labs/csharp/) 下有四个独立的 C# 解决方案。Windows 上使用 Visual Studio，安装“.NET 桌面开发”和 .NET Framework 4.7.2 目标包。先打开第一个 `.sln`，按 `Ctrl+F5` 启动，确认环境可用后再换其他工程。

- [测试](../labs/csharp/repos/测试/测试.sln)打印 `hello`，按任意键结束。可从 [Program.cs](../labs/csharp/repos/测试/测试/Program.cs) 查看等待按键的语句。
- [Csharp 入门](../labs/csharp/vs/Csharp入门/Csharp入门.sln)打印 `Hello world!`，[入口](../labs/csharp/vs/Csharp入门/测试项目/Program.cs)中没有等待按键的语句。
- [C sharp 学习](../labs/csharp/C%20sharp/C%20sharp学习/C%20sharp学习.sln)读取年份。输入 `2000`，预期得到 `26`。[计算代码](../labs/csharp/C%20sharp/C%20sharp学习/Program.cs)固定使用 `2026`，跨年后仍按此值计算。
- [作业](../labs/csharp/C%20sharp/作业/作业.sln)用六组示例演示继承、重写、抽象类和接口等概念。对照 [Main 方法](../labs/csharp/C%20sharp/作业/Program.cs)看最后一组多态计算，三项薪资合计应为 `14400` 元。

只有“测试”附带 `App.config`。其余三个工程文件也列出了这个配置项。若打开时提示缺失，可在副本中从项目排除缺失项，或新建目标框架一致的控制台工程，复制对应的 `Program.cs`。

## 数据结构

### 栈的演示

[叠盘子学栈](../labs/data-structures/栈的原理.html)只需现代浏览器和 JavaScript。点“从空栈开始”，再点三次“入栈”，依次放入 A、B、C。“看栈顶”应看到 C，连续三次“出栈”的顺序应为 C、B、A。

```powershell
Invoke-Item -LiteralPath '.\labs\data-structures\栈的原理.html'
```

### C++ 控制台实验

每个 `.cpp` 都有自己的 `main`，用支持 C++17 的 G++ 单独编译。以中文菜单的[校园导游](../labs/data-structures/实验五_校园导游程序_源码.cpp)为例。

```powershell
$source = '.\labs\data-structures\实验五_校园导游程序_源码.cpp'
g++ -std=c++17 "$source" -o ".\lab-guide.exe"
.\lab-guide.exe
```

依次输入 `5`、`0`、`1`，每次按回车。程序应给出从 0 号地点到 1 号地点的最短路，示例图中的距离是 `570 m`。回到菜单输入 `0` 退出。

换题时把 `$source` 换成对应文件路径，另取输出文件名并运行新文件。英文提示中的 `Input` 表示输入，`Exit` 表示退出。

- [迷宫](../labs/data-structures/实验三_迷宫游戏_源码.cpp)先输入行列数 `2 2`，再选 `2` 手动录入矩阵。两行都输入 `0 0`，表示四格都是通路。选 `2` 自动寻路，预期看到 `Path steps=2`。
- [赫夫曼编码与译码](../labs/data-structures/实验四_赫夫曼编码及译码_源码.cpp)选 `1` 统计文本，输入 `ABBA` 建表。再选 `1` 编码，另起一行输入 `AB`。复制 `Bits=` 后的数字，选 `2` 译码并粘贴，应得到 `Text=AB`。程序按字节统计，中文字符可能对应多个字节。
- [魔王语言解释器](../labs/data-structures/exercises/项目2_魔王语言解释器.cpp)输入大写 `C`，应得到 `klm` 和“我爱学习”，输入 `q` 退出。[练习目录](../labs/data-structures/exercises/)中另有[迷宫](../labs/data-structures/exercises/项目3_迷宫游戏.cpp)、[赫夫曼编码](../labs/data-structures/exercises/项目4_赫夫曼编码及译码.cpp)和[校园导游](../labs/data-structures/exercises/项目5_校园导游程序.cpp)的独立版本。后者用英文菜单，地点编号为 0～9，中文菜单版为 0～15。

### Rust 桌面地图

[校园导游图形版](../labs/data-structures/campus-guide/src/main.rs)内置 95 个示例地点。准备 Rust、Cargo、系统链接器和图形桌面。首次构建需能获取 [Cargo.toml](../labs/data-structures/campus-guide/Cargo.toml) 列出的 `eframe`、`earcutr`、`rfd` 等依赖。

```powershell
$manifest = '.\labs\data-structures\campus-guide\Cargo.toml'
cargo run --locked --manifest-path "$manifest" -- --route 0 2
```

窗口应显示从 0 号地点到 2 号地点的路线和距离。点“保存 SVG 路线图”可选择导出位置。地图和距离仅供算法演示。[界面代码](../labs/data-structures/campus-guide/src/app.rs)只在 Windows 系统字体目录里尝试加载微软雅黑、黑体和宋体。若看到方框，请检查字体是否存在，其他系统需在副本中调整 `install_chinese_font` 的字体路径。

## 声音合成与混音

[音频目录](../labs/audio/)包含 7 个 MATLAB 脚本。请使用支持绘图和音频输出的 MATLAB 环境。脚本会清除工作区变量，部分任务还会播放声音，运行前先保存工作区、调低音量。将 MATLAB 的“当前文件夹”设为仓库根目录，在 MATLAB 命令窗口执行以下两行。

```matlab
cd(fullfile('labs', 'audio'))
task3_dtmf
```

[任务 3](../labs/audio/task3_dtmf.m)应播放按键音、绘制波形和频谱，并在当前目录写入 `phone_dtmf.wav`。其余脚本也在 `labs/audio` 中按文件名运行，省略 `.m`。重复运行前请留意同名输出会被覆盖。

- **无需外部音频**　[任务 1](../labs/audio/task1_tone.m)对比频率、响度和时长。[任务 7](../labs/audio/task7_melody.m)合成旋律，写入 `melody.wav`。
- **需要自备音轨**　[任务 2](../labs/audio/task2_read_music.m)读取 `bass.wav`。[任务 4](../labs/audio/task4_audio_info.m)还要同目录的 `drums.wav` 和 `guitar.wav`，用于比较三轨信息与波形。
- **剪辑与混音**　[任务 5](../labs/audio/task5_clip.m)绘制三轨前 5 秒的波形。[任务 6](../labs/audio/task6_mix.m)直接读取这三份原文件并输出 `mixed_0_5s.wav`。准备至少 5 秒、采样率和声道数一致的三轨音频，避免索引越界或混合错位。

[批处理函数](../labs/audio/run_student_batch.m)依赖未附带的 `work/student_code`、`work/batch_shim` 和 `outputs` 目录，默认中文字体名也是占位符。按上面的单项脚本体验即可。

## 入门场景

[Godot 工程](../labs/godot/project.godot)指定 Godot 4.5 和 Forward Plus 渲染器。[主场景](../labs/godot/node_2d.tscn)演示父子节点和两层 `Sprite2D`。工程缺少贴图原件，场景直接引用了缺失的 `.ctex` 缓存，附带的 `.import` 只记录导入参数。

1. 在工程副本中，用 Godot 项目管理器导入 `labs/godot/project.godot`。
2. 打开[节点脚本](../labs/godot/node_2d.gd)，将 `print` 缩进到 `_ready()` 内，与 `pass` 对齐并统一缩进字符。
3. 导入自己的图片，为两个精灵重新指定 `Texture`，并在项目设置中更换缺失的图标。若原场景无法打开，可新建 `Node2D` 场景，挂上改好的脚本后再添加精灵。
4. 按 `F6` 运行当前场景。先在“输出”面板核对脚本原文 `hello godat`，再检查图片是否显示。没有图片时仍可在新场景中验证脚本。

## 衍射微课

[制作版](../labs/diffraction/制作/render.py)和[课堂版](../labs/diffraction/课堂版/film.py)用晶体、波形和衍射斑点演示布拉格定律。目录中只有 Python 源码，两个版本所需的时间轴和配音都未附带。

### 先试一张预览图

准备 Python 3、NumPy、Pillow。脚本按 Windows 系统字体目录读取 `msyh.ttc`、`msyhbd.ttc` 和 `segoeui.ttf`。缺少这些字体时，先在副本的 `label` 函数中换成可用字体。

制作版的 `preview` 会抽取时间轴中的 12 段，包含第 32 段。没有原始时间轴时，可在**练习副本**中生成 32 段第一章画面，检查中文和图形能否显示。先确认副本的 `制作` 目录里没有 `time.json` 和 `preview.png`。

```powershell
Push-Location -LiteralPath '.\labs\diffraction\制作'
@'
import json
rows = [[0, 0, "Preview", i*24, (i+1)*24] for i in range(32)]
with open("time.json", "x", encoding="utf-8") as f:
    json.dump(rows, f)
'@ | python -X utf8 -
python -X utf8 render.py preview
Pop-Location
```

预期得到一张 `制作/preview.png` 拼图，只展示示例片段。已有同名预览图会被覆盖。原时间轴每行依次为章节、镜头、字幕、起始帧、结束帧，每秒 24 帧。

### 补齐素材后再导出

- **制作版**需要同目录的 `time.json` 与 `voice.wav`。导出前换上与配音对齐的正式时间轴。在 `labs/diffraction/制作` 中运行 `python -X utf8 render.py`，FFmpeg 会向上一级目录写出 720p MP4。
- **课堂版**需要 `timeline.json` 和 `课堂讲解.wav`。时间轴在镜头与字幕之间多一列节拍编号，预览会读取到第 74 段，还依赖特定的章节、镜头和节拍组合。不能直接套用上面的示例。在 `labs/diffraction/课堂版` 中运行 `python -X utf8 film.py preview` 可生成预览，去掉 `preview` 则写出 `课堂版.mp4`，分辨率为 1080p。
- 两个版本导出都需要系统能找到带 `libx264` 和 AAC 编码器的 `ffmpeg`，同名成片会被覆盖。[课堂混音脚本](../labs/diffraction/课堂版/mix.py)还依赖 SciPy、SoundFile、未附带的 `synth.py`、分段 MP3 与 JSON 标注，单装依赖包无法还原配音。

预览和导出都无需运行 `design.py`、`record.py` 和 `finish.py`。前者会改写 `film.py`，后两者涉及其他目录的文件写入。

## 图像与视频超分辨率

这个实验用 [SRCNN、Res-SRCNN 和 ESPCN](../labs/video-sr/src/models.py) 比较图像放大效果，再对一段由图片合成的视频逐帧重建。目录内只有脚本和[依赖清单](../labs/video-sr/requirements.txt)，训练图、测试图、模型权重和评测结果需自行准备或生成。

### 先试一次训练

准备 Python 3 和能安装 PyTorch 的环境。下面用独立虚拟环境安装 PyTorch、NumPy、Pillow、SciPy 和 Matplotlib。无需激活虚拟环境，请在同一个 PowerShell 窗口继续使用 `$py`。

```powershell
python -m venv ".\labs\video-sr\.venv"
$py = '.\labs\video-sr\.venv\Scripts\python.exe'
& $py -m pip install -r '.\labs\video-sr\requirements.txt'
```

新建训练目录 `labs/video-sr/data/train`，放入至少一张自备的 JPG 或 PNG。建议使用统一的 512 × 384 像素尺寸，避免[训练脚本](../labs/video-sr/src/train_sr.py)把不同尺寸的图片堆成数组时出错。下面只用一个批次试跑 SRCNN，支持 CPU。

```powershell
& $py '.\labs\video-sr\src\train_sr.py' --models srcnn --scales 2 `
    --epochs 1 --batch-size 1 --steps-per-epoch 1
```

在 `labs/video-sr` 下检查 `models/srcnn_2x.pth` 和 `results/metrics/loss_history.json`。这一步只验证能否读图、训练和保存，评测还需要其他权重。训练会覆盖同名权重，请先备份已有模型。

### 继续评测

以下路径都相对于 `labs/video-sr`，PowerShell 命令仍从仓库根目录执行。

1. **训练全部模型**　在同一窗口运行 `& $py '.\labs\video-sr\src\train_sr.py'`，默认训练三种网络的 2 倍和 4 倍模型，每种组合 160 轮，耗时取决于设备。也可在 `models` 中放入与网络结构匹配且来源可信的六份权重。
2. **评测图片**　在 `data/test` 放入测试用的 JPG 或 PNG。运行[图像评测](../labs/video-sr/src/image_sr.py)后，查看 `results/images` 中的对比图和 `results/metrics` 中的指标。
3. **评测视频**　在 `data/train` 准备 `img3_city.jpg`、`img1_cat.jpg`、`img7_mountain.jpg`。将 `ffmpeg` 和 `ffprobe` 加入系统搜索路径。[视频脚本](../labs/video-sr/src/video_sr.py)从这三张图合成 96 帧片段，加载三份 2 倍权重，向 `results/video` 写入 `output_high.mp4` 和 `compare_side_by_side.mp4`。它会重新生成 `data/video` 下的输入片段。
4. **生成图表**　有了完整训练记录、图片指标和视频指标后，运行[绘图脚本](../labs/video-sr/src/visualize.py)，到 `results/figures` 查看曲线。若中文变成方框，在三个脚本的 `font.sans-serif` 列表里把首个占位名换成系统已有的中文字体。

```powershell
& $py '.\labs\video-sr\src\image_sr.py'
& $py '.\labs\video-sr\src\video_sr.py'
& $py '.\labs\video-sr\src\visualize.py'
```

[本地批处理入口](../labs/video-sr/run_local.py)会检查 CUDA、六份权重和 `data/test/test1.jpg`，还要求当前目录为 `labs/video-sr`。没有 CUDA 时按上面的分项命令操作。[复核脚本](../labs/video-sr/tools/recalc.py)按原实验的固定图片数量、帧率和部分指标进行断言，换用自己的素材或设备后，断言失败不能单独说明模型有问题。
