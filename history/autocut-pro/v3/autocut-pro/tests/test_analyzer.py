"""智能粗剪检测算法单元测试（静音 / 口癖 / 重复重录 / 阈值重算）。"""

from __future__ import annotations

from autocut_pro.engine.analyzer import analyze_segments
from autocut_pro.engine.transcriber import build_atomic_segments
from autocut_pro.models import RoughCutConfig, Segment, WordToken


def _sample_segments() -> list[Segment]:
    return [
        Segment(id=1, kind="speech", start=0.0, end=2.2, text="大家好，欢迎来到测试视频。"),
        Segment(id=2, kind="silence", start=2.2, end=3.6, text="[静音 1.40s]"),
        Segment(id=3, kind="speech", start=3.6, end=4.3, text="嗯，那个，"),
        Segment(id=4, kind="speech", start=4.3, end=5.1, text="uh, like,"),
        Segment(id=5, kind="speech", start=5.1, end=6.8, text="今天我们来测"),
        Segment(id=6, kind="speech", start=7.0, end=9.8, text="今天我们来测试自动粗剪功能。"),
        Segment(id=7, kind="speech", start=10.0, end=12.5, text="接下来看实验结果，"),
        Segment(id=8, kind="speech", start=12.8, end=15.4, text="接下来看实验结果。"),
        Segment(id=9, kind="silence", start=15.4, end=15.9, text="[静音 0.50s]"),
        Segment(id=10, kind="speech", start=15.9, end=17.5, text="感谢观看。"),
    ]


def test_analyzer_detects_silence_filler_and_repeats() -> None:
    cfg = RoughCutConfig(silence_threshold_sec=0.8, repeat_similarity=0.65)
    analyzed, stats = analyze_segments(_sample_segments(), cfg, total_duration=17.5)

    by_id = {seg.id: seg for seg in analyzed}
    assert by_id[1].keep is True
    assert by_id[2].keep is False and "silence" in by_id[2].tags
    assert by_id[3].keep is False and "filler" in by_id[3].tags
    assert by_id[4].keep is False and "filler" in by_id[4].tags
    # 半句卡壳重说：第5段保留前缀，第6段完整重说 -> 切第5段保第6段
    assert by_id[5].keep is False and "repeat" in by_id[5].tags and by_id[5].duplicate_of == 6
    assert by_id[6].keep is True
    # 完整重复句：第7段与第8段相同 -> 切第7段保第8段
    assert by_id[7].keep is False and "repeat" in by_id[7].tags and by_id[7].duplicate_of == 8
    assert by_id[8].keep is True
    # 0.5s 短停顿小于 0.8s 阈值 -> 保留
    assert by_id[9].keep is True
    assert by_id[10].keep is True

    assert stats.cut_silence_count == 1
    assert stats.cut_filler_count == 2
    assert stats.cut_repeat_count == 2
    assert stats.kept_duration < stats.original_duration
    assert stats.pro_manual_clicks < stats.upstream_manual_clicks


def test_analyzer_threshold_recompute_is_pure_and_responsive() -> None:
    raw = _sample_segments()
    strict_cfg = RoughCutConfig(silence_threshold_sec=0.4, repeat_similarity=0.95)
    res_strict, _ = analyze_segments(raw, strict_cfg, total_duration=17.5)
    by_id = {s.id: s for s in res_strict}
    assert by_id[9].keep is False  # 0.5s >= 0.4s 被剔除
    assert by_id[5].keep is True   # 阈值提高到 0.95 后半句前缀不再误杀
    assert by_id[7].keep is False and "repeat" in by_id[7].tags  # 完全重复仍保留后句
    # 测试关闭某项检测后恢复保留
    off_cfg = RoughCutConfig(enable_silence_cut=False, enable_filler_cut=False, enable_repeat_cut=False)
    res_off, stats_off = analyze_segments(res_strict, off_cfg, total_duration=17.5)
    assert all(s.keep for s in res_off)
    assert stats_off.cut_silence_count == 0
    assert stats_off.cut_filler_count == 0
    assert stats_off.cut_repeat_count == 0
    assert stats_off.kept_segments == len(res_off)


def test_custom_fillers_containment_restart_and_preserve_manual() -> None:
    """验证自定义口癖词、包含式重启检测与 preserve_manual 保留人工微调。"""
    segs = [
        Segment(id=1, kind="speech", start=0.0, end=1.2, text="大家懂我意思吧"),
        Segment(id=2, kind="speech", start=1.5, end=3.2, text="核心架构设计"),
        Segment(id=3, kind="speech", start=3.4, end=6.2, text="今天我们讲系统的核心架构设计方案。"),
        Segment(id=4, kind="silence", start=6.2, end=6.7, text="[静音 0.50s]"),
    ]
    cfg = RoughCutConfig(
        silence_threshold_sec=0.8,
        custom_fillers=["大家懂我意思吧"],
        repeat_similarity=0.65,
    )
    analyzed, _ = analyze_segments(segs, cfg, total_duration=6.7)
    by_id = {s.id: s for s in analyzed}
    assert by_id[1].keep is False and "filler" in by_id[1].tags
    assert by_id[2].keep is False and "repeat" in by_id[2].tags and by_id[2].duplicate_of == 3
    assert by_id[3].keep is True
    assert by_id[4].keep is True

    # 模拟用户手动强制保留第1段，调低静音阈值重算时需保留人工覆盖
    by_id[1].keep = True
    by_id[1].manual_override = True
    re_cfg = RoughCutConfig(silence_threshold_sec=0.4, custom_fillers=["大家懂我意思吧"])
    re_kept, _ = analyze_segments(analyzed, re_cfg, total_duration=6.7, preserve_manual=True)
    re_by_id = {s.id: s for s in re_kept}
    assert re_by_id[1].keep is True and re_by_id[1].manual_override is True
    assert re_by_id[4].keep is False and "silence" in re_by_id[4].tags

    # 重置默认建议时清空 manual_override
    reset_res, _ = analyze_segments(re_kept, re_cfg, total_duration=6.7, preserve_manual=False)
    assert reset_res[0].keep is False and reset_res[0].manual_override is False


def test_word_level_leading_filler_split() -> None:
    """验证词级句首口癖（如“嗯”+ 0.2s 微停顿）自动拆分为独立口癖段并被裁掉。"""
    words = [
        WordToken(word="嗯", start=0.10, end=0.35, probability=0.95),
        WordToken(word="今", start=0.55, end=0.72, probability=0.98),
        WordToken(word="天", start=0.72, end=0.88, probability=0.98),
        WordToken(word="测", start=0.88, end=1.05, probability=0.98),
        WordToken(word="试。", start=1.05, end=1.30, probability=0.98),
    ]
    atomic = build_atomic_segments(words, total_duration=1.5, min_silence_sec=0.25)
    speech_segs = [s for s in atomic if s.kind == "speech"]
    assert len(speech_segs) == 2
    assert speech_segs[0].text == "嗯"
    assert speech_segs[1].text == "今天测试。"

    analyzed, _ = analyze_segments(atomic, RoughCutConfig(), total_duration=1.5)
    speech_analyzed = [s for s in analyzed if s.kind == "speech"]
    assert speech_analyzed[0].keep is False and "filler" in speech_analyzed[0].tags
    assert speech_analyzed[1].keep is True
