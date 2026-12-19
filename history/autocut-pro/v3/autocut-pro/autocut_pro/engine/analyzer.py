"""智能粗剪检测算法引擎：超长静音、口癖填充词、连续口误重录检测。"""

from __future__ import annotations

import re
from difflib import SequenceMatcher

from autocut_pro.models import RoughCutConfig, RoughCutStats, Segment

DEFAULT_FILLERS: tuple[str, ...] = (
    "怎么说呢",
    "就是说",
    "然后呢",
    "其实吧",
    "怎么说",
    "you know",
    "这个",
    "那个",
    "就是",
    "对吧",
    "erm",
    "uh",
    "um",
    "ah",
    "like",
    "嗯",
    "啊",
    "呃",
    "额",
    "哦",
    "诶",
    "唉",
    "唔",
    "呐",
    "嘛",
    "恩",
)


def normalize_text(text: str) -> str:
    """去除标点符号与空白字符并转为小写，用于文本匹配与相似度计算。"""
    return re.sub(r"[\s\W_]+", "", text, flags=re.UNICODE).lower()


def char_bigram_jaccard(a: str, b: str) -> float:
    """计算字符串二元字符集合的 Jaccard 相似度。"""
    if not a or not b:
        return 0.0
    if len(a) == 1 or len(b) == 1:
        set_a, set_b = set(a), set(b)
    else:
        set_a = {a[i : i + 2] for i in range(len(a) - 1)}
        set_b = {b[i : i + 2] for i in range(len(b) - 1)}
    union = set_a | set_b
    if not union:
        return 0.0
    return len(set_a & set_b) / len(union)


def common_prefix_len(a: str, b: str) -> int:
    """计算两段规范化文本的最长公共前缀长度。"""
    limit = min(len(a), len(b))
    idx = 0
    while idx < limit and a[idx] == b[idx]:
        idx += 1
    return idx


def _is_filler_clause(
    text: str,
    duration: float,
    filler_norms: list[str],
) -> bool:
    norm = normalize_text(text)
    if not norm:
        return False

    remaining = norm
    for f_norm in filler_norms:
        if f_norm:
            remaining = remaining.replace(f_norm, "")

    if len(remaining) == 0:
        return True

    filler_chars = len(norm) - len(remaining)
    filler_ratio = filler_chars / len(norm)
    return filler_ratio >= 0.75 and len(remaining) <= 1 and duration <= 2.5


def compute_stats(segments: list[Segment], total_duration: float) -> RoughCutStats:
    """根据当前段落保留状态汇总粗剪效果与交互步数指标。"""
    orig_dur = round(max(0.0, total_duration), 3)
    if orig_dur <= 0.0 and segments:
        orig_dur = round(max(s.end for s in segments), 3)

    kept_dur = round(
        sum(max(0.0, s.end - s.start) for s in segments if s.keep),
        3,
    )
    kept_dur = min(orig_dur, kept_dur) if orig_dur > 0 else kept_dur
    removed_dur = round(max(0.0, orig_dur - kept_dur), 3)
    saved_ratio = round((removed_dur / orig_dur) if orig_dur > 0 else 0.0, 4)

    kept_segments = sum(1 for s in segments if s.keep)
    cut_silence = sum(1 for s in segments if not s.keep and "silence" in s.tags)
    cut_filler = sum(1 for s in segments if not s.keep and "filler" in s.tags)
    cut_repeat = sum(1 for s in segments if not s.keep and "repeat" in s.tags)

    # 原版 AutoCut 需在 Markdown 中逐一勾选每条保留句及 done_editing 标记
    upstream_clicks = max(1, kept_segments + 1)
    manual_overrides = sum(1 for s in segments if s.keep != s.auto_keep)
    pro_clicks = 1 + manual_overrides
    click_reduction = round(max(0.0, 1.0 - (pro_clicks / upstream_clicks)), 4)

    return RoughCutStats(
        original_duration=orig_dur,
        kept_duration=kept_dur,
        removed_duration=removed_dur,
        saved_ratio=saved_ratio,
        total_segments=len(segments),
        kept_segments=kept_segments,
        cut_silence_count=cut_silence,
        cut_filler_count=cut_filler,
        cut_repeat_count=cut_repeat,
        upstream_manual_clicks=upstream_clicks,
        pro_manual_clicks=pro_clicks,
        click_reduction_ratio=click_reduction,
    )


