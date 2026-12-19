# 实用工具使用指南

[返回项目总览](../README.md)

手边有一段录音，可以先试[音频分析](#音频分析)。没有素材时，[手机壳二维图](#手机壳建模与验证)和 [Blender 收音机](#建模练习)都能从参数生成。

- 想看电脑耗电情况，先用[电池功耗记录](#电池功耗记录)。[散热与功耗对比](#散热与功耗对比)还涉及硬件适配和电源方案。
- 想调整桌面环境，可查[桌面整理](#桌面整理)、[内屏旋转](#内屏旋转)、[麦克风锁](#麦克风锁)和[终端昼夜配色](#终端昼夜配色)。
- 想检查当前 Codex 对话能否改名，见[会话与标题](#会话与标题)。

## 准备工作

在 Windows 上用 **PowerShell 7** 打开仓库根目录，也就是能同时看见 `README.md` 和 `tools` 的目录。下面各节都从这里开始。只做源码检查时可以直接跳到相应小节。

用到 `$work` 的示例会把副本和结果放在仓库旁。先选一个未使用的目录名，保留路径两侧的引号。在同一个终端里逐行执行，遇到报错先停下。

```powershell
$work = (New-Item -ItemType Directory -Path '..\工具 练习' -ErrorAction Stop).FullName
$work
```

**Python** 示例用 Python 3.12。用到 `$py` 时，先执行下面两行创建独立环境。`&` 用来调用变量指向的程序，路径含空格也能识别。

```powershell
python -m venv "$work\.venv"
$py = Join-Path $work '.venv\Scripts\python.exe'
```

- **Blender** 示例用它自带的 Python。先用 `Get-Command blender` 检查终端能否找到它，或把命令开头的 `blender` 换成 `&` 加上带引号的程序完整路径。
- **中文显示** 建议用 UTF-8 打开源码和报告。编辑电池目录的三个 PowerShell 脚本和终端的 `测试.ps1` 时，保留 UTF-8 BOM（文件头编码标记），方便 Windows PowerShell 5.1 识别中文。终端颜色查询使用 PowerShell 7 的转义语法，仍需用 `pwsh` 运行。CSV 乱码时，在表格软件中按 UTF-8 导入。

<a name="音频分析"></a>

## [音频分析](../tools/audio-analysis/)

[单文件分析脚本](../tools/audio-analysis/analyze_rvc_audio.py)可以看峰值、平均电平、疑似削波点和频段能量。准备一段几秒以上的 WAV 或 FLAC 录音，把副本放到 `$work`，下面用 `人声 片段.wav` 举例。文件名请换成实际名称。

```powershell
& $py -m pip install numpy pandas scipy matplotlib soundfile
& $py -X utf8 '.\tools\audio-analysis\analyze_rvc_audio.py' "$work\人声 片段.wav"
```

打开音频旁的 `人声 片段_analysis`，先读 `report.txt`，再对照 `band_energy.csv`、`spectrum_peaks.csv` 和四张 PNG。

图上 `Waveform` 表示波形，`Spectrogram` 表示频谱随时间的变化。若频段图的中文显示为方框，请让 Matplotlib 使用已安装的中文字体，也可以直接看 CSV。

省略音频路径时，脚本会在当前目录和脚本目录自动选文件，优先选择文件名含“变声”的录音。

[变声渲染](../tools/audio-analysis/render.py)、[测量对比](../tools/audio-analysis/evaluate.py)和[稳定性实验](../tools/audio-analysis/steady/)依赖对应的 RVC 实时变声工程、模型、配置及特定命名的录音。这里没有这些素材。[批量测试](../tools/audio-analysis/steady/bench.py)还要导入未附带的 `fix.speech_pitch`。单文件分析可独立使用。

<a name="电池功耗记录"></a>

## [电池功耗记录](../tools/battery-monitor/)

[基础记录脚本](../tools/battery-monitor/记录.ps1)适合有电池的 Windows 电脑，使用系统的 WMI 电池数据和性能计数器。它会持续向桌面的 `电量功耗.csv` 追加行，已有同名文件时先另存。按 **Ctrl+C** 停止。

```powershell
pwsh -NoProfile -File '.\tools\battery-monitor\记录.ps1'
```

等几秒再看文件，正常时每秒约一行，包含电量、供电方式、充放电功率等。部分硬件不提供 CPU 封装功耗，空值不能按零瓦计算。脚本会忽略采样异常，始终没有文件时先检查电池数据源和桌面写入权限。

[功耗助手](../tools/battery-monitor/功耗助手.pyw)和[传感器模块](../tools/battery-monitor/power_sensors.py)提供中文窗口。需带 Tkinter 的 Python、`psutil` 和 `pywin32`。打开窗口便开始记录，若未收到传感器数据，程序会尝试启动 HWiNFO64。

```powershell
& $py -m pip install psutil pywin32
Copy-Item -LiteralPath '.\tools\battery-monitor' -Destination $work -Recurse
& $py -X utf8 "$work\battery-monitor\功耗助手.pyw"
```

要看更多指标，在 HWiNFO 中打开传感器并启用“共享内存支持”。未连接时仍可记录 Windows 基础指标。点“停止并定位文件”，在副本的 `功耗记录` 里查看带时间戳的 CSV。

[设置入口](../tools/battery-monitor/设置入口.ps1)会创建桌面快捷方式并固定查找 Python 3.12 的系统安装位置。[开启电池](../tools/battery-monitor/开启电池.ps1)会修改 AIDA64 配置，所需原配置和备份均未附带。两者都可以跳过。

<a name="手机壳建模与验证"></a>

## [手机壳建模与验证](../tools/case-cad/)

**先画二维图。** [K80 Pro 背板开孔脚本](../tools/case-cad/make_k80pro_back_cutout_cad_v1.py)内置尺寸，用 Shapely 计算轮廓，用 Pillow 绘制预览，无需 Blender 或原始模型。

```powershell
& $py -m pip install --upgrade shapely Pillow
$draw = '.\tools\case-cad\make_k80pro_back_cutout_cad_v1.py'
& $py -X utf8 $draw "$work\背板 开孔"
```

看输出目录里的 PNG，珊瑚色代表保留材料，深色代表切除区，青色标出相机区域。另有毫米单位的 DXF、SVG 和 `cad_verification_report.json`。报告中的 `status` 为 `passed` 表示二维几何检查通过。这一步不生成可打印的 STL。

**有原始网格再做三维。** [导入与清理](../tools/case-cad/import_optimize_k80pro.py)需要带 `model.tessellations` 的 CADIR JSON，包含顶点和三角面。这里没有原始数据。准备支持 EEVEE Next、glTF 和 STL 的 Blender。将准备好的 CADIR 文件另存为 `$work` 下的 `手机壳.json`，保留 UTF-8 编码。

```powershell
$src = '.\tools\case-cad\import_optimize_k80pro.py'
$files = @('--input', "$work\手机壳.json", '--output-dir', "$work\三维")
blender --background --factory-startup --python-exit-code 1 --python $src -- @files
```

`--` 后面是脚本参数。预期得到 BLEND 工程、GLB、毫米单位的 STL、两张预览图和 `optimization_report.json`。[模型校验](../tools/case-cad/verify_k80pro.py)按原款尺寸和三角面数核对，参数为 `--blend`、`--glb`、`--stl` 和 `--report`。其他模型即使能导入，也可能不符合这些条件。

- 做四角款时，按[平背](../tools/case-cad/make_flat_back.py)、[实心背板](../tools/case-cad/make_simple_solid_back.py)、[四角款](../tools/case-cad/make_four_corner_case.py)的顺序，把上一阶段的 BLEND 传给 `--input-blend`，每次另选 `--output-dir`。用[四角款校验](../tools/case-cad/verify_four_corner_case.py)核对这一版。
- [切片检查](../tools/case-cad/inspect_bambu_gcode3mf.py)用普通 Python 读取已切片的 3MF，要求内有 `Metadata/plate_1.gcode` 和 `Metadata/project_settings.config`。检查值针对 Bambu Lab A1 和特定 PETG 配置。[配置合并](../tools/case-cad/flatten_bambu_profile.py)另需 Bambu Studio 的原始配置和父级配置目录。

<a name="桌面整理"></a>

## [桌面整理](../tools/desktop-organizer/)

在装有 Start11 的 Windows 上，先分清两种操作。

- [移动文件并固定到开始菜单](../tools/desktop-organizer/Organize-DesktopToStart11.ps1)会把个人桌面的文件和文件夹移到“文档”下的 `Start11 Tools\Desktop Items`，并更新注册表里的固定项。它优先找“不常用”分组，再找 `Tools`。它也会处理隐藏项，默认只排除 `desktop.ini` 和整理快捷方式。运行前另行备份文件，注册表备份不包含文件内容。
- [只添加快捷方式](../tools/desktop-organizer/organize.ps1)扫描桌面及“桌面图标”子目录的 `.lnk` 和 `.url`，保留原位置，但要写入指定的注册表分组。请先核对脚本中的 `$regPath`。

两种操作都没有预览模式。移动脚本的 `-NoPrompt` 仅关闭提示，仍会执行移动。

第一次可单独试[分组模块](../tools/desktop-organizer/DesktopToStart11.psm1)，下面用虚构数据查找分组，不扫描桌面或读写注册表。

```powershell
Import-Module '.\tools\desktop-organizer\DesktopToStart11.psm1' -Force
$groups = @('GRP001| 不常用 |0|0||', 'GRP002|Tools|0|0||')
Find-Start11GroupId -GroupValues $groups -GroupName '不常用'
```

在 Windows PowerShell 5.1 和 PowerShell 7 中都应得到 `GRP001`。分组名两边的空格会被忽略，分隔符之间和行末的空字段会保留。要试英文分组，把最后一行的 `'不常用'` 换成 `'Tools'`，应得到 `GRP002`。

[完整测试脚本](../tools/desktop-organizer/tests/Run-Tests.ps1)还会核对移动后中文子目录下的快捷方式能否指向新位置，并检查原有布局字段。它会移动临时文件、创建并清理测试注册表项，单查分组时无需运行。

<a name="内屏旋转"></a>

## [内屏旋转](../tools/display-switch/)

[方向控制程序](../tools/display-switch/PanelToggle.cs)在横屏和竖屏间切换。目录中只有 C# 和 C 源码。先在 64 位 Windows 上用 .NET Framework 的 C# 编译器生成控制程序，确认编译成功后只查询状态。

```powershell
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$src = '.\tools\display-switch\PanelToggle.cs'
& $csc /nologo /target:exe /platform:x64 "/out:$work\PanelToggle.exe" $src
& "$work\PanelToggle.exe" state
```

`state` 会列出活动屏幕的型号、分辨率、刷新率和方向。程序只匹配源码中指定的内屏。`Internal panel inactive` 表示没有找到活动的目标屏，`Cloned or ambiguous display` 表示无法唯一确定目标。遇到任一提示先停止。匹配后，`test` 只检查计划的方向，`toggle`、`portrait`、`landscape` 会实际更改方向。

若要用 **Win+Shift+F23**，还需用 Windows SDK 和 x64 C 编译器把[快捷键源码](../tools/display-switch/PanelKey.c)编译成 `PanelKey.dll`，链接 `User32.lib`，和 EXE 放在一起。无参数运行才进入常驻监听模式。查询状态无需该 DLL。

<a name="麦克风锁"></a>

## [麦克风锁](../tools/microphone/)

[麦克风锁](../tools/microphone/MicLock.cs)每三秒检查一次 Windows 默认录音设备，让普通、多媒体和通信三种用途都使用指定麦克风。它不调整音量。需要 64 位 Windows、.NET Framework C# 编译器及 PowerShell 的计划任务命令。

先在练习目录编译，再用[状态脚本](../tools/microphone/Get-MicLockStatus.ps1)读取设备。它要加载同目录的 `SayAllMicLock.exe`，仓库中没有预编译文件。编译成功后运行最后一行即可查看状态，无需启动常驻程序。

```powershell
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$src = '.\tools\microphone'
Copy-Item -LiteralPath "$src\Get-MicLockStatus.ps1" -Destination $work
& $csc /nologo /target:winexe /platform:x64 "/out:$work\SayAllMicLock.exe" "$src\MicLock.cs"
& "$work\Get-MicLockStatus.ps1"
```

JSON 中 `ActiveCapture` 列出可用录音设备，`Capture` 是三种用途的当前默认设备。`Target` 为空时，先检查 `MICLOCK_ENDPOINT_ID` 或 `MICLOCK_ENDPOINT_NAME`。优先按设备 ID 匹配，名称必须完全一致且唯一，中文名中的空格也要保留。登录任务也需要能读取相同的环境变量。

- [安装脚本](../tools/microphone/Install-MicLock.ps1)保存原默认设备，注册并立即启动登录任务。安装后以它返回的 `StatusScript` 为准，`AllCaptureRolesOnTarget` 为 `true` 表示三种用途已统一。[卸载脚本](../tools/microphone/Uninstall-MicLock.ps1)默认尝试恢复此前设置，`-KeepCurrentDefaults` 则保留当前选择。
- [SayAll 诊断](../tools/microphone/diagnose-sayall.ps1)依赖本地配置和日志，输出含设备及进程信息。[等待启动](../tools/microphone/startup/Start-SayAll-Ready.ps1)需要配套客户端和配置。[登录桌面脚本](../tools/microphone/startup/StartupDesktop/startup-desktop.ps1)还会调用外部模式切换程序，登录模式下可能请求关闭窗口。这些程序和配置未附带。

<a name="建模练习"></a>

## [建模练习](../tools/modeling/)

从[收音机](../tools/modeling/radio.py)或[茶具](../tools/modeling/tea.py)开始。需要支持 Cycles、AgX 和 glTF 的 Blender，脚本会重置场景并用 CPU 渲染。下面在独立进程里运行。输出目录按脚本所在位置计算，需要和 `modeling` 文件夹并排。

```powershell
Copy-Item -LiteralPath '.\tools\modeling' -Destination $work -Recurse
New-Item -ItemType Directory -Path "$work\03-新作与教程"
blender --background --factory-startup --python-exit-code 1 --python "$work\modeling\radio.py"
```

在 `03-新作与教程` 下找 `02-海湾收音机` 的 BLEND、GLB 和 PNG。打开 BLEND，在 Blender 文本编辑器中选择“读我 · 如何练习.txt”。把最后一行的 `radio.py` 换成 `tea.py` 可以生成“03-青釉茶席”。

- [提灯](../tools/modeling/lamp.py)需要 `04-灯罩通风环.glb`。[通风环脚本](../tools/modeling/vent.py)关闭了 GLB 导出，只保存工程和预览。需要另外准备同名 GLB，[批量回读](../tools/modeling/review.py)也要求每个 BLEND 配有同名 GLB，并向 `04-生成脚本与验证` 目录写 CSV。
- [导入范例](../tools/modeling/examples.py)读取 `01-可导入范例` 下的 GLB。[网格优化](../tools/modeling/optimize.py)按 `focused` 列表读取八个外部 BLEND。这里没有这些输入。要改用自己的模型，先在副本中把 `B` 设为绝对路径，调整文件清单并建好 `02-本机工程两轮优化` 目录。否则脚本可能无法确认输入文件在指定目录内。

<a name="散热与功耗对比"></a>

## [散热与功耗对比](../tools/power-sampling/)

[定时采样](../tools/power-sampling/采样.ps1)和[另一版测量](../tools/power-sampling/1216/measure.ps1)使用 Windows 的 CIM 数据和厂商控制中心配置。前者还写死了某次运行的窗口句柄，后者按 32 个逻辑处理器计算特定进程占用率。要在别的机器上使用，先在副本中核对窗口、配置文件、处理器数量和传感器名称。

```powershell
Select-String -LiteralPath '.\tools\power-sampling\采样.ps1' -Pattern 'FromHandle|MainOption|Export-Csv'
Test-Path -LiteralPath '.\7zip\7-Zip\7z.exe' -PathType Leaf
```

第一行定位需适配的代码和输出位置，第二行检查对比测试所需的 7-Zip 路径，`False` 表示从当前目录找不到该文件。适配完成后，定时采样用 `-Label` 指定文件名前缀，用 `-Intervals` 指定间隔数，默认 24 个间隔，每隔约三秒采样。预期在脚本旁生成 `前缀.csv` 和 `前缀-process.csv`。

**[电源方案对比](../tools/power-sampling/run-power-ab-test.ps1)会切换系统电源方案。** [启动器](../tools/power-sampling/launch-power-ab-test.ps1)会请求管理员权限。

正式测试依赖 `powercfg`、7-Zip 和硬件性能计数器。脚本按英文名称查询计数器，并按 `Tot:` 识别 7-Zip 总分，中文环境中要核对实际名称和输出格式。

测试会导出原方案、建立副本并对比五组空闲及负载数据。完成后选出的设置会在副本上继续生效。原方案标识见 `state.json` 的 `originalScheme`，对比结果见 `results-latest.json`，默认在 `results` 下保留 `.pow` 备份和测速文本。只想记电量时，可直接用[基础记录脚本](../tools/battery-monitor/记录.ps1)。

<a name="会话与标题"></a>

## [会话与标题](../tools/session-utils/)

[标题工具](../tools/session-utils/update_chat_title.py)只针对当前 Codex 对话。需要 Windows、Python、支持本地应用服务的 `codex.exe` 和默认数据目录。在目标对话已有的终端环境中检查，不要手工填入其他对话的标识。

```powershell
python -I -B -X utf8 '.\tools\session-utils\update_chat_title.py' --check
```

`--check` 不改名。`readable` 表示可读取，`skipped` 表示会跳过子任务或临时会话等。普通终端若没有 `CODEX_THREAD_ID` 或 `CODEX_SESSION_ID`，检查可能失败。

确需改名时，将 `--check` 换成带引号的单行标题，如 `'整理音频样例'`，最多 15 个字符。`updated` 表示已写入并回读，`unchanged` 表示原名相同。

[本地目录维护脚本](../tools/session-utils/local/)依赖特定版本的 SQLite 数据库、备份、校验清单及本地服务，部分代码还需 Python 3.11 以上和 `libzstd.dll`。这些数据没有随附。

[目录生成](../tools/session-utils/local/catalog.py)会写出包含标题和路径的 Markdown，[恢复分支](../tools/session-utils/local/recover.py)和[补全预览](../tools/session-utils/local/preview.py)会改变会话数据。这部分供阅读，不要在日常使用的会话库上试跑。

<a name="终端昼夜配色"></a>

## [终端昼夜配色](../tools/terminal-theme/)

先用 Windows Terminal 打开 PowerShell 7，执行[颜色查询](../tools/terminal-theme/测试.ps1)。它会显示中文样例，在约 18 秒内读取终端回复。脚本仍会读取按键，测试期间请勿输入文字。

**请使用新的练习目录。** 旧版可能把误输的文字、终端配置标识和异常详情写进 `实测.txt`。新版只过滤新增记录，不会清理旧文件。

```powershell
Copy-Item -LiteralPath '.\tools\terminal-theme\测试.ps1' -Destination $work
pwsh -NoProfile -File "$work\测试.ps1"
Get-Content -LiteralPath "$work\实测.txt" -Encoding UTF8
```

新版只记时间和识别到的颜色值。`10;rgb:` 表示前景色，`11;rgb:` 表示背景色。未收到完整的颜色回复或查询出错时，只记时间和 `No OSC reply`。

[显色测试](../tools/terminal-theme/显色测试.py)与[高亮测试](../tools/terminal-theme/高亮测试.py)另需 Python、Pillow 和 `pywin32`，它们会读取前台测试窗口的屏幕像素，分别把读数写入 `渲染读数.txt` 和 `高亮测试.txt`。

[昼夜同步器](../tools/terminal-theme/PwshThemeSync.cs)是 C# 源码，需另行编译。它监听系统的应用明暗设置，并会替换 Windows Terminal 的 `settings.json`。启用前先备份配置。只做上面的颜色查询时无需改配置。

1. 同步器只查找应用包版 Windows Terminal 的 `LocalState`。把[日间着色器](../tools/terminal-theme/日间.hlsl)和[夜间着色器](../tools/terminal-theme/夜间.hlsl)复制到那里，副本分别命名为 `Pwsh-Day-Composer.hlsl` 和 `Pwsh-Night-Composer.hlsl`。程序按这两个英文文件名查找。
2. 需有 UTF-8 编码的 `settings.json`，主题 `theme` 设为 `system`，且恰好有两处 `experimental.pixelShaderPath` 的值匹配上述英文文件名。同步器只替换已匹配的值，不会补建设置。
3. 运行编译后的程序，切换系统应用的浅色或深色模式，核对两处文件名是否同时变化。`--stop` 只停止监听，需要恢复旧配色时用备份还原。
