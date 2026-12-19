# 第三方组件

- Electron 44.7：MIT，运行时自带 LICENSE 与 Chromium 许可清单。
- .NET runtime：MIT，ProcessSupervisor 使用自包含运行时；不要求客户安装 SDK。
- Chart.js 4.5.1：MIT，许可证在 ui/vendor/ChartJS-LICENSE.md。
- Noto Sans SC：SIL Open Font License 1.1，许可证在 ui/fonts/OFL.txt。

本次按用户要求，将其 U 盘中已有的 CPU-Z、Prime95、FurMark、HWiNFO 作为个人本地集成放入 EXE；保留原工具和原有许可文件，未修改工具二进制。该个人集成不表示取得对外再分发或商业使用授权；使用者应按各工具许可取得符合使用场景的版本。AIDA64 未内置，也不会调用工具箱的非授权激活脚本。

品牌风扇接口的调查参考：

- https://github.com/seerge/g-helper/blob/main/app/AsusACPI.cs
- https://github.com/LenovoLegionToolkit-Team/LenovoLegionToolkit/blob/master/LenovoLegionToolkit.Lib/System/Management/WMI.LenovoFanMethod.cs

品牌适配器仅执行只读查询，不导入这些控制中心的功耗、风扇曲线或超频修改功能。接口可读不等于所有机型已通过实机兼容性验证。