def analyze_segments(
    segments: list[Segment],
    config: RoughCutConfig,
    total_duration: float,
    preserve_manual: bool = False,
) -> tuple[list[Segment], RoughCutStats]:
    """执行静音、口癖与口误重复句自动检测，并生成默认粗剪建议（纯函数）。"""
    merged_fillers = {
        normalize_text(item)
        for item in (*DEFAULT_FILLERS, *config.custom_fillers)
        if normalize_text(item)
    }
    filler_norms = sorted(merged_fillers, key=len, reverse=True)

    analyzed: list[Segment] = [
        seg.model_copy(
            update={
                "tags": [],
                "auto_keep": True,
                "keep": True,
                "reason": "",
                "duplicate_of": None,
                "similarity": None,
                "manual_override": False,
            }
        )
        for seg in segments
    ]

    # 1. 超长静音 & 2. 口癖词检测
    for seg in analyzed:
        dur = max(0.0, seg.end - seg.start)
        if seg.kind == "silence":
            if config.enable_silence_cut and dur >= config.silence_threshold_sec:
                seg.tags.append("silence")
                seg.auto_keep = False
                seg.reason = f"静音停顿 {dur:.2f}s（≥{config.silence_threshold_sec:.1f}s）"
            else:
                seg.reason = f"短停顿 {dur:.2f}s（保留）"
            continue

        if config.enable_filler_cut and _is_filler_clause(seg.text, dur, filler_norms):
            seg.tags.append("filler")
            seg.auto_keep = False
            seg.reason = f"口癖/填充词（{seg.text.strip()}）"

    # 3. 连续口误重录 / 半句重说 / 包含式重启检测（仅在非静音、非纯口癖语音段之间比较）
    if config.enable_repeat_cut:
        candidate_indices = [
            idx
            for idx, seg in enumerate(analyzed)
            if seg.kind == "speech" and "filler" not in seg.tags
        ]
        norm_cache = {
            idx: normalize_text(analyzed[idx].text) for idx in candidate_indices
        }

        for pos, idx_i in enumerate(candidate_indices):
            seg_i = analyzed[idx_i]
            norm_i = norm_cache[idx_i]
            if len(norm_i) < 2:
                continue

            max_lookahead = min(len(candidate_indices), pos + 1 + max(1, config.repeat_window))
            for next_pos in range(pos + 1, max_lookahead):
                idx_j = candidate_indices[next_pos]
                seg_j = analyzed[idx_j]
                if seg_j.start - seg_i.end > config.repeat_max_gap_sec:
                    break

                norm_j = norm_cache[idx_j]
                if len(norm_j) < 2:
                    continue

                matcher = SequenceMatcher(None, norm_i, norm_j)
                seq_sim = matcher.ratio()
                jaccard = char_bigram_jaccard(norm_i, norm_j)
                prefix_len = common_prefix_len(norm_i, norm_j)
                prefix_ratio = prefix_len / len(norm_i)
                prefix_score = (
                    0.82 * prefix_ratio + 0.18 * seq_sim
                    if (len(norm_i) >= 3 and len(norm_j) >= len(norm_i) and prefix_ratio >= 0.78)
                    else 0.0
                )

                contain_score = 0.0
                if len(norm_i) >= 4 and len(norm_j) >= len(norm_i):
                    matched_chars = sum(block.size for block in matcher.get_matching_blocks())
                    coverage = matched_chars / len(norm_i)
                    if coverage >= 0.80:
                        contain_score = 0.78 * coverage + 0.22 * seq_sim

                score = max(0.6 * seq_sim + 0.4 * jaccard, prefix_score, contain_score)

                if score >= config.repeat_similarity:
                    seg_i.tags.append("repeat")
                    seg_i.auto_keep = False
                    seg_i.duplicate_of = seg_j.id
                    seg_i.similarity = round(score, 3)
                    seg_i.reason = (
                        f"疑似口误重录（与 #{seg_j.id} 相似度 {int(round(score * 100))}%，保留后句）"
                    )
                    break

    for orig_seg, seg in zip(segments, analyzed):
        if preserve_manual and orig_seg.manual_override:
            seg.keep = orig_seg.keep
            seg.manual_override = True
        else:
            seg.keep = seg.auto_keep
            seg.manual_override = False

    stats = compute_stats(analyzed, total_duration)
    return analyzed, stats
