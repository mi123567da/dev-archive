# 音频来源与许可

核对日期：2026-10-29。所有音频文件采用 CC0-1.0；代码沿用项目 MIT。
现成音效来自 Kenney 官方的 [RPG Audio](https://kenney.nl/assets/rpg-audio) 和 [Impact Sounds](https://kenney.nl/assets/impact-sounds)。官方页及下载包内 License 均明确 CC0，允许个人和商业使用，无强制署名；本交付保留作者、原件名、来源与哈希。
未注册、未付费、未上传用户数据，没有抓取许可不明音频。
CC0正文入口：https://creativecommons.org/publicdomain/zero/1.0/

原始下载包和许可证保存在本任务 sources/；包哈希及每个压缩包成员原件SHA256在catalog.json.sources，派生WAV哈希在catalog.json.assets。

| 文件 | 来源／处理 | 许可 |
|---|---|---|
| footstep_0.wav | impact-sounds/Audio/footstep_concrete_000.ogg | CC0-1.0 |
| footstep_1.wav | impact-sounds/Audio/footstep_concrete_001.ogg | CC0-1.0 |
| footstep_2.wav | impact-sounds/Audio/footstep_concrete_002.ogg | CC0-1.0 |
| jump.wav | rpg-audio/Audio/cloth2.ogg | CC0-1.0 |
| land.wav | impact-sounds/Audio/impactSoft_heavy_000.ogg；impact-sounds/Audio/footstep_concrete_003.ogg | CC0-1.0 |
| bow.wav | rpg-audio/Audio/knifeSlice.ogg；rpg-audio/Audio/metalLatch.ogg | CC0-1.0 |
| arrow_hit.wav | impact-sounds/Audio/impactWood_light_001.ogg | CC0-1.0 |
| sword_hit.wav | impact-sounds/Audio/impactMetal_light_002.ogg；rpg-audio/Audio/knifeSlice2.ogg | CC0-1.0 |
| axe_hit.wav | rpg-audio/Audio/chop.ogg；impact-sounds/Audio/impactMining_000.ogg | CC0-1.0 |
| hurt.wav | impact-sounds/Audio/impactPunch_medium_001.ogg | CC0-1.0 |
| interact.wav | impact-sounds/Audio/impactBell_heavy_000.ogg | CC0-1.0 |
| huashan_music.wav | local:periodic additive pentatonic composition seed score in work/build_audio.py | CC0-1.0 |
| youming_music.wav | local:periodic additive low-register composition score in work/build_audio.py | CC0-1.0 |
| huashan_wind.wav | local:periodic FFT-filtered wind seed 2026102907 | CC0-1.0 |
| youming_ambience.wav | local:periodic filtered air and 73Hz drone seed 2026102908 | CC0-1.0 |
| teleport.wav | impact-sounds/Audio/impactBell_heavy_001.ogg；local:quadratic phase sweep with sin² envelope | CC0-1.0 |
| victory.wav | local:original four-note D-major chime; additive synthesis, no external sample | CC0-1.0 |

本机合成的华山、幽冥配乐和环境声均为本次编写的确定性数学合成，使用NumPy/SciPy，不是乐器实录，也不是外部曲目的翻奏。它们是第一版可用配乐，音色尚需人工审听。配方、音符、随机种子保存在任务 work/build_audio.py；本地音频许可声明位于 licenses/LOCAL-CC0.txt。
Kenney派生处理包括解码、重采样、有限层叠、去直流、单次音效5ms边缘淡化、峰值归一化；没有把Kenney音效声称为原创。
