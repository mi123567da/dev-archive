# 上游项目改动指南

[返回仓库首页](../README.md) · [浏览全部改动](../changes/)

`changes/` 里的 7 个目录各自保存一组新增或修改过的文件。装好 Node.js 后，可以用模拟数据检查 [SayAll 的按键处理](#sayall) 或 [图吧的中文报告](#tubatools)。运行完整应用还需要对应版本的上游源码。

| 项目 | 可以先试什么 | 对应的上游提交 |
| --- | --- | --- |
| [Hermes](#hermes) | 检查后台复盘结束后能否正常释放资源 | [hermes-agent · 942adf61](https://github.com/NousResearch/hermes-agent/commit/942adf617910f50a39f41bd200d8083bf4cb2bed) |
| [MaiBot](#maibot) | 检查中文回复的分段、错字和引用 | [MaiBot · c0068277](https://github.com/Mai-with-u/MaiBot/commit/c006827766467f010c387de4e684690986799d47) |
| [RVC](#rvc) | 核对模型路径，试用实时变声 | [RVC WebUI · 81eed5e8](https://github.com/RVC-Project/Retrieval-based-Voice-Conversion-WebUI/commit/81eed5e8f68b6bed1789f682fe78cdd324495afc) |
| [SayAll](#sayall) | 模拟 RC003 遥控器按键 | [SayAll Windows · e5374a9d](https://github.com/GetSayAll/remote-mic-app-windows/commit/e5374a9d9232afaf1024d4545353a4463608d11e) |
| [Codex 主题](#themes) | 检查安装参数能否完整传递 | [codex-themes · b7f0d920](https://github.com/Ax-For/codex-themes/commit/b7f0d920f353bede9006cace54fcc66f378640e5) |
| [TradingAgents](#tradingagents) | 查看参数，按需生成中文摘要 | [TradingAgents · 04f434e8](https://github.com/TauricResearch/TradingAgents/commit/04f434e86db88e7707bf16db8ed7183f9764fe26) |
| [图吧工具箱](#tubatools) | 检查验机报告和两次结果的对比 | [tubatools · 7e49da79](https://github.com/luolangaga/tubatools/commit/7e49da79af28b37fcd8cbe31139e8e84b3078ae6) |

## 从归档根目录开始

在资源管理器中打开能同时看到 `README.md` 和 `changes` 的目录，为每个项目单独打开 PowerShell。路径有中文或空格时，保留命令里的引号和 `-LiteralPath`。看源码用 UTF-8，Python 示例用 `-X utf8`。

- **直接检查**的命令从这里运行即可。使用支持 `node --test` 的 Node.js。
- **还原后检查**的项目，按[首页的上游恢复说明](../README.md)在归档旁新建独立副本，版本选上表对应的提交。例如 MaiBot 放在 `../restore-maibot`，把 `changes/maibot/` **里面的文件和子目录**按原层级复制到副本根目录。确认副本内能直接看到 `src/main.py`，不要多套一层 `maibot`。已按首页完成覆盖的项目可直接使用。
- 按对应版本的上游说明安装依赖。Python 项目分别使用独立环境，先激活目标项目的环境。若切换目录失败，先核对副本位置。若提示缺少模块，先核对当前环境和文件是否齐全。

## Hermes

[Telegram 消息处理](../changes/hermes/gateway/platforms/telegram.py)负责长消息分段和回复。[代理主程序](../changes/hermes/run_agent.py)在后台复盘对话，汇总记忆和技能的更新。

**还原后检查**　需要 Python、上游运行依赖和 pytest。归档缺少 `agent/`、`hermes_cli/` 等模块。实际连接 Telegram 还需要 `python-telegram-bot` 和机器人配置。

```powershell
Set-Location -LiteralPath '../restore-hermes'
python -X utf8 -m pytest -q 'tests/run_agent/test_background_review.py'
```

[后台复盘的 4 个测试](../changes/hermes/tests/run_agent/test_background_review.py)用模拟代理检查资源释放顺序、后台审批、标准输出和摘要。全部通过时应看到 `4 passed`。摘要中的 `Self-improvement review` 指后台复盘，`Memory updated` 表示记忆已更新。这组测试不发送 Telegram 消息。

## MaiBot

[启动流程](../changes/maibot/src/main.py)安排图片路径维护和表情缓存清理。[回复处理](../changes/maibot/src/chat/utils/utils.py)负责分段和错别字模拟，[记忆查询](../changes/maibot/src/maisaka/builtin_tool/query_memory.py)处理“今天”“刚才”等相对时间。

**还原后检查**　需要 Python、上游运行依赖、pytest 和 pytest-asyncio。归档缺少完整的配置加载模块和插件运行环境。接入聊天平台前还要按上游说明准备机器人与模型配置。

```powershell
Set-Location -LiteralPath '../restore-maibot'
python -X utf8 -m pytest -q 'pytests/maisaka/test_reply_before_post_process.py'
```

[回复处理的 8 个测试](../changes/maibot/pytests/maisaka/test_reply_before_post_process.py)应全部通过。其中一项检查跳过后处理时，“第一句。第二句。”会保留在同一条消息里。

**中文回复偶尔出现错字**时，可在高级配置的“后处理”里关闭“启用错别字”。[配置定义](../changes/maibot/src/config/official_configs.py)中 `chinese_typo.enable` 默认开启，模拟错字和回复分段可以分别控制。

## RVC

[实时变声窗口](../changes/rvc/realtime_gui.py)可以选择输入和输出设备、录音或转换音频文件。[动态曲线](../changes/rvc/tools/dynamic_curve.py)会随人声变化调整不同频段的增益。

**还原后检查**　需要 Python、匹配的 PyTorch 与 torchaudio、FreeSimpleGUI、sounddevice、FAISS、pedalboard 等依赖，以及 HuBERT 和有权使用的音色模型。以下文件未随改动提供，先检查副本还缺哪些。

```powershell
Set-Location -LiteralPath '../restore-rvc'
$files = 'tools/file_io.py', 'tools/cuda_graph.py', 'infer/hubert.py', 'configs/device_groups.json'
$files | Where-Object { -not (Test-Path -LiteralPath $_ -PathType Leaf) }
```

如果列出文件名，先从匹配的完整工程补齐。没有输出只说明这四项存在。资源和依赖齐全后，在同一窗口运行 `python -X utf8 -u './realtime_gui.py'`，应打开“RVC 实时变声”。

**中文路径**　同时使用本目录的 `realtime_gui.py` 和[模型与索引读取模块](../changes/rvc/infer/rtrvc.py)。修复版在 Windows 上允许 `.pth` 和 `.index` 的文件名、父目录含中文或空格。界面优先按 UTF-8 读取 `config.json` 和 `model_presets.json`，解码失败时回退到原有读取方式。

1. 只使用来源可信的模型权重和索引。在“高级设置”中选择 `.pth` 及配套的 `.index`。不用索引时将 `Index Rate`（索引权重）调为 0，修复版会跳过索引检查。
2. 点击“刷新设备”，选择麦克风和耳机，再点击“开始变声”。若显示“运行中”，试说一句，听完点击“停止变声”。
3. 若使用 [PowerShell 启动脚本](../changes/rvc/launch-new-audio.ps1)，请保留脚本的 UTF-8 BOM，方便 Windows PowerShell 5.1 识别中文。启动异常时查看副本的 `logs/launch_latest.log`。

**遇到路径报错时**　若提示 FAISS 不支持文件流读取，只需把索引复制到全英文路径并重新选择，或将索引权重设为 0。未应用修复的旧版实时界面会拒绝任何非 ASCII 字符，模型和索引的文件名及各级目录都要用英文或数字命名，不用索引时还应清空索引框。

**验证范围**　在 Windows 上使用 Python 3.12.9、NumPy 1.26.4，分别搭配 `faiss-cpu` 1.13.0 和 1.16.1，各有 13 项测试通过。用 3 个向量建立 IVF 索引，实测了从中文路径读取、重建向量和检索。`.pth` 仅检查了加载参数，尚未加载真实模型权重，也未验证完整图形界面、音频设备和变声效果。

## SayAll

[调度台主界面](../changes/sayall/src/App.vue)提供“遥控器”“亮度调节”和“主题壁纸”三个入口。遥控器部分处理 RC001、RC003 的按键与语音，[重连逻辑](../changes/sayall/crates/sayall-windows/src/reconnect.rs)控制断开后每次重试的等待时间。

**直接检查**　[RC003 按键测试](../changes/sayall/hardware/RC003/helper/agent/agent_logic_test.mjs)用 Node.js 模拟按键数据，无需配对设备。

```powershell
node './changes/sayall/hardware/RC003/helper/agent/agent_logic_test.mjs'
```

预期每项显示 `PASS`，末行的通过数与总数相等。蓝牙重连和麦克风送音仍要用实机确认。

**打开桌面应用**　还原到 `../restore-sayall` 后，确认有根目录的 `Cargo.toml`、`crates/sayall-core` 和完整前端。桌面端需要 Windows、Rust、Tauri 2 和 WebView2。根据[依赖版本](../changes/sayall/pnpm-lock.yaml)和[启动命令](../changes/sayall/package.json)，可用 Node.js 22.12 或更高版本搭配 pnpm 10.15.0。

在副本根目录依次运行 `pnpm install --frozen-lockfile`、`pnpm tauri:dev`。窗口标题为“调度台”，可先打开“遥控器”下的“连接”查看设备。

<a id="themes" name="themes"></a>

## Codex 主题

[Windows 安装脚本](../changes/themes/studio/scripts/windows/install.ps1)把安装信息转成 UTF-8 字节，再用 Base64URL 编码后交给 [Node.js 安装程序](../changes/themes/studio/src/install-transaction.mjs)，用于处理主题文件与开始菜单快捷方式。

**还原后检查**　需要 Node.js 和完整的 `studio/`。归档缺少 `studio/src/process-identity.mjs`、主题资源和 Windows 脚本的 `lib/` 目录。

```powershell
Set-Location -LiteralPath '../restore-themes'
node --test './studio/test/windows-powershell-json-transport.test.mjs'
```

[参数传递测试](../changes/themes/studio/test/windows-powershell-json-transport.test.mjs)故意传入空对象。子进程应识别参数并拒绝缺少字段的数据，外层测试应显示 1 项通过。这项测试仅检查参数传递。要验证中文路径，还需实际安装。正式安装需要 Windows 上的 Codex，`-SkipApply` 只跳过首次应用，仍会写入安装目录和开始菜单。

## TradingAgents

[示例脚本](../changes/tradingagents/scripts/codex_run_graph_smoke.py)调用[分析流程](../changes/tradingagents/tradingagents/graph/trading_graph.py)，默认只选市场分析，要求模型用中文输出。命令参数和进度提示仍用英文。

**还原后检查**　需要 Python、上游 TradingAgents 包及 LangGraph、yfinance 等依赖。归档缺少 `tradingagents/default_config.py` 和数据接口实现。先用 `--help` 查看选项，暂不启动分析。

```powershell
Set-Location -LiteralPath '../restore-tradingagents'
python -X utf8 -m scripts.codex_run_graph_smoke --help
```

帮助中应有 `--ticker`、`--date`、`--analysts` 和 `--output-language`。默认语言参数为 `Chinese`。

**按需联网运行**　去掉 `--help` 会向模型和行情服务发出请求，可能产生费用。先在独立测试环境中配置专用的 `DEEPSEEK_API_KEY`，确认没有混用其他服务的密钥。脚本在缺少该变量时会把 `OPENAI_API_KEY` 当作 DeepSeek 密钥使用。

完成时应看到 `stage=propagate_done`。用 UTF-8 打开副本中的 `run_artifacts/graph_smoke_summary.json`，查看 `final_trade_decision` 和详细日志路径 `state_log`。再次运行会覆盖同名摘要。

<a id="tubatools" name="tubatools"></a>

## 图吧工具箱

[验机报告渲染脚本](../changes/tubatools/TubaWinUi3.WinUI3/Assets/Benchmark/inspection-report.js)展示 CPU、GPU 成绩和传感器读数。[导出逻辑](../changes/tubatools/TubaWinUi3.WinUI3/Services/InspectionReportHtml.cs)把数据和脚本放进同一个 HTML 文件，便于离线查看。

**直接检查**　[报告测试](../changes/tubatools/TubaWinUi3.Tests/inspection-report.test.mjs)用 Node.js 和内置样例生成页面内容，无需运行硬件测试。

```powershell
node --test './changes/tubatools/TubaWinUi3.Tests/inspection-report.test.mjs'
```

预期 5 项通过。测试会检查没有功耗数据时是否显示“未获取”，以及对比报告能否区分改善与退步。测试只在内存里检查页面，不会生成报告文件。

**导出实际报告**　还原到 `../restore-tubatools` 后，按 [WinUI 3 项目配置](../changes/tubatools/TubaWinUi3.WinUI3/TubaWinUi3.csproj)准备 Windows、.NET 10、Windows SDK 和 WebView2。还要补齐后端、LibreHardwareMonitor、`Strings` 下的语言资源及实测所用的 CPU-Z、FurMark。

在[验机数据对比窗口](../changes/tubatools/TubaWinUi3.WinUI3/Pages/InspectionComparisonWindow.cs)点击“导入数据文件夹…”，选择包含 `result.json` 的记录目录或“数据”目录。选两条不同记录，点击“导出对比报告…”。“清灰前后对比”要求同一台电脑、相同工具版本和参数，并按时间先后选择。条件不符时切换到“不同机型对比”查看原始数值。

**编码提醒**　若还要使用 [AIDA64 自动启动功能](../changes/tubatools/TubaWinUi3.WinUI3/Services/Aida64AutoLaunchService.cs)，请保留原有 `aida64.ini` 的编码。这里处理的文件是 ANSI/GBK 格式，直接另存为 UTF-8 可能导致中文乱码。
