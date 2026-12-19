# 应用上手指南

[返回仓库首页](../README.md) · [浏览全部应用源码](../apps/)

想先试一个中文界面，可以用[体重记录](#体重记录)的演示数据，或在[日常记录看板](#日常记录看板)里记一杯水。想试图片修复，可以先用[图片快速模式](#图像区域修复)，无需下载模型。

[日常记录](#日常记录) · [对话与工作台](#对话与工作台) · [图像、视频与音乐](#图像视频与音乐) · [电脑检测与系统工具](#电脑检测与系统工具)

## 运行前准备

- 每节从仓库根目录开始。用文件管理器打开同时包含 `README.md` 和 `apps` 的文件夹，在这里打开 PowerShell 7。换项目时重新从根目录打开终端。命令逐行执行，上一步报错就先停下。前台服务用 `Ctrl+C` 停止。
- 在可写的新副本里试用，避免覆盖已有数据和构建产物。路径保留引号和 `-LiteralPath`，尤其是包含中文、空格或方括号的路径。文本按 UTF-8 打开。编辑 [AgentHub 诊断脚本](../apps/agenthub-desktop/诊断-AgentHub.ps1)和[轻量验机编译脚本](../apps/inspection-lite/Build.ps1)时，请保留原有的 UTF-8 字节顺序标记（BOM），方便 Windows PowerShell 5.1 识别中文。
- 带 `npm.cmd` 的项目可以统一选 Node.js 24.12 及以上的 24.x 版本，自带 npm。`npm.cmd ci` 会按各自的锁文件下载依赖并重建当前项目的 `node_modules`。四个项目的锁文件都使用了 npmmirror，Electron 还需下载运行时。
- Python 示例采用 Windows 的 `py -3.12`。如果只有 `python` 命令，先用 `python --version` 确认是 3.12，再用 `python` 替换 `py -3.12`。`.venv` 是各项目独立的依赖目录。
- 下文的预期结果以源码和构建脚本为依据。第一次运行请用样例数据。不要提交或分享密钥、聊天数据库和私人导出文件。

## 日常记录

### 体重记录

[程序入口](../apps/daily-weight/DailyWeight.cs)会按日期保存体重，[趋势图](../apps/daily-weight/WeightChartPanel.cs)用于查看变化。需要 64 位 Windows 和带 `csc.exe` 的 .NET Framework 4.x。[构建脚本](../apps/daily-weight/build.ps1)会在 `apps` 下新建“运行记录”和“成果”目录。

~~~powershell
& '.\apps\daily-weight\build.ps1'
& '.\apps\成果\DailyWeight.Candidate.exe' --demo
~~~

看到“体重记录 · 合成数据演示”后可以先看曲线。退出后，去掉 `--demo` 再打开即可录入，数据保存在 `apps/成果/候选数据/weights.csv`。天气是可选项。需要时在 CSV 同目录新建 UTF-8 的 `weather-config.txt`，按[天气配置读取规则](../apps/daily-weight/WeatherService.cs)填写 `city_code=` 后接九位城市代码，另起一行填 `auto_refresh=1`。查询天气会联网。

### 日常记录看板

[减脂日记的页面入口](../apps/student-dashboard/src/App.tsx)连接了首页、记录、喝水、图表和设置。先试 React 网页版。下面直接启动本地 Vite，仅允许本机访问，也避开了 AgentHub 使用的 5173 端口。

~~~powershell
Set-Location -LiteralPath '.\apps\student-dashboard'
npm.cmd ci
& '.\node_modules\.bin\vite.cmd' --host 127.0.0.1 --port 5174
~~~

打开终端显示的地址，通常是 `http://127.0.0.1:5174/`。点[喝水](../apps/student-dashboard/src/pages/Water.tsx)，增加一次水量，再刷新页面核对今日总量。记录保存在当前浏览器对应网址的本地存储里，换端口会看到另一份数据。“喝水”和“记录”页可分别导出[带 BOM 的 UTF-8 CSV](../apps/student-dashboard/src/utils/csv.ts)。

**Android 版还需补文件。** [构建脚本](../apps/student-dashboard/scripts/build-android-debug.ps1)会构建网页、同步 Capacitor，再运行 `android/gradlew.bat`。请先准备 JDK、Android SDK 36，补齐这个批处理文件和 Gradle Wrapper 的 JAR。[启动图标](../apps/student-dashboard/android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml)引用 `@mipmap/ic_launcher_foreground`，现有的[前景图](../apps/student-dashboard/android/app/src/main/res/drawable-v24/ic_launcher_foreground.xml)在 `drawable-v24` 下。构建前还要核对并统一资源类型。

## 对话与工作台

### 桌面消息工作台

[AI 调度台界面](../apps/agent-desk/src/App.tsx)按“省额度”或“严格监工”分派任务。[开发命令](../apps/agent-desk/package.json)会同时启动 React 页面和 [Node.js 服务](../apps/agent-desk/server/index.ts)。

~~~powershell
Set-Location -LiteralPath '.\apps\agent-desk'
npm.cmd ci
npm.cmd run dev
~~~

打开 `http://127.0.0.1:4317/`。如果提示无法连接，检查后端 `http://127.0.0.1:4318/api/status` 是否返回 `codex` 和 `deepseek` 两个状态。这里仅检查命令和环境变量是否存在。

发送任务前，安装并配置 Codex CLI，在启动服务的环境中提供 `DEEPSEEK_API_KEY`。两条路径都用[本机 Codex 命令](../apps/agent-desk/server/commands.ts)。把“工作目录”改为已有的空测试文件夹，填完整路径，保留“只读”。默认的 `./workspace` 未随库提供。发送会调用模型，可能产生费用。

在“最近任务”查看进度。出现“待确认”时，先阅读对话里的“安全提醒”，核对任务范围。出现“执行失败”时，查看“运行错误”里的原因。

### AgentHub Desktop

[Electron 主进程](../apps/agenthub-desktop/electron/main.ts)把 Hermes 和 Codex 接到[会话窗口](../apps/agenthub-desktop/src/App.tsx)，可切换会话、查看任务和处理批准请求。开发脚本使用 Windows 命令语法，桌面窗口会等待本机 5173 端口。

**先确认是否要连接真实服务。** 启动时会[检查并补写 Hermes 的环境文件](../apps/agenthub-desktop/electron/hermesEnvironment.ts)，还可能启动网关。只做前端类型检查时执行前三行即可。要打开窗口，先备份已有的 Hermes 配置，确认需要的 `hermes` 和 `codex` 命令可用，再执行最后一行。

~~~powershell
Set-Location -LiteralPath '.\apps\agenthub-desktop'
npm.cmd ci
npm.cmd run typecheck
npm.cmd run dev
~~~

预期出现“更换 AI”和会话列表。点“设置”查看服务配置，点“任务”查看运行状态。遇到“等待批准”时，回到相应会话，核对操作和工作目录再决定是否允许。标为“尚未接入”的助手目前不能发送消息。

两个工作台在选词时都会把回车交给中文输入法。选词完成后，按 `Enter` 发送，按 `Shift+Enter` 换行。

### 小栖

[Python 服务](../apps/homechat/server.py)提供浏览器聊天、成员配对和附件处理。先用 FastAPI、Uvicorn、HTTPX 和 Pillow 试本机网页。默认会在项目的 `private/` 下生成数据库和配对密钥，请勿分享这个目录。

~~~powershell
Set-Location -LiteralPath '.\apps\homechat'
py -3.12 -m venv '.venv'
& '.\.venv\Scripts\python.exe' -m pip install fastapi uvicorn httpx pillow
& '.\.venv\Scripts\python.exe' -X utf8 '.\server.py'
~~~

保持服务运行，在仓库根目录另开终端执行下面这一行。

~~~powershell
py -3.12 -X utf8 '.\apps\homechat\owner.py'
~~~

[站长入口](../apps/homechat/owner.py)会用一次性链接打开 18746 端口，链接过期后重新执行。按默认端口设置，成员可在同一台电脑用 `http://127.0.0.1:18747/` 申请配对。请使用 `127.0.0.1`，服务会核对主机名和端口。

- **发送前请留意内容和费用。** 小栖将本次消息、随附的文档内容或图片以及部分近期对话发给本机 3425 端口的 Magpie 服务，再由它转交所选云端模型，可能产生费用。只想看界面时可停在配对页。
- 浏览器实际加载[合并后的页面](../apps/homechat/web/shell.html)。修改[页面文案](../apps/homechat/web/index.html)或[交互文字](../apps/homechat/web/app.js)后，准备好 FFmpeg，从仓库根目录运行 `py -3.12 -X utf8 '.\apps\homechat\bundle.py' '.\apps\homechat'` [重新打包](../apps/homechat/bundle.py)，再重启服务。
- [附件处理](../apps/homechat/web/attachments.js)依赖未收录的 `web/vendor/`，包括 PDF.js、中文 PDF 可能需要的字符映射和解压脚本。
- [Windows 客户端](../apps/homechat/windows/Xiaoqi.csproj)需要 .NET 9、WebView2 和 `build/home.ico`。[Android 构建脚本](../apps/homechat/build_android.py)会生成该图标，还要用 JDK、Android SDK 35、Build Tools 36.0.0、FFmpeg 和 pywin32。两个客户端的站点地址均已替换为占位域名，部署时需同时核对服务端和客户端的允许地址。

### 桌面工作台

[启动入口](../apps/workbench/Launcher.cs)和[主窗口](../apps/workbench/Shell.xaml)提供文件检索、编辑、附件预览和模型对话。需要 64 位 Windows、Python 3.12 和 .NET Framework 4.x 的 C# 编译器及 WPF 组件。[构建脚本](../apps/workbench/build.py)使用 Python 标准库，并会编译和运行资源检查程序。

~~~powershell
py -3.12 -X utf8 '.\apps\workbench\build.py' --out '.\工作台试用'
~~~

请选择空的输出目录。构建成功时会生成 `炸酱面.exe` 和 `构建.json`。对话还需可用的 `codex.exe` 和单独配置的服务连接，内置网址是占位值。完整验证脚本引用的 `release` 模块未随库提供。

### 本地模型启动工具

这里保留了启动、界面改写、适配器转换和浏览器检查脚本。先从仓库根目录查看[启动批处理](../apps/local-runner/launch.bat)依赖的两个文件是否存在。

~~~powershell
Set-Location -LiteralPath '.\apps\local-runner'
Test-Path -LiteralPath '.\chat-lora\launch.py'
Test-Path -LiteralPath '.\PolyStrata-main\terminal\.venv\Scripts\python.exe'
~~~

本归档两项均应返回 `False`。还原原项目结构、基础模型和适配器之前，无法靠这些脚本启动聊天服务。

- [界面脚本](../apps/local-runner/ui.py)按原始中文文案替换页面，需要 `AI/PolyStrata/chat-web/index.html`。原文或工作目录变化时，替换可能失效。
- [下载脚本](../apps/local-runner/fetch.py)使用 requests。[转换脚本](../apps/local-runner/convert.py)使用 gguf 和 NumPy，还要有 GGUF 基础模型、`adapters/adapter_config.json` 和 `adapter_model.safetensors`。
- [浏览器检查脚本](../apps/local-runner/browser.py)需要 Playwright、Chromium 和已在本机 8088 端口运行的服务。它会实际发送测试消息。

## 图像、视频与音乐

### 图像区域修复

[Tkinter 窗口](../apps/image-repair/app.py)用于框选图片或视频里的局部区域，预览修复效果再导出。需要带 Tk 的 Python。即使只试图片，程序启动时也会导入 PyAV 和 ONNX Runtime。

~~~powershell
Set-Location -LiteralPath '.\apps\image-repair'
py -3.12 -m venv '.venv'
& '.\.venv\Scripts\python.exe' -m pip install pillow numpy opencv-python av onnxruntime
& '.\.venv\Scripts\python.exe' -X utf8 '.\app.py'
~~~

点“打开文件”，选择一张测试图片，勾选“图片快速模式”，拖框后点“预览修复”。[快速模式](../apps/image-repair/repair.py)调用 OpenCV。默认的模型模式需要在 `repair.py` 旁补齐 `lama_fp32.onnx`。处理视频还要能从终端找到 `ffmpeg` 和 `ffprobe`。“导出成品”会将 PNG 或 MP4 放在仓库的 `apps/成品/`。

### 映室

[本机网页服务](../apps/photo-studio/studio.py)提供照片选区、光效与精修。**可以先看界面，处理照片需要另外准备模型。** 在干净副本里用 Python 3.12 运行下面的命令。第二行把当前路径写入 `home.txt`。已有此文件时跳过该行，检查文件里是否只有一行可写的目录路径。

~~~powershell
Set-Location -LiteralPath '.\apps\photo-studio'
$PWD.Path | Out-File -LiteralPath '.\home.txt' -Encoding utf8 -NoClobber
py -3.12 -X utf8 '.\studio.py'
~~~

预期浏览器打开 `http://127.0.0.1:8876/`，看到“映室”。服务会向[页面](../apps/photo-studio/index.html)写入本次访问所需的参数，直接双击 HTML 无法提交任务。按上例设置，输出目录是 `apps/photo-studio/成品/`。

- 要处理文件，先在项目里创建名为 `env` 的虚拟环境，安装所需的 Pillow、NumPy 和 OpenCV 等依赖，再用其中的 `env/Scripts/python.exe` 启动服务。后台任务固定查找这个解释器。[依赖清单](../apps/photo-studio/requirements.lock)包含面向 Windows x64、Python 3.12 的 CUDA 包。
- [人像光效](../apps/photo-studio/lenskit/optics.py)要另装 ONNX Runtime，在 `lenskit/` 补齐 `matte.onnx`、`vitmatte.onnx` 和 `depth.onnx`。[精修引擎](../apps/photo-studio/engine.py)依赖支持 CUDA 的显卡、PyTorch、可导入 `comfy` 的 `core/` 和 `models/` 下的 RealVisXL 权重。人脸保护和分块控制还分别用到 YuNet 和 Tile 模型。下载脚本所需的 `published.json` 也未收录。

### LinkScribe

[桌面入口](../apps/linkscribe/src/linkscribe/__main__.py)接收视频链接，按任务保存视频、文字稿和字幕。需要 Windows、带 Tk 的 Python 3.12 或 3.13 和 uv。[项目配置](../apps/linkscribe/pyproject.toml)声明的项目内 `README.md` 缺失。可按[锁文件](../apps/linkscribe/uv.lock)只安装依赖，再通过启动脚本从 `src` 加载程序。

~~~powershell
Set-Location -LiteralPath '.\apps\linkscribe'
uv sync --frozen --no-install-project --python 3.12
& '.\.venv\Scripts\python.exe' -m playwright install chromium
pwsh -File '.\launch.ps1' -CheckOnly
pwsh -File '.\launch.ps1'
~~~

[依赖检查](../apps/linkscribe/launch.ps1)返回 `gui_dependencies_ready` 为 `true` 后再执行最后一行。预期出现“视频下载与转写”窗口。选择输出目录，用自己有权处理的短视频尝试。完整转写可生成 `文字稿.txt` 和 `字幕.srt`。首次转写可能下载约 1.6 GB 的[语音模型](../apps/linkscribe/src/linkscribe/core.py)，部分站点还要登录或安装浏览器。[网页服务](../apps/linkscribe/src/linkscribe/web.py)另需提交密码，附带的网页启动脚本会监听所有网卡。

### 竖屏播放器

[歌词窗口](../apps/portrait-player/PortraitViewer/Program.cs)读取 Windows 上 Apple Music 的播放状态，显示封面和滚动歌词。[全屏修复工具](../apps/portrait-player/AppleMusicFullscreenFix/Program.cs)单独处理副屏边框和任务栏遮挡。两项都以 .NET 8 的 Windows 桌面环境为目标。

先打开[歌词窗口工程](../apps/portrait-player/PortraitViewer/PortraitViewer.csproj)核对 `FusionDir`。该目录要包含 NAudio、WinRT、SQLite、歌词解析、中文转换等 DLL 及本机库。归档缺这些依赖和 `Fonts/` 字体。补齐并让 `FusionDir` 指向实际目录后，按需构建。

~~~powershell
Set-Location -LiteralPath '.\apps\portrait-player'
dotnet build '.\PortraitViewer\PortraitViewer.csproj'
~~~

构建目标为 `MusicPortrait.exe`。在 Apple Music 播放歌曲后可核对标题和封面。**本地缓存和歌词库没有匹配结果时，播放器会用歌名及歌手信息向 QQ 音乐和网易云音乐查询歌词。** [歌词查询客户端](../apps/portrait-player/PortraitViewer/LyricLookup.cs)直接联网，不使用系统代理，也不修改系统代理设置。

[全屏修复工程](../apps/portrait-player/AppleMusicFullscreenFix/AppleMusicFullscreenFix.csproj)另缺 `assets/app-icon.ico`，它同时用作图标和嵌入资源。[切换窗口的单文件源码](../apps/portrait-player/RemotePortraitToggle.cs)在找不到运行中播放器时使用占位路径。

## 电脑检测与系统工具

### 轻量验机

[窗口和命令行入口](../apps/inspection-lite/Program.cs)支持 CPU、GPU 采样、对比已有记录和导出图片。需要 Windows x64、.NET Framework 4.x 和带 Roslyn 编译器的 .NET SDK。[编译脚本](../apps/inspection-lite/Build.ps1)直接写入上一级的中文目录，先创建目录再构建。

~~~powershell
New-Item -ItemType Directory -Path '.\apps\验机软件' -Force
& '.\apps\inspection-lite\Build.ps1'
~~~

目标是 `apps/验机软件/验机软件.exe`。编译不会启动负载测试。[采样引擎](../apps/inspection-lite/Engine.cs)要求在程序旁补齐 `tools/CPUZ/cpuz_x64.exe` 和 `tools/FurMark/furmark.exe` 及其配套文件。默认保存会检查启动盘是否为可移动盘。在硬盘上遇到“U 盘不可用”时，应先核对启动位置。已有成对记录时，点“清灰前后对比”或“不同机型对比”，在[对比窗口](../apps/inspection-lite/ComparisonForm.cs)查看差异。

### LaptopCheck

[Electron 程序入口](../apps/laptopcheck/electron/main.cjs)管理清灰前后的检测记录、复测和报告。项目里的[操作说明](../apps/laptopcheck/README.md)针对已经打包的版本。这里提供的是 Windows x64 源码，可以先用 Node.js 和 npm 打开界面。

**先指定试用目录。** 窗口出现前，程序就会[选择数据位置](../apps/laptopcheck/core/portable.cjs)，写入标记并用临时文件测试写入权限，可能写到已识别的 U 盘。用新终端执行以下命令，指定项目下的 `试用数据` 目录，跳过自动选盘。

~~~powershell
Set-Location -LiteralPath '.\apps\laptopcheck'
npm.cmd ci
$env:LAPTOPCHECK_PORTABLE_ROOT = Join-Path $PWD.Path '试用数据'
npm.cmd start
~~~

预期看到“本机配置”“一键验机”和“测试记录”。若未另外设置 `LAPTOPCHECK_TEST_DATA`，记录应在 `试用数据/TestResults/`。只看界面无需开始检测或关闭其他软件。退出应用后关闭这个临时终端，试用目录设置就会随会话结束。

完整测试还需要管理员权限、CPU-Z、FurMark、HWiNFO 及[进程监控程序](../apps/laptopcheck/native/ProcessSupervisor/ProcessSupervisor.csproj)。源码中缺少 `native-bin/ProcessSupervisor.exe` 和 `bundled-tools/`。监控程序使用 .NET 9，[打包配置](../apps/laptopcheck/package.json)只复制准备好的配套文件。取得工具时请核对[第三方许可说明](../apps/laptopcheck/THIRD_PARTY.md)。

### 网络切换台

[中文界面](../apps/connection-switcher/应用/MainWindow.xaml)分别管理桌面代理和 AI 客户端线路。[WPF 工程](../apps/connection-switcher/应用/NetSwitch.csproj)使用 .NET 9。只想检查界面代码时，在 Windows 上编译即可。

~~~powershell
dotnet build '.\apps\connection-switcher\应用\NetSwitch.csproj'
~~~

编译目标是 `NetSwitch.exe`。窗口加载时就会调用 [Python 入口](../apps/connection-switcher/switcher.py)读取状态。[调用代码](../apps/connection-switcher/应用/MainWindow.xaml.cs)在系统的程序安装目录中查找 `Python312/python.exe`，并在程序目录的上一级找 `switcher.py`，默认的 `bin/Debug/…` 层级不符合该约定。

实际切换需要 psutil、PyYAML、pywin32、对应的网络客户端和路由核心。[线路配置](../apps/connection-switcher/router.py)依赖本地配置文件与 `ROUTE_*` 环境变量，默认服务器是占位地址。切换会修改系统代理和客户端配置，请先在隔离环境核对路径与备份。
