# 历史版本与阶段快照

[返回项目索引](../README.md) · [浏览历史目录](../history/)

想先试一下，可以用浏览器打开[数字对决的手机页面](../history/mobile/输入/D15/index.html)，也可以用[取件码清单](../history/utilities/pickup/Neon重绘前/取件码消消乐-优化版.html)里的示例练习标记已取。仓库网页上的链接会显示源码。要体验页面，请在下载并解压后打开本地 HTML 文件。

- **网页与桌面工具**包括[移动端](#移动端修订)、[早期桌面工具与网页](#早期桌面工具与网页)、[口播粗剪](#autocut-pro-口播粗剪)、[小栖](#小栖聊天界面与服务端)、[电脑检测](#laptopcheck-电脑检测)、[遥控器送音](#sayall-语音桌面)和[桌面工作台](#桌面工作台)。
- **游戏**可以从[四季同行](#四季同行)或[劈山](#劈山)选版本。要看单项玩法、动作和补丁，去[双游模块](#双游模块与补丁)。
- **视频实验**的[超分辨率脚本](#视频超分辨率)保留了训练和画图的部分代码。

## 怎么使用这些示例

在 Windows 上打开 PowerShell，建议使用 PowerShell 7。每个代码块都从仓库根目录开始。这里能同时看到 `README.md` 和 `history`。安装依赖或生成文件时，请使用可写的独立副本。某一步报错时，先处理那一步，再继续执行。

~~~powershell
Test-Path -LiteralPath '.\history' -PathType Container
Get-ChildItem -LiteralPath '.\history' -Directory -Name
~~~

第一行应显示 `True`，第二行列出 11 个目录。路径带中文、空格或括号时，请保留引号。用编辑器打开源码时选择 UTF-8。在 PowerShell 中读中文文本可用 `Get-Content -Encoding UTF8 -LiteralPath '文件路径'`。

Windows 上的示例用 `npm.cmd` 和 `pnpm.cmd`，避免 PowerShell 因脚本执行策略拦下同名的 `.ps1` 文件。若安装的是独立的 `pnpm.exe`，可将 `pnpm.cmd` 换成 `pnpm.exe`。

下面的预期结果根据源码和配置写成。页面能打开时，仍可能缺少图片、模型或后端服务。请按所选版本补齐文件，保留原有的署名和许可说明。

## 移动端修订

[移动端目录](../history/mobile/)里有两组 Android 文件，均缺少 Gradle 工程。只看数字对决的网页部分，无需安装 Android 工具。

### D15 数字对决

在本机用浏览器打开[分享版页面](../history/mobile/输入/D15/index.html)。首次看到规则时，先在心里选一个四位数，再点“想好了，开始”。用页面上的数字键输入 `0123` 并点“提交猜测”。结果只计算数字和位置都相同的位数。轮到电脑猜时，按同一规则反馈。

[主界面代码](../history/mobile/输入/D15/MainActivity.java)从 Android 应用的 `assets/index.html` 读取页面，并提供保存对局记录的系统窗口。要恢复 Android 版，需用 Android SDK 和 JDK 建立应用工程，将网页放入 `app/src/main/assets/`，再按[应用清单](../history/mobile/输入/D15/AndroidManifest.xml)配置活动。合入[主题和图标定义](../history/mobile/工程/D15/res/)后，还要补 `duel_bg`、`duel_fg` 两个图层及旧版系统使用的图标。浏览器预览无法验证 Android 的保存窗口。

### D09 小栖附件

先看[文件选择器](../history/mobile/输入/D09/Home.java)怎样把选择结果交给网页，再读[附件处理脚本](../history/mobile/输入/D09/attachments.js)中对取消、空文件和预览的处理。[回归面板](../history/mobile/输入/D09/面板模板.html)仍有 `__EMBED__` 和 `__HASH__` 占位符，需嵌入对应测试页和校验值才能运行用例。

Android 端需要 WebView、可用的小栖服务和[清单](../history/mobile/输入/D09/AndroidManifest.xml)引用的图标与网络配置。源码中的 `.invalid` 地址仅作示例。直接打开面板无法验证真机选文件或消息发送。

## 早期桌面工具与网页

[早期工具目录](../history/utilities/)中，同名文件常来自不同版本。选定一个子目录后再看它的依赖，避免把多个版本的入口放进同一工程。

### 浏览器可以直接打开的页面

- [四位数字对局](../history/utilities/digits/digit-duel.html)和[另一版对局](../history/utilities/digits/index%281%29.html)都支持重复数字。提交一次猜测后，可以看本轮反馈，再试“撤销上一轮”。
- 在[取件码优化版](../history/utilities/pickup/Neon重绘前/取件码消消乐-优化版.html)点示例条目上的对勾，再看“已取”列表。添加自己的第一条记录会替换示例。[较早的清单](../history/utilities/pickup/取件码消消乐.html)会请求在线字体，断网时字形可能不同。

这些页面会使用浏览器本地存储。建议用虚构的取件码试用。更换浏览器、移动文件或清除站点数据后，原记录可能无法再读取。

### Windows 体重记录

可以对照[录入窗口](../history/utilities/weight/DW-20261213-0454/src/DailyWeight.cs)、[折线图](../history/utilities/weight-chart/DailyWeight.cs)和[天气卡片](../history/utilities/weight-weather/DailyWeight.cs)。在有 64 位 .NET Framework C# 编译器的 Windows 上，下面的[图表版构建脚本](../history/utilities/weight-chart/build.ps1)会在同目录生成 `DailyWeight.exe`。

~~~powershell
& '.\history\utilities\weight-chart\build.ps1'
~~~

不同版本可能共用 `weights.csv`。打开旧版前请先备份现有数据。天气功能还会联网。

### 其他 Windows 工具

- **电池功耗**的[基础记录脚本](../history/utilities/battery/一键记录前/记录.ps1)循环读取 Windows 电池传感器，向桌面的 CSV 追加数据。[功耗助手](../history/utilities/battery/全量记录前/功耗助手.pyw)增加了图形界面，依赖 Python、Tkinter、psutil 和 pywin32。部分读数还需要 HWiNFO 共享传感器数据。电池目录中的 PowerShell 脚本采用无 BOM 的 UTF-8，Windows PowerShell 5.1 可能把中文读成乱码。另一个[电池显示脚本](../history/utilities/battery/全量记录前/开启电池.ps1)会修改 AIDA64 的配置，且需要未附的原配置备份。
- **电脑检测**可先读[轻量版入口](../history/utilities/inspection/lite-before/Program.cs)中的记录比较，再看[完整版测试服务](../history/utilities/inspection/full-before/PerformanceBenchmarkService.cs)怎样解析 CPU-Z 和 FurMark 的结果。[存储](../history/utilities/inspection/storage-before/)和[竖屏对比窗口](../history/utilities/inspection/portrait-before/InspectionComparisonWindow.cs)是局部修订。缺少对应的 C# 工程文件和外部检测工具。
- **竖屏歌词**的[早期查询](../history/utilities/lyrics/src/LyricLookup.cs)只有局部源码。[较完整的工程](../history/utilities/lyrics-oct/PortraitViewer.csproj)面向 Windows 上的 .NET 8，入口是[播放窗口](../history/utilities/lyrics-oct/Program.cs)。先核对 `FusionDir` 下的 NAudio、WinRT、SQLite 和歌词库。归档未附这些 DLL 和字体，仅安装 SDK 无法还原播放与歌词显示。
- **额度浮窗**可对照[第一版](../history/utilities/meter/Meter-v1.cs)和[第二版](../history/utilities/meter/Meter-v2.cs)的 `ReadQuota`。两版各有入口，依赖 Windows Forms、UI Automation 和宿主的 `quotas.json`。没有有效额度时，界面可能显示“—”。
- **网络切换**从[窗口代码](../history/utilities/switcher/验收前/应用/MainWindow.xaml.cs)跟到[切换脚本](../history/utilities/switcher/验收前/switcher.py)，能看到选择线路后调用了哪些客户端。需要 Windows、Python、pywin32、psutil 和 PyYAML。缺少 `snapshot.py` 和配套客户端配置。脚本会改动路由或应用设置，建议只读源码。

### 音频与遥控器

[早期实时音频界面](../history/utilities/audio-early/闪退排查-233333/realtime_gui.py)和[后续界面](../history/utilities/audio/realtime_gui.py)都是 RVC 的部分代码。可读[人声曲线](../history/utilities/audio/tools/dynamic_curve.py)和[监听与录音](../history/utilities/audio/tools/voice_capture.py)。运行需要同版 RVC 的 `configs`、`infer` 和 `tools` 模块，以及 PyTorch、sounddevice、模型和音频设备。

两个界面都会检查 `.pth` 和 `.index` 的完整路径。只要有非 ASCII 字符，就会提示路径不可包含中文。恢复原工程后，可将这两个文件的副本放到各级目录名都只含英文字母、数字或下划线的位置。如果文件名本身有中文，也要给副本改名。给路径加引号无法通过这项检查。

[旧版蓝牙连接](../history/utilities/sayall/src-snapshot/crates/sayall-windows/src/ble.rs)和[桌面端集成](../history/utilities/sayall/src-snapshot/src-tauri/src/integration.rs)只保留了 Rust 源文件。要看另一份带前端和工程配置的快照，可转到[语音桌面](#sayall-语音桌面)。

## AutoCut Pro 口播粗剪

[AutoCut Pro](../history/autocut-pro/) 的 [V3 命令行入口](../history/autocut-pro/v3/autocut-pro/autocut_pro/__main__.py)支持转录、单条粗剪、批处理和网页工作台。[早期剪辑代码](../history/autocut-pro/early/autocut-pro/autocut_pro/engine/cutter.py)及[评测脚本](../history/autocut-pro/early/experiments/measure.py)缺少完整模块和评测素材，适合与 V3 对照。

先确认 `python --version` 显示 Python 3.10 到 3.12，并用 `ffmpeg -version` 确认终端能找到 FFmpeg。[视频导出代码](../history/autocut-pro/v3/autocut-pro/autocut_pro/engine/cutter.py)通过 `-/filter_complex` 从文件读取滤镜设置。若导出时报不识别该参数，请换用支持该写法的 FFmpeg。

下面的命令会新建独立环境，按[依赖清单](../history/autocut-pro/v3/autocut-pro/pyproject.toml)安装 PyTorch、Faster-Whisper、Silero VAD 等组件。首次安装需要下载较大的依赖。

~~~powershell
$src = '.\history\autocut-pro\v3\autocut-pro'
python -m venv '.\.venv-autocut'
$py = '.\.venv-autocut\Scripts\python.exe'
& $py -m pip install -e $src
& $py -m autocut_pro serve
~~~

**上传前请留意文件保存位置。** 点“上传分析”后，[服务端](../history/autocut-pro/v3/autocut-pro/autocut_pro/web/server.py)会把原媒体复制到 `history/autocut-pro/v3/tmp/web_projects/` 下的项目目录。停止服务后副本仍会保留。请勿将 `history/autocut-pro/v3/tmp/` 提交到仓库。

1. 浏览器打开 `http://127.0.0.1:8765/`。点“选择本地视频/音频”，用一段短口播试“上传分析”。仓库未附示例视频和模型权重。首次识别可能要下载模型。
2. 在[工作台](../history/autocut-pro/v3/autocut-pro/autocut_pro/web/static/index.html)检查标为静音、口癖或重录的句段。按需恢复要保留的内容，再点“一键导出粗剪视频与工程文件”。
3. 导出文件在项目目录的 `exports` 中。用“下载 MP4”和“SRT 字幕”将所需文件另存到仓库外，或点“打包 ZIP”下载导出文件。确认另存的文件能正常打开。
4. **[删除项目](../history/autocut-pro/v3/autocut-pro/autocut_pro/web/static/app.js)会直接删除整个项目目录**，包括上传的媒体副本和 `exports` 里的全部成片与字幕。只想停止服务时，在终端按 `Ctrl+C` 即可。

网页会在无 CUDA 时选择 CPU。直接用命令行 `transcribe` 转录时，默认设备是 CUDA。只有 CPU 时可加 `--device cpu --compute-type int8 --lang zh`。上传文件名中的空格会换成下划线，原文件名里的汉字会保留。

## 小栖聊天界面与服务端

[小栖历史目录](../history/homechat/)按功能分开存放。先选一个版本，把它的页面与同目录服务端一起读。较完整的例子是[积分版服务端](../history/homechat/积分1546/server.py)。

~~~powershell
$site = '.\history\homechat\积分1546'
Select-String -LiteralPath "$site\server.py" -Encoding UTF8 -SimpleMatch '@app.'
~~~

输出会列出首页、静态资源和 `/api/{action}` 等路由。从[配对和额度界面](../history/homechat/积分1546/web/app.js)找到动作名，再回到 `server.py` 搜索同名分支，就能对照网页提示与服务端判断。

**只看界面时请勿运行隧道脚本。** 配置齐全时，两份脚本都会通过 cloudflared 建立公网隧道。[临时分享脚本](../history/homechat/异地1401/share.py)会在用户确认后，将本机 `127.0.0.1:18747` 的家人登录与聊天服务临时开放到公网。此快照未附其调用的 `start.ps1`。[固定隧道连接器](../history/homechat/隧道1601/connector.py)需要 Windows 的 pywin32 和本机私有凭据，归档未附凭据。

- 查身份管理时，可看[会员](../history/homechat/会员1424/server.py)和[配对](../history/homechat/配对1436/server.py)。配对版还保留了 [Android 界面](../history/homechat/配对1436/Home.java)和 [Windows WebView2 界面](../history/homechat/配对1436/Program.cs)。
- 查模型请求时，可对照[网关](../history/homechat/网关1443/server.py)、[固定模型的请求](../history/homechat/多模型1450/server.py)和[按会员身份选择模型的逻辑](../history/homechat/限额1519/server.py)。[积分版界面测试](../history/homechat/积分1546/test_guard_ui.py)用 Playwright 检查额度用尽时的提示。
- 查首屏显示时，可从[附件与图标](../history/homechat/附件及图标1458/web/index.html)看到[静态资源优化](../history/homechat/静态优化1509/web/index.html)、[首屏打包](../history/homechat/首屏1513/bundle.py)和 [Neon 界面](../history/homechat/Neon1532/neon-ui/index.html)。Neon 目录仅含前端。
- 查附件读取失败时，可对照[上传测试](../history/homechat/限额1519/test_upload.py)。[附件脚本](../history/homechat/积分1546/web/attachments.js)需要的 PDF 组件和 `vendor/cmaps/` 字符映射表未附。先补齐组件，再检查中文 PDF 文字是否正确。

积分版需要 Python、FastAPI、Uvicorn、HTTPX、Pillow、SQLite 和可用的模型网关。服务端会创建本地数据文件。静态页面引用了根路径资源和服务接口，单独双击 HTML 无法完成配对或聊天。恢复服务时请使用新的测试数据目录和测试配置。

## LaptopCheck 电脑检测

[LaptopCheck 快照](../history/laptopcheck/)保存了 Windows 便携版的源码。它用于采集维护前后的测试结果，并判断两组记录能否直接比较。可以先用带内置测试运行器的 Node.js 检查[统计用例](../history/laptopcheck/tests/metrics.test.cjs)中的模拟记录。

~~~powershell
node --test '.\history\laptopcheck\tests\metrics.test.cjs'
~~~

这两个用例检查[统计代码](../history/laptopcheck/core/metrics.cjs)对缺失值和不一致测试条件的处理。终端应显示各用例的结果。这里无需启动 Electron 或做电脑负载测试。

要恢复桌面端，先看[依赖和打包配置](../history/laptopcheck/package.json)与[窗口入口](../history/laptopcheck/electron/main.cjs)。需要 Windows x64、Node.js、npm、Electron，以及用 .NET 9 构建的[进程监控程序](../history/laptopcheck/native/ProcessSupervisor/ProcessSupervisor.csproj)。

- [原版说明](../history/laptopcheck/README.md)描述的便携 EXE、CPU-Z、FurMark 和 HWiNFO 均未附。还需核对 `native-bin`、`bundled-tools` 和图标资源。
- [页面](../history/laptopcheck/ui/index.html)引用的 `ui/vendor/chart.umd.min.js` 和[样式](../history/laptopcheck/ui/design.css)引用的 `ui/fonts/NotoSansSC.ttf` 均缺失，可能影响图表和中文字形。这两个目录里只收录了许可说明。

## SayAll 语音桌面

[SayAll 快照](../history/sayall/)用于把 RC001 或 RC003 遥控器的语音和按键传给 Windows。只想看中文界面，可以按[前端配置](../history/sayall/package.json)准备支持 Vite 7 的 Node.js 和 pnpm 10.15.0。下文从 [Vue 入口](../history/sayall/src/main.ts)启动浏览器预览。

~~~powershell
pnpm.cmd --dir '.\history\sayall' install --frozen-lockfile
pnpm.cmd --dir '.\history\sayall' dev
~~~

按[本地服务配置](../history/sayall/vite.config.ts)打开 `http://127.0.0.1:2430/`。可查看[按键](../history/sayall/src/pages/ButtonsPage.vue)和[语音输入](../history/sayall/src/pages/ConnectionPage.vue)等页面。若端口已占用，Vite 会停止。预览结束后按 `Ctrl+C`。

[浏览器预览](../history/sayall/src/lib/bridge.ts)无法读取真实配对设备或设置自启动。真机送音还需 Windows 蓝牙和音频设备、Rust、Tauri 2 及 WebView2。桌面端从 [Rust 主程序](../history/sayall/src-tauri/src/main.rs) 启动，[通信测试样例](../history/sayall/contracts/ipc/windows-runtime.json)展示了设备状态和配对列表的数据格式。

[图标代码](../history/sayall/src-tauri/src/app_icon.rs)在编译时直接读取 PNG。快照未附 `src-tauri/icons/`，也缺少[语音回放测试](../history/sayall/crates/sayall-core/tests/rc001_scenario_replay.rs)读取的 `fixtures/rc001-short-voice.json`。

## 桌面工作台

[桌面工作台目录](../history/workbench/)包含[早期启动器](../history/workbench/starter/Launcher.cs)、17 份按时间命名的快照和 6 份按版本号命名的快照。启动器缺少外部模块及运行文件。下面的命令从各份快照的 `Product.cs` 读取版本号。例如，找 4.0.1 可直接打开[时间目录里的版本文件](../history/workbench/20261216-203752/Product.cs)。

~~~powershell
Get-ChildItem -LiteralPath '.\history\workbench' -Filter 'Product.cs' -Recurse |
    Select-String -Encoding UTF8 -SimpleMatch 'const string Version'
~~~

要看 4.0.6 怎样组织窗口，从[启动代码](../history/workbench/4.0.6/Launcher.cs)进入[窗口布局](../history/workbench/4.0.6/Shell.xaml)，再看[工作区](../history/workbench/4.0.6/Workspace.cs)和[搜索面板](../history/workbench/4.0.6/SearchPanel.cs)。可以与 [4.0.0 窗口布局](../history/workbench/4.0.0/Shell.xaml)对照。

[4.0.6 构建脚本](../history/workbench/4.0.6/build.py)直接调用 Windows 的 64 位 .NET Framework C# 编译器和 WPF 程序集。需要 Python 3，编译器按 UTF-8 读取源码。选一个新的输出目录，避免替换已有构建文件。

~~~powershell
python '.\history\workbench\4.0.6\build.py' --out '.\工作台 构建示例'
~~~

脚本会运行[资源检查程序](../history/workbench/4.0.6/验证/Resources.cs)。检查通过后，输出目录应包含窗口程序和 `构建.json`。对话功能还要调用外部 `codex.exe` 和可用的服务。启动桌面端会写入本地配置，只看界面布局时直接读 XAML 即可。

## 四季同行

[四季同行](../history/seasons/)同时保留了网页联机工程、桌面应用源码和 Godot 原型。想体验本机联机流程，可选 [14 的演示入口](../history/seasons/14/demo.mjs)。这里的 `14` 是目录名，[应用版本](../history/seasons/14/source/app/package.json)是 2.1.0。

### 本机演示

建议准备带 npm 的 Node.js 22 或更高版本。演示程序用到内置 `fetch`，联机服务依赖 `ws`。依赖要装在 `source/app` 里。

~~~powershell
npm.cmd --prefix '.\history\seasons\14\source\app' install
node '.\history\seasons\14\demo.mjs' --check
node '.\history\seasons\14\demo.mjs'
~~~

第二条命令只检查临时服务、首页和客户端脚本等内容，成功时会打印 `PASS` 并退出。第三条命令会打印本机地址。请复制包含端口号的完整地址，在浏览器中打开，等待“营地已连接”。

- 一个人玩时，选“单人挑战”和角色，点“单人出发”。用 `WASD` 或方向键移动。
- 两人试联机时，用两个标签页打开同一地址。双方选“双人组队”，第一人建房，第二人输入房间码加入。
- 演示身份是临时的。关掉标签页会失去该身份。结束时在终端按 `Ctrl+C`。需要保留本机数据的版本另见[开发版入口](../history/seasons/14/dev.mjs)。

[绘图脚本](../history/seasons/14/source/app/public/sprite-art.js)引用的 `public/assets/` 图集和动作清单未附，原配乐也不在目录中。即使入口检查通过，画面和声音仍可能不完整。可按[配乐说明](../history/seasons/14/resources/BGM-LICENSES.md)核对曲目。

### 选择其他版本

- [联机版](../history/seasons/network/demo.mjs)与 [11](../history/seasons/11/demo.mjs)、[12](../history/seasons/12/demo.mjs)、[13](../history/seasons/13/demo.mjs) 也有 `demo.mjs` 和 `source/app`。要试其中一版，先将上面命令中的 `14` 全部换成同一个目录名。
- [v1](../history/seasons/v1/package.json) 的网页入口是 `server.js`，支持 `npm.cmd start`。素材可查[美术清单](../history/seasons/v1/ASSETS.md)。[v2 服务端](../history/seasons/v2/server.js)仍导入 `ws`，但[依赖清单](../history/seasons/v2/package.json)没有声明它，恢复时需另行核对版本。
- [desktop](../history/seasons/desktop/四季同行-开发版/resources/app/desktop/main.cjs) 和 [wave4](../history/seasons/wave4/四季同行-开发版/resources/app/desktop/main.cjs) 保留了 Electron 窗口入口。目录里只有应用文件，未附桌面运行时。
- 另外三个目录都分成 `godot` 与 `legacy-web-electron` 两套源码。用 Godot 4.7 导入[港湾远征原型](../history/seasons/四季同行-Godot与旧版完整开发包-2026-09-26/godot/project.godot)、[中文左键版](../history/seasons/四季同行-中文版-左键修正版-完整开发包-2026-09-26/godot/project.godot)或[中文动画版](../history/seasons/四季同行-中文版-动画槽位-完整开发包-2026-09-27/godot/project.godot)中的一份 `project.godot`。主场景为 `main.tscn`。以动画版为例，按[美术资源对照表](../history/seasons/四季同行-中文版-动画槽位-完整开发包-2026-09-27/godot/ASSET-SOURCES.md)补齐人物和房间图片后，再重新导入。

## 劈山

[劈山的 13 份快照](../history/pishan/)各有独立的 Godot 4.7 配置。先用下面的命令查看各版项目名和主场景，避免打开同名的旧场景。

~~~powershell
Get-ChildItem -LiteralPath '.\history\pishan' -Directory | ForEach-Object {
    $_.Name
    Get-Content -LiteralPath (Join-Path $_.FullName 'project.godot') -Encoding UTF8 |
        Select-String -Pattern '^(config/name|run/main_scene)='
}
~~~

- [逐月](../history/pishan/02-moon/project.godot)从 [main.tscn](../history/pishan/02-moon/main.tscn) 启动。看[关卡](../history/pishan/02-moon/levels.gd)和[操作逻辑](../history/pishan/02-moon/main.gd)之前，可先查[背景与角色资源](../history/pishan/02-moon/vista.gd)。它直接预加载 `assets/sky.png` 和待机帧等图片，缺图会影响脚本加载。
- [早期华山地图](../history/pishan/early/project.godot)、[云开](../history/pishan/03-clouds/project.godot)、[灯火](../history/pishan/04-lamps/project.godot)、[山路](../history/pishan/07-trail/project.godot)和[寻路](../history/pishan/08-routes/project.godot)都从各自的 `maps/painted_session.tscn` 进入。其他使用这一主场景的版本还有 [boss](../history/pishan/boss/project.godot)、[山行动作](../history/pishan/motion/project.godot)、[古道与工坊](../history/pishan/workshop/project.godot)、[月下松径样板](../history/pishan/forks/project.godot)、[evening](../history/pishan/evening/project.godot)、[production](../history/pishan/production/project.godot) 和 [14](../history/pishan/14/project.godot)。
- 要看第 14 版怎样加载地图，从[主场景](../history/pishan/14/maps/painted_session.tscn)读到[界面脚本](../history/pishan/14/ui_v2/session_ui.gd)，再看它继承的[场景逻辑](../history/pishan/14/maps/painted_session.gd)。

在 Godot 项目管理器中选“导入”，只选择一个版本的 `project.godot`。`res://` 指这个文件所在的目录。若编辑器提示缺图、音效或图标，请从同一版本按原相对路径补齐并重新导入。各版所需的素材不完全相同。

## 双游模块与补丁

[双游模块](../history/game-modules/)按功能存放单项脚本和补丁。可以先读下面列出的文件，了解输入数据、生成物和所需的原工程。多数目录没有完整场景或素材。

### 劈山的动作与路线

- [沉香试演台](../history/game-modules/劈山沉香动作试演/工具/试演台.js)根据帧表播放动作。[动作导入校验](../history/game-modules/劈山动作导入与校验/工具/帧表校验.py)检查帧表和原图，[跑姿量测](../history/game-modules/劈山跑姿联审与转向修订/脚本/量测图集.py)对比左右跑姿。需要对应图集和锚点数据，图像分析脚本会用到 Python、Pillow 和 NumPy。
- [人物与剧情演出](../history/game-modules/劈山人物与剧情演出/动作/workshop.gd)依赖 Godot 工程中的 `workers_art.gd`。[古道与工坊测绘](../history/game-modules/劈山古道与工坊/测绘.py)需要原地图和清单，输出房间结构和落点数据。
- [路线推演](../history/game-modules/劈山路线推演/推演.py)读取地图和碰撞信息。[弓索捷径行走逻辑](../history/game-modules/劈山弓索捷径实机/源码/行走.js)可与 [Node.js 复验脚本](../history/game-modules/劈山弓索捷径实机/复验.cjs)对照。复验还要读取 `地形.json`、路线方案和打包后的 HTML，单靠脚本无法重放。

### 四季同行的页面和测试

- [四职业动作台](../history/game-modules/四季同行四职业动作台/动作台.html)原本用于逐帧查看动作。[绘制代码](../history/game-modules/四季同行四职业动作台/绘制.js)会先读取 `对照源/public/assets/animations/` 下的全部旧帧。缺图时[回放程序](../history/game-modules/四季同行四职业动作台/回放.js)会显示“旧帧读取失败”。[双人路线模板](../history/game-modules/四季同行双人路线/推演模板.html)还留有 `@@DATA@@`，需要对应版本的推演数据。
- [地貌坐标检查](../history/game-modules/四季同行地貌与地标/坐标复验.mjs)和[碰撞救援页面生成器](../history/game-modules/四季同行碰撞与救援/生成入口.mjs)需要地图、碰撞、导航模块和页面模板。[敌人与首领接入脚本](../history/game-modules/四季同行敌人与首领/接入.mjs)还要求对应的 2.1.0 源码副本。这些脚本使用 Node.js。
- [界面复测](../history/game-modules/四季同行界面复测/复测.py)、[双版本检查](../history/game-modules/四季同行双版本独立验收/脚本/回归.py)和[课程演示录制](../history/game-modules/四季同行课程实机演示/脚本/实录.py)需要各自的游戏包和测试文件。浏览器操作依赖 Playwright，录制合成还需 FFmpeg 和配乐。可先阅读检查项，了解双窗口和联机状态如何比较。

### 看懂补丁路径

[地形缓存 S07](../history/game-modules/四季同行地形缓存/S07.patch)、[动作容错 S08](../history/game-modules/四季同行动作容错/S08.patch)和[双端地图 S29](../history/game-modules/四季同行双端地图/S29.patch)的目标路径包含 `source/app/`。[战斗预警 S28](../history/game-modules/四季同行战斗预警/S28.patch)直接从 `game.js` 和 `public/` 开始。下面的命令只列出补丁内的文件路径。

~~~powershell
Get-ChildItem -LiteralPath '.\history\game-modules' -Recurse -Filter '*.patch' |
    Select-String -Pattern '^(---|\+\+\+) ' -Encoding UTF8
~~~

`---` 指原文件，`+++` 指修改后的文件。先核对路径、原始版本和变更附近的代码。即使游戏版本号相同，也可能已经包含这些变更。

## 视频超分辨率

[早期超分辨率实验](../history/video-sr/early/src/)只有三个 Python 文件。先读[图像与视频处理](../history/video-sr/early/src/common.py)里的缩放和颜色转换，再看[训练入口](../history/video-sr/early/src/train_sr.py)如何生成训练样本，最后看[绘图脚本](../history/video-sr/early/src/visualize.py)用哪些指标比较画质和速度。

~~~powershell
$src = '.\history\video-sr\early\src'
Select-String -LiteralPath "$src\train_sr.py" -Encoding UTF8 -Pattern 'from models|TRAIN_DIR'
Test-Path -LiteralPath "$src\models.py"
~~~

输出会显示 `build_model` 的导入语句和训练图片目录。最后一行应为 `False`，表示此快照缺少模型定义。默认训练还需要 `data/train/` 下的图片。请先补齐同版模型实现和数据，再准备 PyTorch、NumPy、Pillow 和 SciPy。视频读写另需 FFmpeg 与 ffprobe。

训练完成后，脚本会保存 `.pth` 权重和 `results/metrics/loss_history.json`。绘图需要 Matplotlib 和图像、速度、视频指标 JSON。若图中文字显示为方框，请在绘图脚本的 `font.sans-serif` 中选择已安装的中文字体。只有训练损失文件时，无法生成全部对比图。
