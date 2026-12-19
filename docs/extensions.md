# 插件、桌面组件与汉化工具

[返回项目索引](../README.md) · [浏览 extensions 目录](../extensions/)

第一次看这个目录，可以先跑 [Alma 额度自测](#alma-聊天扩展)，也可以[查一句中文译文](#只查译文)。这两步都不需要登录。

| 想做什么 | 入口 |
| --- | --- |
| 查模型额度、给回复加落款 | [Alma 聊天扩展](#alma-聊天扩展) |
| 在 Codeg 窗口旁显示额度 | [Codeg 桌面额度表](#codeg-桌面额度表) |
| 核对 Docker Desktop 的汉化包 | [Docker Desktop 汉化](#docker-desktop-汉化) |
| 看桌宠、按对话内容更新标题 | [DSH 桌宠和会话标题](#dsh-桌宠和会话标题) |
| 合并消息、调整回复节奏或定时发言 | [MaiBot 消息插件](#maibot-消息插件) |
| 按最近聊天时间排列搜索结果 | [Alma 搜索排序补丁](#alma-搜索排序补丁) |
| 查译文、检查汉化状态或还原 | [Antigravity 界面汉化](#antigravity-界面汉化) |

所有 PowerShell 示例都从**仓库根目录**运行。用文件管理器打开能看到 `extensions` 的那一层，在此处打开 PowerShell 7。路径含中文或空格时保留引号，源码和词典按 UTF-8 读取。先列出目录，应看到 7 项。

```powershell
Get-ChildItem -LiteralPath './extensions' -Directory -Name
```

带 `node` 的示例建议使用 Node.js 22 或 24。文中的「宿主」指负责加载插件的应用，例如 Alma 或 MaiBot。下面的预期结果依据源码，离线测试不涵盖宿主界面。涉及写文件、替换程序或发送消息时，请使用副本或隔离的测试环境。

## Alma 聊天扩展

[Alma 目录](../extensions/alma/) 下有四个独立插件。每个子目录的 `manifest.json` 指定了 `main` 入口。要在 Alma 中试用，按宿主的本地插件加载方式选中单个子目录，保留同目录下的配套文件。

### GPT 与 Argon 额度

[插件入口](../extensions/alma/model-quota-sidebar/index.js) 负责启动和退出，[额度逻辑](../extensions/alma/model-quota-sidebar/lib.mjs) 负责查询、缓存和显示。先用[模拟数据自测](../extensions/alma/model-quota-sidebar/test/selftest.mjs)检查额度计算、命令注册和断线提示，无需运行 Alma 或 Magpie。

```powershell
node --test './extensions/alma/model-quota-sidebar/test/selftest.mjs'
```

终端会列出各项结果和通过、失败数。按[插件清单](../extensions/alma/model-quota-sidebar/manifest.json)要求，宿主需为 Alma 0.4.0 或更高版本。要看真实数据，还需本地 Magpie 提供 `/v1/magpie/quotas`。在命令列表里找「刷新 GPT / Argon 额度」和「查看 GPT / Argon 额度详情」。

- GPT 显示账户整体额度。Argon 只认明确标注的账户，缺失时显示「暂无数据」，不能当成剩余 0%。
- 插件列表可能显示英文名 `GPT / Argon Quota`。该版本只注册命令。Windows 常驻面板所需的控制文件和启停脚本未随附。

### 聊天落款和两个兼容入口

- [模型落款](../extensions/alma/local.model-attribution-footer/main.mjs) 依赖 Alma 的 `chat.message.willSend` 事件。用普通文本提问，观察回复末尾是否出现主模型、子代理和用量说明。插件在消息发出前加入提示，最终格式取决于模型。缺少本轮用量时可显示「未测得」。
- [Neon 主代理路由规则](../extensions/alma/local.neon-routing-rules/main.js) 只保留 Alma 加载和卸载入口。单独启用后不会切换模型。
- [任务执行增强](../extensions/alma/local.task-unblock/main.js) 也只保留兼容入口，不改写消息或推进任务。路由和任务偏好由归档外的规则文件提供。

## Codeg 桌面额度表

[Meter.cs](../extensions/desktop-meter/Meter.cs) 包含 `Meter.Main` 和窗口绘制代码。目录里只有这一个 C# 文件，没有项目文件或可执行程序。

1. 在 Visual Studio 中新建 **Windows 窗体应用（.NET Framework）**，目标平台选 x64，把 `extensions/desktop-meter/Meter.cs` 加入这个新工程，选 `Meter` 为启动对象。保留 WinForms 和 Drawing 引用，补上 `UIAutomationClient`、`UIAutomationTypes`、`WindowsBase` 和 `System.Web.Extensions`。
2. 运行编译出的程序，把 Codeg 切到前台并展开左侧栏。程序按中文控件名「订阅额度」和分隔条定位。控件改名、切到其他语言、侧栏收起或窗口失去焦点，都可能让表格隐藏。
3. 出现表格后看 Codex 和 Gemini 两行的「5 小时」「本周」。数据来自 Magpie 的 `quotas.json`。读不到文件、时间窗已重置或数据超过一小时，都会显示「—」。

## Docker Desktop 汉化

[打包脚本](../extensions/docker-localization/build-zh-asar.cjs) 对照原版和社区包，筛选出仅把字符串或模板文字改为含汉字文本的界面脚本，再生成并校验 ASAR 资源包。这个目录只含脚本，需自备同一版本的原版包和社区包。

以下示例会**新建文件**，不会安装汉化包。先在根目录的「材料」文件夹放好两个输入副本，按实际文件名调整参数。输出路径要用未占用的新文件名。脚本调用 Node.js 内部的 Acorn 解析器，因此依赖提供该模块的 Node.js 版本。

```powershell
$packer = './extensions/docker-localization/build-zh-asar.cjs'
node --expose-internals $packer './材料/原版.asar' './材料/社区版.asar' './材料/核对版.asar'
```

成功时会输出 `changedRendererFiles`、`strings` 和 `sha256`。若提示 `No verified renderer translations found`，先核对两个输入包的版本和界面脚本结构。

[安装及还原脚本](../extensions/docker-localization/安装汉化.ps1) 只接受 Windows 版 Docker Desktop `4.63.0.220185` 和写在脚本里的文件摘要。它要求脚本旁有 `app.original-4.63.0.220185.asar` 和 `app.zh-CN-4.63.0.220185.asar`，二者均未收录。安装和 `-Restore` 都要用 PowerShell 7、Docker CLI 和管理员授权，会停止 Docker Desktop、替换资源包并尝试重启。新生成的文件需另核对摘要，不能仅靠改名安装。

## DSH 桌宠和会话标题

[DSH 目录](../extensions/dsh/) 下有三个插件包。每个包的 `package.json` 指定程序入口，`cordis.patch.yml` 告诉 DSH 启动时加载什么。桌宠还依赖 DSH 的 Web 界面和当前会话的模型选择服务。

### GPT 娘

[宿主入口](../extensions/dsh/dsh-gpt-niang-widget/lib/gptniang-index.js) 提供挂件资源，[客户端](../extensions/dsh/dsh-gpt-niang-widget/lib/client.js) 通过 `codex-subscription/usage` 读取订阅额度。先用[模拟额度测试](../extensions/dsh/dsh-gpt-niang-widget/tests/codex-quota.test.mjs) 查看短周期、每周剩余比例和重置时间的处理方式。

```powershell
node --test './extensions/dsh/dsh-gpt-niang-widget/tests/codex-quota.test.mjs'
```

实际使用时按[桌面配置声明](../extensions/dsh/dsh-gpt-niang-widget/cordis.patch.yml)将 `dsh-gpt-niang-widget` 加载到 `desktop` 配置，在 DSH 中登录 Codex 订阅插件，再打开 GPT 会话。若额度读取失败，先检查订阅连接。

目录里有生成好的脚本。[重新构建](../extensions/dsh/dsh-gpt-niang-widget/tools/build-gptniang.mjs)还需要缺失的 `upstream/lib/index.js` 和 `upstream/assets/whale-widget.js`，包内的 `check` 脚本也会读取它们。角色图 `assets/gptniang1.png`、气泡图和音效需按[素材说明](../extensions/dsh/dsh-gpt-niang-widget/PROVENANCE.md)补齐。

### DeepSeek 小鲸鱼

按 [Web 配置声明](../extensions/dsh/dsh-whale-widget/cordis.patch.yml)将 `dsh-whale-widget` 加载到 `web` 配置。[宿主入口](../extensions/dsh/dsh-whale-widget/lib/index.js) 处理余额和用量，[客户端](../extensions/dsh/dsh-whale-widget/lib/client.js) 跟随当前会话。配置好有权查询的余额来源后，在 DeepSeek 会话右下角查看气泡。目录里有[挂件脚本](../extensions/dsh/dsh-whale-widget/assets/whale-widget.js)，缺少 `icon.png`、`assets/DSniang1.png` 和配套音效。补配前先读[素材许可](../extensions/dsh/dsh-whale-widget/PROVENANCE.md)。

如果**切换到 Gemini 后桌宠仍显示**，可以对照[GPT 娘中文说明](../extensions/dsh/dsh-gpt-niang-widget/locale/zh.json)和[小鲸鱼中文说明](../extensions/dsh/dsh-whale-widget/locale/zh.json)。两处文案分别写着「GPT 专用」和「仅在当前活动会话使用 DeepSeek 系列模型时显示」。两个客户端的实际判断也接受部分 Gemini 模型。[GPT 娘测试](../extensions/dsh/dsh-gpt-niang-widget/tests/model-gate.test.mjs)和[小鲸鱼测试](../extensions/dsh/dsh-whale-widget/test/model-gate.test.mjs)仍有排除 Gemini 的断言。桌宠可见也不代表已取得该模型的额度。

### 每隔几轮更新会话标题

先读[默认配置](../extensions/dsh/dsh-session-title-every-n/cordis.patch.yml)和[改名入口](../extensions/dsh/dsh-session-title-every-n/lib/index.js)。在 DSH 的测试配置中用 `file:` 引用 `extensions/dsh/dsh-session-title-every-n`，将插件安装到该配置自己的 `node_modules`。源码提示，直接用 `link:` 链到外部目录可能找不到 `@deepseek-ai/dsh-session-title-llm`。

插件会把近期问答交给当前会话的模型。用无敏感内容的主会话连续对话 3 轮，第三轮结束后查看标题。标题仍贴切时会保留原文。要调整频率或中文长度，分别看 `everyTurns` 和 `targetCjkCharacters`，默认值是 3 和 15。子会话跳过。

## MaiBot 消息插件

六个插件都需要 MaiBot 和兼容的 Python `maibot_sdk`。下面的命令会列出含清单的六个子目录。先看对应的 `_manifest.json`，核对宿主和 SDK 版本。保留整个子目录，由测试用 MaiBot 加载 `plugin.py`。直接运行这个文件不会启动聊天服务。

```powershell
Get-ChildItem -LiteralPath './extensions/maibot' -Recurse -Filter '_manifest.json' |
    ForEach-Object { $_.Directory.Name }
```

以下斜杠命令在**隔离的测试会话**里使用。插件可能实际发送消息或把消息内容写入日志。

### 收到消息后如何处理

- [消息防抖合并](../extensions/maibot/local_message-debounce-cn/plugin.py) 默认等 2 秒，最长等 8 秒。用同一账号在同一会话里快速分两次发送「明天」和「几点出发」，查看「消息防抖结算」日志，预期出现 `count=2`，合成一条再处理。等待时间和分隔符见[合并配置](../extensions/maibot/local_message-debounce-cn/config_models.py)。
- [私聊必回复](../extensions/maibot/always-reply-private/plugin.py) 默认对所有私聊生效。先开启 `plugin.whitelist_only`，在 `whitelist_users` 里用英文逗号分隔测试账号。命中时会写入强制回复标记，最终是否发送仍由宿主决定。
- [拟人回复速度](../extensions/maibot/local_human-reply-speed/plugin.py) 在发送前等待。对比长短两条普通文本的模拟打字日志。默认中文每秒 3 字，英文和数字每秒 7 个字符，可在[速度配置](../extensions/maibot/local_human-reply-speed/config_models.py)里调整。命令回复会跳过模拟等待。

[私聊必回复清单](../extensions/maibot/always-reply-private/_manifest.json)和[拟人回复速度清单](../extensions/maibot/local_human-reply-speed/_manifest.json)都指向未收录的 `i18n` 目录。后者的[内嵌中文字段名](../extensions/maibot/local_human-reply-speed/schema_i18n.py)可用于对照设置页。

### 表情、定时消息与外部助手

- [本地表情包](../extensions/maibot/local_emoji-sender/plugin.py) 在[插件清单](../extensions/maibot/local_emoji-sender/_manifest.json)中叫 `Local Emoji Sender`。图片需自备，默认按 MaiBot 工程内的 `plugins/data/emojis/分类名/` 扫描。例如把图片放进 `laugh` 子目录，输入 `/emoji reload` 重新扫描，再用 `/emoji status` 查分类和数量。状态回复包含本地路径和样例文件名，请勿发到公开群。
- [主动发言与定时计划](../extensions/maibot/local_proactive_scheduler/plugin.py) 的总开关默认关闭，`dry_run` 默认开启。先用 `/proactive status` 查开关，保留演练模式，只配置测试白名单和固定文本计划。启用后符合条件的计划会记录 `DRY_RUN` 和模拟计数。采用模型生成内容时还需要宿主的模型服务。
- [Hermes 桥接](../extensions/maibot/hermes-bridge/plugin.py) 需要 SDK 2.7.1 或以上、QQ 私聊适配器、Hermes 命令行和有效的工作目录。默认关闭。先核对 `hermes_path`、`working_dir` 和白名单，确认宿主限制了汇报接口的访问。启用后，白名单私聊只发 `/hermes` 应返回用法，带任务文本则会启动本地进程并回传结果。汇报接口单独标记为公开，不能依赖私聊白名单保护它。

## Alma 搜索排序补丁

[排序脚本](../extensions/search-order/patch-alma-search-sort.py) 需要 Python 3.9 或更高版本，只使用标准库。先看参数帮助，这一步不读写服务端文件。

```powershell
python -X utf8 './extensions/search-order/patch-alma-search-sort.py' --help
```

本目录没有配套的 Alma 服务端。要验证效果，先单独备份两个文件，再用 `--go-bin` 指向匹配版本的 `alma-server.exe` 测试副本，`--node-file` 指向同版本的 `server.mjs` 测试副本。为确保只处理副本，显式指定两个路径并加引号。

**`--stage-only` 仍会直接改写 `server.mjs`。** 它只让 Go 端生成 `.patched` 文件。省略该选项时，脚本还会替换 Go 程序。两端依次处理，后一步失败时需分别检查两个副本。出现版本或匹配错误时停止，保留原件。

用已加载补丁的测试服务搜索同一关键词。预期较新的会话排在前面，更新时间相同才按命中次数从多到少排列。

## Antigravity 界面汉化

### 只查译文

[中文词典](../extensions/ui-localization/dict.json) 中的 `exact` 保存固定译文，`patterns` 处理时间、数量等变化文本。词典保留了仅大小写不同的英文键，PowerShell 7 读取时要加 `-AsHashtable`。下面的查询应输出「新建对话」。

```powershell
$dict = Get-Content -LiteralPath './extensions/ui-localization/dict.json' -Raw -Encoding utf8 |
    ConvertFrom-Json -AsHashtable
$dict.exact['New Conversation']
```

### 检查、应用和还原

[补丁入口](../extensions/ui-localization/patch.mjs) 依赖 Node.js，按 Windows 当前用户的默认安装位置查找 Antigravity。先用只读命令检查安装版本、资源包和备份状态。

```powershell
node './extensions/ui-localization/patch.mjs' status
```

1. `asarExists` 为 `false` 时先核对安装位置。若提示缺少 `dist/preload.js`、`dist/menu.js` 或 `dist/tray.js`，说明这个包的结构不符合脚本预期。词典标注的 `2.36.0` 仅供对照。
2. **先保存工作并退出应用。** [应用汉化](../extensions/ui-localization/应用汉化.ps1)和[还原原版](../extensions/ui-localization/还原原版.ps1)都会强制结束匹配的进程、替换 `app.asar` 并尝试重启。应用前另存同版本原包，保留脚本旁生成的 `备份-修改前/app.asar.orig` 和 `sha256.txt`。
3. 应用后再查 `status`，预期 `patch.patched` 为 `true`。可用「新建对话」、菜单「文件」和托盘「退出」核对。脚本会跳过标记为用户消息、Markdown 正文、编辑器和代码块的区域。若 `patch.partiallyPatched` 为 `true`，先核对备份和版本。
4. 还原前确认 `backupExists` 为 `true`，且备份对应当前应用版本。还原后再查，预期两个补丁标记都为 `false`。[回滚脚本](../extensions/ui-localization/回滚.ps1)调用同一个还原入口。
