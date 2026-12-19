# 劈山声音模块 v2

本机使用 Godot 4.7.2。主入口 `res://maps/painted_session.tscn` 已创建 AudioBridge，直接启动 `work/game/project.godot` 即可使用声音。本轮仅修改 `audio_v2/`、`assets/audio_v2/` 并生成任务根目录的试听；未修改共享地图、角色、战斗、项目设置或导出配置。

## 运行与试听

从任务根目录执行：

```bash
/e/Godot/Godot_v4.7.2-stable_win64_console.exe --path work/game
/e/Godot/Godot_v4.7.2-stable_win64_console.exe --path work/game res://audio_v2/audition.tscn
```

独立试听台提供山脚、东峰、原华山、幽冥、取弓句和原音效按钮，以及原音量面板。`playable.tscn` 是兼容游戏入口，复用主场景已有桥，不重复创建音频服务。

72 秒成品在任务根目录 `outputs/劈山-配乐试听.ogg`：前 24 秒为山脚；24–60 秒为东峰主题发展；最后 12 秒为取弓解决句和尾音。

## 新增原创配乐

- `assets/audio_v2/foothill_theme.ogg`：48 秒山脚笛弦主题，低八度旋律、疏朗拨弦。
- `assets/audio_v2/east_peak_theme.ogg`：48 秒东峰主题，逐步增加拨弦密度与弦乐，旋律上行展开后回归主音。
- `assets/audio_v2/bow_acquired.ogg`：12 秒非循环取弓句，独立音乐声部并将背景配乐压低 7 dB。

使用真实地图 spawn 和 bow 地标距离选择主题，双阈值避免边缘反复切歌。取弓句只在实时取得弓时播放一次；已有弓的初始化与暂停加载不会补播。进入战斗或章节时立即停止新增音乐并沿用原华山配乐；幽冥沿用原音乐与环境声。

原创曲谱和合成器在 `compose_mountain.py`，使用 numpy、scipy 和 ffmpeg，无外部旋律或采样。固定种子可重建：

```bash
python work/game/audio_v2/compose_mountain.py
```

先写试听，再写游戏资源和 `original_score_manifest.json`。若调整合成器改变资源，需同步 `catalog.json` 的时长及 SHA-256。

## API 与混音

`audio_service.gd` 提供 `play_event`、`play_music_cue("bow_acquired")`、`set_region(mountain/underworld/foothill/east_peak)`、`set_volume(master/music/sfx, value)`、`set_muted`、`set_paused`、`stop_scene` 及设置读写。

音乐与取弓句走 `PishanV2_Music`；音效与环境声走 `PishanV2_Sfx`；最后汇入带 -1 dB 限幅器的 `PishanV2_Master`。原 Master 总线不改。零音量是真静音；暂停冻结播放与淡变；恢复不会从头播放。场景音乐使用两个双轨 bank、0.8 秒淡变，同一区域不会重新播放。WAV 与 OGG 按类型设置循环。

音效池保留 12 槽、优先级与冷却。桥观察实际脚步、跳跃、落地、放箭、命中、传送及胜利状态；剑斧确认命中由现有旅程接线通知。取弓句不占战斗音效池。

## 验证

`tests/mountain_score_test.gd` 在真实旅程和 WASAPI 下验证新主题、实际总线输出、OGG 循环、取弓去重、暂停、音量、战斗与幽冥保护；`tests/service_test.gd` 回归服务与面板；`tests/bridge_test.gd` 回归兼容入口与原游戏事件。旧测试需要任务工程外的 `work/evidence/` 隔离目录。

本次共 95 项检查通过，细节、命令、时长、哈希和原始输出见 `VERIFICATION.md`。音频设备与引擎输出测量不替代人工耳听。
