# 开发项目归档

这里收录了 **69 个项目目录**，共 **9,889 个文件**。文件数只统计下表列出的项目，不含首页和 `docs/` 下的使用说明与辅助工具。同一作品可能有多个版本。

[先试一个网页](#先试一个网页) · [中文路径与编码](#中文路径与编码) · [运行前的检查](#运行前的检查) · [恢复上游基线](#恢复上游基线) · [许可与署名](#许可与署名)

## 分类导航

按用途打开中文指南，查看每个项目的入口和所需环境。想直接找源码，点最右侧的目录数跳到本页项目表。也可以按 `Ctrl+F` 搜索中文名或目录名。

| 要做什么 | 中文指南 | 本页项目表 |
| --- | --- | ---: |
| 试玩网页、查看 Godot 工程或联机源码 | [游戏与互动作品](./docs/games.md) | [11 个目录](#游戏与互动作品) |
| 找桌面端、网页端、移动端或服务端 | [应用](./docs/apps.md) | [14 个目录](#应用) |
| 确认插件对应的软件和安装条件 | [插件与扩展](./docs/extensions.md) | [7 个目录](#插件与扩展) |
| 查找脚本、输入文件和运行条件 | [实用工具](./docs/tools.md) | [10 个目录](#实用工具) |
| 阅读课程源码、打开练习工程 | [实验与练习](./docs/labs.md) | [9 个目录](#实验与练习) |
| 把改动还原到指定的上游版本 | [上游项目改动](./docs/changes.md) | [7 个目录](#上游项目改动) |
| 查找旧版、对照快照或阅读补丁 | [历史版本与阶段快照](./docs/history.md) | [11 个目录](#历史版本与阶段快照) |

## 先试一个网页

1. 在 GitHub 仓库首页选择 **Code → Download ZIP**，解压后打开同时含有 `README.md`、`games` 和 `labs` 的目录。下文称它为归档根目录。
2. 用浏览器打开本地的 [`labs/web/index.html`](./labs/web/index.html)。点一次「加 1」，数字会从 0 变成 1。
3. 想试小游戏，可以打开 [`games/pixel-algorithms/像素算法小游戏.html`](./games/pixel-algorithms/%E5%83%8F%E7%B4%A0%E7%AE%97%E6%B3%95%E5%B0%8F%E6%B8%B8%E6%88%8F.html)。用方向键或 WASD 让绿色方块碰到蓝色方块，按 E 选择算法。

这两个网页都可以直接在本地打开，无需安装依赖。GitHub 上的文件链接用于查看源码。其他项目请按分类指南准备环境。

## 中文路径与编码

在归档根目录打开 PowerShell。以 [`labs/csharp/C sharp/作业/Program.cs`](./labs/csharp/C%20sharp/%E4%BD%9C%E4%B8%9A/Program.cs) 为例，用引号包住含空格的完整路径。`-LiteralPath` 会把路径中的方括号等字符按原样处理。

~~~powershell
$file = '.\labs\csharp\C sharp\作业\Program.cs'
Test-Path -LiteralPath $file -PathType Leaf
Get-Content -LiteralPath $file -Encoding UTF8 -TotalCount 12
~~~

第一条检查应返回 `True`，接着能看到 `namespace Experiment5` 和中文注释。若返回 `False`，先确认当前目录和文件名。网页链接里的 `%20` 表示空格，命令行里请直接写空格和中文原名。

本页和分类指南使用 UTF-8。遇到乱码时，先别保存。用编辑器的「通过编码重新打开」依次试 UTF-8 和 GBK，确认中文显示正确后再另存副本。运行历史版的 UTF-8 脚本时，建议使用 PowerShell 7（`pwsh`），避免 Windows PowerShell 5.1 按本机默认编码读取无 BOM 的文件。

[`labs/c-and-cpp/`](./labs/c-and-cpp/) 中有 26 份 GBK 源码。用 Python 运行[转换工具](./docs/prepare_labs.py)，先预览列表。需要 UTF-8 副本时再执行第二条命令，输出目录必须尚不存在。

~~~powershell
python -X utf8 docs/prepare_labs.py
python -X utf8 docs/prepare_labs.py --output '..\实验源码 UTF-8'
~~~

转换工具只把这 26 份源码按原层级写入新目录下的 `c-and-cpp/`，保留原文件。其他工程文件仍在归档里。单独使用 `-X utf8` 只会启用 Python 的 UTF-8 模式。编译前请查看[实验与练习指南](./docs/labs.md#路径与中文显示)。

## 运行前的检查

- **先留一份原件。** 在工作副本里补配置、装依赖或编译。归档可能缺少模型、素材和构建产物，部分目录只保存了改动。运行会修改系统设置的脚本前，先看对应指南和恢复步骤。
- **《劈山》缺 8 张 Mossy Cavern 直接裁切图。** 对照[素材清单](./games/pishan/assets/map/mossy-cavern/art-manifest.json)中的 `runtime_assets` 和[素材使用说明](./games/pishan/notices/Mossy-Cavern.txt)，从有权使用的原工程补齐原路径下的 PNG，再让 Godot 重新导入。`.import` 文件只保存导入信息。
- **《四季同行》需要另装依赖。** 旧说明提到已包含 `ws`，本归档没有附带该模块。请在副本里按[依赖清单](./games/seasons-together/source/app/package.json)安装，再按[《四季同行》启动步骤](./docs/games.md#四季同行)检查演示入口。
- **查看首版归档。** `068bbb6` 是分 7 批归档后的首个完整快照。后续提交增加了中文使用指南和兼容性修复。要看首版，在 GitHub 的提交列表中打开 `068bbb6`，选择 **Browse files**。本地克隆若含该提交，也可以用 `git show 068bbb6:README.md` 查看首版索引。
- **查找作品的早期版本。** 原项目的提交历史没有迁入，请查看[历史快照](./docs/history.md)。历史游戏快照以源码为主，缺失的素材需从对应原工程补配。补丁可能缺少上下文，应用前先核对基线、目录层级和行尾格式。

## 许可与署名

本归档没有统一的再许可条款。源码、第三方组件、音乐、图像及字体等分别受其原许可约束。请保留目录中的许可、署名和第三方声明。许可不明的内容在分享或再利用前须另行确认授权。

例如，《劈山》的[代码许可](./games/pishan/LICENSE.txt)与[第三方素材声明](./games/pishan/notices/)分开存放。查看 AutoCut Pro 的旧版时，也请一并阅读[许可](./history/autocut-pro/LICENSE)和[来源说明](./history/autocut-pro/NOTICE)。

## 游戏与互动作品

[查看中文指南](./docs/games.md) · [返回分类导航](#分类导航)

| 项目 | 目录 | 文件数 |
| --- | --- | ---: |
| 劈山 · 弓索捷径 | [games/bow-route](./games/bow-route/) | 12 |
| 数字对决 · 求解器、网页与 Android 版 | [games/digit-duel](./games/digit-duel/) | 42 |
| 迷宫 · 控制台与图形界面 | [games/maze](./games/maze/) | 5 |
| 取件码消消乐 · 网页与 Neon 版 | [games/pickup-match](./games/pickup-match/) | 19 |
| 劈山 14.1 · Godot 工程 | [games/pishan](./games/pishan/) | 1,920 |
| 劈山 · 分镜与矢量绘制工具 | [games/pishan-storyboard](./games/pishan-storyboard/) | 77 |
| 像素算法小游戏 | [games/pixel-algorithms](./games/pixel-algorithms/) | 1 |
| 雨中磨坊 · 网页场景 | [games/rainy-mill](./games/rainy-mill/) | 23 |
| 四季同行 · 14.1 合集内的 2.1.0 网页与联机工程 | [games/seasons-together](./games/seasons-together/) | 233 |
| 三作合集 · 启动器、画册与复拍工具 | [games/trilogy-tools](./games/trilogy-tools/) | 38 |
| 云钟山境 · 轻行版、建模与行走优化 | [games/yunzhong](./games/yunzhong/) | 93 |

## 应用

[查看中文指南](./docs/apps.md) · [返回分类导航](#分类导航)

| 项目 | 目录 | 文件数 |
| --- | --- | ---: |
| 桌面消息工作台 · 前端与服务端 | [apps/agent-desk](./apps/agent-desk/) | 25 |
| AgentHub Desktop · Electron 桌面端 | [apps/agenthub-desktop](./apps/agenthub-desktop/) | 670 |
| 网络切换台 · 桌面界面与路由切换 | [apps/connection-switcher](./apps/connection-switcher/) | 8 |
| 体重记录 · 桌面窗口、天气与趋势图 | [apps/daily-weight](./apps/daily-weight/) | 7 |
| 小栖 · Web、Android 与 Windows 客户端和服务端 | [apps/homechat](./apps/homechat/) | 38 |
| 图像区域修复 · 界面与推理代码 | [apps/image-repair](./apps/image-repair/) | 3 |
| 轻量验机 · 采样、对比与图表 | [apps/inspection-lite](./apps/inspection-lite/) | 15 |
| LaptopCheck · 电脑检测与对比 | [apps/laptopcheck](./apps/laptopcheck/) | 90 |
| LinkScribe · 链接下载与媒体处理 | [apps/linkscribe](./apps/linkscribe/) | 37 |
| 本地模型启动与轻量界面 | [apps/local-runner](./apps/local-runner/) | 5 |
| 映室 · 本地照片处理工作台 | [apps/photo-studio](./apps/photo-studio/) | 9 |
| 竖屏播放器 · 歌词匹配、缓存、封面与全屏窗口 | [apps/portrait-player](./apps/portrait-player/) | 32 |
| 日常记录看板 · React 与 Android 源码 | [apps/student-dashboard](./apps/student-dashboard/) | 59 |
| 桌面工作台 · 编辑、检索、附件与模型预览 | [apps/workbench](./apps/workbench/) | 57 |

## 插件与扩展

[查看中文指南](./docs/extensions.md) · [返回分类导航](#分类导航)

| 项目 | 目录 | 文件数 |
| --- | --- | ---: |
| Alma · 额度侧栏、模型标记、路由与任务处理 | [extensions/alma](./extensions/alma/) | 12 |
| 桌面额度表与窗口跟随 | [extensions/desktop-meter](./extensions/desktop-meter/) | 1 |
| Docker Desktop · 汉化校验、打包与安装脚本 | [extensions/docker-localization](./extensions/docker-localization/) | 2 |
| DSH · 桌面组件与标题插件 | [extensions/dsh](./extensions/dsh/) | 37 |
| MaiBot · 消息合并、回复调度与本地插件 | [extensions/maibot](./extensions/maibot/) | 22 |
| Alma · 最近消息排序补丁 | [extensions/search-order](./extensions/search-order/) | 1 |
| Antigravity · 界面汉化工具 | [extensions/ui-localization](./extensions/ui-localization/) | 7 |

## 实用工具

[查看中文指南](./docs/tools.md) · [返回分类导航](#分类导航)

| 项目 | 目录 | 文件数 |
| --- | --- | ---: |
| 音频分析和音量测量脚本 | [tools/audio-analysis](./tools/audio-analysis/) | 9 |
| 电池功耗记录与传感器 | [tools/battery-monitor](./tools/battery-monitor/) | 5 |
| 手机壳建模与几何验证脚本 | [tools/case-cad](./tools/case-cad/) | 28 |
| 桌面与 Start11 整理脚本 | [tools/desktop-organizer](./tools/desktop-organizer/) | 5 |
| 内屏切换快捷键 | [tools/display-switch](./tools/display-switch/) | 2 |
| 麦克风锁与启动诊断 | [tools/microphone](./tools/microphone/) | 7 |
| 建模范例、灯具、茶具与网格优化 | [tools/modeling](./tools/modeling/) | 7 |
| 散热与功耗对比采样 | [tools/power-sampling](./tools/power-sampling/) | 4 |
| 会话目录维护与标题工具 | [tools/session-utils](./tools/session-utils/) | 11 |
| PowerShell · 昼夜配色与着色器 | [tools/terminal-theme](./tools/terminal-theme/) | 8 |

## 实验与练习

[查看中文指南](./docs/labs.md) · [返回分类导航](#分类导航)

| 项目 | 目录 | 文件数 |
| --- | --- | ---: |
| MATLAB · 声音合成与信号处理实验 | [labs/audio](./labs/audio/) | 8 |
| C 与 C++ 练习 | [labs/c-and-cpp](./labs/c-and-cpp/) | 42 |
| C# 练习 | [labs/csharp](./labs/csharp/) | 17 |
| 数据结构 · 编码、图算法、迷宫与校园导游 | [labs/data-structures](./labs/data-structures/) | 17 |
| 衍射微课 · 原理演示与渲染 | [labs/diffraction](./labs/diffraction/) | 6 |
| Godot 入门场景 | [labs/godot](./labs/godot/) | 5 |
| 个人主页模板 · 单页布局与交互 | [labs/homepage](./labs/homepage/) | 1 |
| 视频超分辨率 · 网络训练、逐帧重建与结果复核 | [labs/video-sr](./labs/video-sr/) | 9 |
| 网页交互练习 | [labs/web](./labs/web/) | 1 |

## 上游项目改动

[查看中文指南](./docs/changes.md) · [返回分类导航](#分类导航)

| 项目 | 目录 | 文件数 |
| --- | --- | ---: |
| Hermes · 消息处理与后台任务改动 | [changes/hermes](./changes/hermes/) | 4 |
| MaiBot · 本地实现与回归测试 | [changes/maibot](./changes/maibot/) | 40 |
| RVC · 实时音频与动态曲线改动 | [changes/rvc](./changes/rvc/) | 14 |
| SayAll · 蓝牙、送音、窗口与重连改动 | [changes/sayall](./changes/sayall/) | 50 |
| Codex 主题 · Windows 安装与回归测试 | [changes/themes](./changes/themes/) | 4 |
| TradingAgents · 调用逻辑与冒烟测试 | [changes/tradingagents](./changes/tradingagents/) | 3 |
| 图吧 · 检测、对比与报告导出改动 | [changes/tubatools](./changes/tubatools/) | 36 |

## 历史版本与阶段快照

[查看中文指南](./docs/history.md) · [返回分类导航](#分类导航)

| 项目 | 目录 | 文件数 |
| --- | --- | ---: |
| AutoCut Pro · V3 课程版、早期差异与评测脚本 | [history/autocut-pro](./history/autocut-pro/) | 54 |
| 双游 · 独立玩法、调试工具和开发补丁 | [history/game-modules](./history/game-modules/) | 112 |
| 小栖 · 各轮界面与服务端备份 | [history/homechat](./history/homechat/) | 112 |
| LaptopCheck · 便携版源码快照 | [history/laptopcheck](./history/laptopcheck/) | 86 |
| 移动端 · 小栖与数字对决后续修订 | [history/mobile](./history/mobile/) | 9 |
| 劈山 · 不同阶段的脚本、场景与着色器 | [history/pishan](./history/pishan/) | 3,294 |
| SayAll · 送音修订候选源码 | [history/sayall](./history/sayall/) | 149 |
| 四季同行 · 早期原型、联机开发版与合集快照 | [history/seasons](./history/seasons/) | 873 |
| 桌面工具与插件早期版本 | [history/utilities](./history/utilities/) | 103 |
| 视频超分辨率 · 早期训练、视频处理与可视化差异 | [history/video-sr](./history/video-sr/) | 3 |
| 桌面工作台 · 早期版本与迭代源码 | [history/workbench](./history/workbench/) | 1,151 |

## 恢复上游基线

`changes/` 下的 7 个目录只保存选定的文件。先在新副本中切换到表中的基线提交，再把对应目录里的文件按相对路径复制到上游仓库根目录。归档可能没有记录删除、改名和文件模式的变化。各项目的补充说明见[上游项目改动指南](./docs/changes.md)。

| 覆盖目录 | 公开上游 | 基线提交 | 许可 |
| --- | --- | --- | --- |
| [changes/hermes](./changes/hermes/) | [NousResearch/hermes-agent](https://github.com/NousResearch/hermes-agent) | [942adf617910f50a39f41bd200d8083bf4cb2bed](https://github.com/NousResearch/hermes-agent/commit/942adf617910f50a39f41bd200d8083bf4cb2bed) | [许可文件](./changes/hermes/LICENSE) |
| [changes/maibot](./changes/maibot/) | [Mai-with-u/MaiBot](https://github.com/Mai-with-u/MaiBot) | [c006827766467f010c387de4e684690986799d47](https://github.com/Mai-with-u/MaiBot/commit/c006827766467f010c387de4e684690986799d47) | [许可文件](./changes/maibot/LICENSE) |
| [changes/rvc](./changes/rvc/) | [RVC-Project/Retrieval-based-Voice-Conversion-WebUI](https://github.com/RVC-Project/Retrieval-based-Voice-Conversion-WebUI) | [81eed5e8f68b6bed1789f682fe78cdd324495afc](https://github.com/RVC-Project/Retrieval-based-Voice-Conversion-WebUI/commit/81eed5e8f68b6bed1789f682fe78cdd324495afc) | [许可文件](./changes/rvc/LICENSE) |
| [changes/sayall](./changes/sayall/) | [GetSayAll/remote-mic-app-windows](https://github.com/GetSayAll/remote-mic-app-windows) | [e5374a9d9232afaf1024d4545353a4463608d11e](https://github.com/GetSayAll/remote-mic-app-windows/commit/e5374a9d9232afaf1024d4545353a4463608d11e) | [许可文件](./changes/sayall/LICENSE) |
| [changes/themes](./changes/themes/) | [Ax-For/codex-themes](https://github.com/Ax-For/codex-themes) | [b7f0d920f353bede9006cace54fcc66f378640e5](https://github.com/Ax-For/codex-themes/commit/b7f0d920f353bede9006cace54fcc66f378640e5) | [许可文件](./changes/themes/LICENSE) |
| [changes/tradingagents](./changes/tradingagents/) | [TauricResearch/TradingAgents](https://github.com/TauricResearch/TradingAgents) | [04f434e86db88e7707bf16db8ed7183f9764fe26](https://github.com/TauricResearch/TradingAgents/commit/04f434e86db88e7707bf16db8ed7183f9764fe26) | [许可文件](./changes/tradingagents/LICENSE) |
| [changes/tubatools](./changes/tubatools/) | [luolangaga/tubatools](https://github.com/luolangaga/tubatools) | [7e49da79af28b37fcd8cbe31139e8e84b3078ae6](https://github.com/luolangaga/tubatools/commit/7e49da79af28b37fcd8cbe31139e8e84b3078ae6) | [许可文件](./changes/tubatools/LICENSE) |

### 在新目录中恢复 Hermes

准备好支持 `git switch` 的 Git 和 Windows 自带的 `robocopy`。在归档根目录打开 PowerShell，确认上一级目录可写且没有 `restore-hermes`。复制整个代码块运行。命令会联网克隆公开上游，只在新副本里覆盖文件。

~~~powershell
& {
    $ErrorActionPreference = 'Stop'
    $PSNativeCommandUseErrorActionPreference = $false
    if (-not (Test-Path -LiteralPath './changes/hermes/run_agent.py' -PathType Leaf)) {
        throw '请先进入归档根目录并确认 Hermes 文件齐全。'
    }
    if (Test-Path -LiteralPath '../restore-hermes') {
        throw '目标目录已存在，请先保留原目录并另选新位置。'
    }

    git clone -n https://github.com/NousResearch/hermes-agent.git ../restore-hermes
    if ($LASTEXITCODE -ne 0) { throw '克隆失败，已停止。' }
    git -C ../restore-hermes switch --detach 942adf617910f50a39f41bd200d8083bf4cb2bed
    if ($LASTEXITCODE -ne 0) { throw '无法切换到指定提交，未复制文件。' }

    robocopy .\changes\hermes ..\restore-hermes /E /IS /IT /R:1 /W:1
    if ($LASTEXITCODE -ge 8) { throw '复制失败，请检查上方的文件清单。' }
    git -C ../restore-hermes -c core.quotepath=false status --short --untracked-files=all
    if ($LASTEXITCODE -ne 0) { throw '无法查看工作区状态。' }
    git -C ../restore-hermes -c core.quotepath=false diff --stat
    if ($LASTEXITCODE -ne 0) { throw '无法查看差异统计。' }
}
~~~

`robocopy` 返回 1 表示已复制文件，返回 8 或更高表示有复制失败。请核对复制报告和 `git status` 中的新增、修改项。`git diff --stat` 不含未跟踪的新文件。`-c core.quotepath=false` 让这两条命令直接显示中文路径，不会修改全局设置。确认差异符合预期后再构建。

恢复其他项目时，按表替换上游地址、提交号和覆盖目录。把示例里所有 `../restore-hermes` 与 `..\restore-hermes` 换成同一个新目录，并把开头的 `run_agent.py` 检查改为目标项目中实际存在的文件。

[返回分类导航](#分类导航)
