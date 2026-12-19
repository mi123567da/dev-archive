"""AutoCut Pro 本地 FastAPI 可视化工作台服务端。"""

from __future__ import annotations

import json
import mimetypes
import os
import re
import shutil
import uuid
import zipfile
from pathlib import Path
from typing import Any, Literal

from fastapi import FastAPI, File, Form, HTTPException, Query, UploadFile
from fastapi.responses import FileResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field

from autocut_pro.engine.analyzer import analyze_segments, compute_stats
from autocut_pro.engine.cutter import (
    export_autocut_md,
    export_cut_srt,
    export_cut_video,
    export_edl_json,
    export_fcpxml,
    merge_keep_intervals,
    probe_hardware_encoder,
    remap_subtitles_to_cut_timeline,
    write_ass_subtitles,
)
from autocut_pro.engine.transcriber import _MODEL_CACHE, transcribe_video
from autocut_pro.models import (
    ExportOptions,
    ProjectState,
    RoughCutConfig,
    TranscribeConfig,
)

PACKAGE_DIR = Path(os.path.abspath(__file__)).parent
STATIC_DIR = PACKAGE_DIR / "static"
WORKSPACE_ROOT = Path(os.path.abspath(__file__)).parents[3]
WEB_PROJECTS_DIR = WORKSPACE_ROOT / "tmp" / "web_projects"
BENCHMARK_OUT_DIR = WORKSPACE_ROOT / "outputs" / "benchmark"
if not (BENCHMARK_OUT_DIR / "benchmark_report.json").is_file() and WORKSPACE_ROOT.name == "02_完整代码":
    BENCHMARK_OUT_DIR = WORKSPACE_ROOT.parent / "04_实验数据与可视化图表"

_PROJECTS: dict[str, ProjectState] = {}

app = FastAPI(title="AutoCut Pro 工作台", version="3.0.0")
if STATIC_DIR.is_dir():
    app.mount("/static", StaticFiles(directory=str(STATIC_DIR)), name="static")


class SegmentPatchItem(BaseModel):
    """单条片段更新项。"""

    id: int
    keep: bool | None = None
    text: str | None = None
    start: float | None = None
    end: float | None = None


class SegmentPatchRequest(BaseModel):
    """批量更新片段保留状态或文本请求。"""

    updates: list[SegmentPatchItem] = Field(default_factory=list)


class SegmentBatchActionRequest(BaseModel):
    """快捷批量动作请求。"""

    action: Literal["keep_all", "apply_auto", "restore_tag"]
    tag: Literal["silence", "filler", "repeat"] | None = None


def _safe_filename(name: str) -> str:
    cleaned = re.sub(r"[^\w.\-\u4e00-\u9fff]+", "_", Path(name).name)
    return cleaned or "media.mp4"


def _project_dir(pid: str) -> Path:
    safe_pid = re.sub(r"[^a-zA-Z0-9_-]", "", pid)
    return WEB_PROJECTS_DIR / safe_pid


def _save_project(state: ProjectState) -> None:
    pdir = _project_dir(state.project_id)
    pdir.mkdir(parents=True, exist_ok=True)
    (pdir / "project_state.json").write_text(
        state.model_dump_json(indent=2),
        encoding="utf-8",
    )
    _PROJECTS[state.project_id] = state


def _load_project(pid: str) -> ProjectState:
    if pid in _PROJECTS:
        return _PROJECTS[pid]
    state_file = _project_dir(pid) / "project_state.json"
    if not state_file.is_file():
        raise HTTPException(status_code=404, detail=f"项目 {pid} 不存在")
    state = ProjectState.model_validate_json(state_file.read_text(encoding="utf-8"))
    _PROJECTS[pid] = state
    return state


@app.get("/")
def index() -> FileResponse:
    """返回工作台首页 HTML。"""
    index_file = STATIC_DIR / "index.html"
    if not index_file.is_file():
        raise HTTPException(status_code=404, detail="前端静态文件缺失")
    return FileResponse(index_file)


@app.get("/api/health")
def health() -> dict[str, Any]:
    """检查 GPU、CUDA、真实可用硬件编码器与模型缓存状态。"""
    import torch

    cuda_ok = bool(torch.cuda.is_available())
    gpu_name = torch.cuda.get_device_name(0) if cuda_ok else "CPU"
    enc_probe = probe_hardware_encoder()
    return {
        "status": "ok",
        "cuda_available": cuda_ok,
        "gpu_name": gpu_name,
        "best_hw_encoder": enc_probe["best_encoder"],
        "hw_encoder_available": enc_probe["hw_available"],
        "nvenc_available": enc_probe["nvenc_available"],
        "encoder_probe_notes": enc_probe["probe_notes"],
        "loaded_models": [f"{m}:{d}:{c}" for (m, d, c) in _MODEL_CACHE],
    }


@app.get("/api/projects")
def list_recent_projects() -> dict[str, Any]:
    """扫描已落盘的工作台历史项目摘要，按修改时间倒序返回最近 20 个。"""
    if not WEB_PROJECTS_DIR.is_dir():
        return {"projects": []}

    items: list[tuple[float, dict[str, Any]]] = []
    for state_file in WEB_PROJECTS_DIR.glob("*/project_state.json"):
        try:
            mtime = state_file.stat().st_mtime
            state = ProjectState.model_validate_json(state_file.read_text(encoding="utf-8"))
            items.append(
                (
                    mtime,
                    {
                        "project_id": state.project_id,
                        "filename": state.video.filename,
                        "duration": state.video.duration,
                        "kept_duration": state.stats.kept_duration,
                        "saved_ratio": state.stats.saved_ratio,
                        "updated_at": round(mtime, 3),
                    },
                )
            )
        except Exception:
            continue

    items.sort(key=lambda pair: pair[0], reverse=True)
    return {"projects": [item for _, item in items[:20]]}


@app.get("/api/samples")
def list_samples() -> dict[str, Any]:
    """列出工作区内置可供快速加载的测试口播样本。"""
    candidates: list[tuple[str, Path]] = []
    for folder, tag in (
        (WORKSPACE_ROOT / "tmp" / "smoke_test", "冒烟测试"),
        (WORKSPACE_ROOT / "tmp" / "benchmark", "基准长样本"),
    ):
        if folder.is_dir():
            for fp in sorted(folder.glob("*.mp4")):
                if fp.name.endswith(("_cut.mp4", "_pro.mp4")):
                    continue
                candidates.append((tag, fp))

    items = []
    for tag, fp in candidates:
        rel = fp.relative_to(WORKSPACE_ROOT).as_posix()
        items.append(
            {
                "name": fp.name,
                "label": f"[{tag}] {fp.name} ({fp.stat().st_size / (1024 * 1024):.1f} MB)",
                "path": rel,
            }
        )
    return {"samples": items}


@app.post("/api/projects/load")
async def load_project_media(
    file: UploadFile | None = File(default=None),
    sample_path: str | None = Form(default=None),
    model_size: str = Form(default="small"),
    compute_type: str = Form(default="float16"),
    language: str = Form(default="zh"),
    batched: bool = Form(default=True),
) -> ProjectState:
    """加载上传媒体或本地样本，执行单次解码、VAD、Faster-Whisper 转录与智能粗剪分析。"""
    pid = uuid.uuid4().hex[:12]
    pdir = _project_dir(pid)
    pdir.mkdir(parents=True, exist_ok=True)

    if file is not None and file.filename:
        target = pdir / _safe_filename(file.filename)
        content = await file.read()
        target.write_bytes(content)
        media_path = target
    elif sample_path:
        raw_path = Path(sample_path)
        candidate = raw_path if raw_path.is_absolute() else (WORKSPACE_ROOT / raw_path)
        candidate = Path(os.path.abspath(candidate))
        try:
            candidate.relative_to(Path(os.path.abspath(WORKSPACE_ROOT)))
        except ValueError as exc:
            raise HTTPException(status_code=400, detail="样本路径必须在当前工作区内") from exc
        if not candidate.is_file():
            raise HTTPException(status_code=404, detail=f"样本不存在: {sample_path}")
        media_path = candidate
    else:
        raise HTTPException(status_code=400, detail="请上传视频/音频文件或指定 sample_path")

    import torch

    device = "cuda" if torch.cuda.is_available() else "cpu"
    effective_compute = compute_type if device == "cuda" else "int8"

    t_cfg = TranscribeConfig(
        model_size=model_size,
        device=device,
        compute_type=effective_compute,
        language=language,
        batched=batched,
    )
    r_cfg = RoughCutConfig()

    raw_segments, video_info, waveform_peaks, metrics = transcribe_video(
        media_path,
        cfg=t_cfg,
        min_silence_sec=0.25,
    )
    analyzed, stats = analyze_segments(raw_segments, r_cfg, video_info.duration)

    state = ProjectState(
        project_id=pid,
        video=video_info,
        waveform_peaks=waveform_peaks,
        transcribe_metrics=metrics,
        config=r_cfg,
        segments=analyzed,
        stats=stats,
    )
    _save_project(state)
    return state


@app.get("/api/projects/{pid}")
def get_project(pid: str) -> ProjectState:
    """获取项目当前完整状态。"""
    return _load_project(pid)


@app.post("/api/projects/{pid}/reanalyze")
def reanalyze_project(
    pid: str,
    config: RoughCutConfig,
    preserve_manual: bool = Query(default=True),
) -> ProjectState:
    """根据更新后的阈值配置毫秒级重算粗剪标签与统计数据，默认保留用户手动微调。"""
    state = _load_project(pid)
    analyzed, stats = analyze_segments(
        state.segments,
        config,
        state.video.duration,
        preserve_manual=preserve_manual,
    )
    state.config = config
    state.segments = analyzed
    state.stats = stats
    _save_project(state)
    return state


@app.patch("/api/projects/{pid}/segments")
def patch_segments(pid: str, req: SegmentPatchRequest) -> ProjectState:
    """手动调整指定片段的保留勾选、字幕文本或起止时间，并同步更新统计。"""
    state = _load_project(pid)
    max_dur = state.video.duration if state.video.duration > 0 else 1e9
    update_map = {item.id: item for item in req.updates}
    time_edited = False
    for seg in state.segments:
        patch = update_map.get(seg.id)
        if patch is None:
            continue
        if patch.keep is not None:
            seg.keep = patch.keep
            seg.manual_override = True
        if patch.text is not None:
            seg.text = patch.text
        if patch.start is not None or patch.end is not None:
            new_start = round(max(0.0, min(max_dur, patch.start if patch.start is not None else seg.start)), 3)
            new_end = round(max(0.0, min(max_dur, patch.end if patch.end is not None else seg.end)), 3)
            if new_end - new_start < 0.08:
                raise HTTPException(
                    status_code=400,
                    detail=f"片段 #{seg.id} 时长不能小于 0.08s（当前 {new_start:.3f} -> {new_end:.3f}）",
                )
            seg.start = new_start
            seg.end = new_end
            time_edited = True

    if time_edited:
        state.segments.sort(key=lambda item: (item.start, item.end, item.id))

    state.stats = compute_stats(state.segments, state.video.duration)
    _save_project(state)
    return state


@app.delete("/api/projects/{pid}")
def delete_project(pid: str) -> dict[str, Any]:
    """删除已保存的工作台项目及其本地缓存文件。"""
    pdir = Path(os.path.abspath(_project_dir(pid)))
    root_dir = Path(os.path.abspath(WEB_PROJECTS_DIR))
    try:
        pdir.relative_to(root_dir)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail="非法项目目录") from exc
    if pdir == root_dir or not pdir.is_dir():
        if pid not in _PROJECTS:
            raise HTTPException(status_code=404, detail=f"项目 {pid} 不存在")
    _PROJECTS.pop(pid, None)
    if pdir.is_dir():
        shutil.rmtree(pdir, ignore_errors=False)
    return {"deleted": True, "project_id": pid}


@app.post("/api/projects/{pid}/segments/batch")
def batch_update_segments(pid: str, req: SegmentBatchActionRequest) -> ProjectState:
    """快捷批量设置片段保留状态（全部保留 / 应用自动建议 / 恢复指定标签）。"""
    state = _load_project(pid)
    for seg in state.segments:
        if req.action == "keep_all":
            seg.keep = True
            seg.manual_override = not seg.auto_keep
        elif req.action == "apply_auto":
            seg.keep = seg.auto_keep
            seg.manual_override = False
        elif req.action == "restore_tag" and req.tag:
            if req.tag in seg.tags or (req.tag == "silence" and seg.kind == "silence"):
                seg.keep = True
                seg.manual_override = not seg.auto_keep

    state.stats = compute_stats(state.segments, state.video.duration)
    _save_project(state)
    return state


@app.get("/api/projects/{pid}/media")
def get_project_media(pid: str) -> FileResponse:
    """提供支持 HTTP Range 的原始视频流响应。"""
    state = _load_project(pid)
    media_path = Path(state.video.path)
    if not media_path.is_file():
        raise HTTPException(status_code=404, detail="原始媒体文件已不存在")
    mime_type, _ = mimetypes.guess_type(str(media_path))
    return FileResponse(
        path=media_path,
        media_type=mime_type or "application/octet-stream",
        filename=media_path.name,
    )


@app.post("/api/projects/{pid}/export")
def export_project(pid: str, options: ExportOptions | None = None) -> dict[str, Any]:
    """一键导出粗剪成片 MP4 及 SRT / AutoCut MD / EDL JSON / Premiere XML。"""
    state = _load_project(pid)
    opts = options or ExportOptions()
    exports_dir = _project_dir(pid) / "exports"
    exports_dir.mkdir(parents=True, exist_ok=True)

    stem = Path(state.video.filename).stem
    mp4_name = f"{stem}_pro_cut.mp4"
    srt_name = f"{stem}_pro_cut.srt"
    ass_name = f"{stem}_pro_cut.ass"
    md_name = f"{stem}_autocut.md"
    edl_name = f"{stem}_edl.json"
    xml_name = f"{stem}_premiere.xml"

    cut_meta = export_cut_video(
        video_path=state.video.path,
        segments=state.segments,
        output_mp4=exports_dir / mp4_name,
        options=opts,
    )
    intervals = merge_keep_intervals(
        segments=state.segments,
        total_duration=state.video.duration,
        pad_sec=opts.pad_sec,
        merge_gap_sec=opts.merge_gap_sec,
    )
    remapped_subs = cut_meta.get("remapped_subtitles") or remap_subtitles_to_cut_timeline(
        state.segments,
        intervals,
    )

    export_cut_srt(
        remapped_subs,
        exports_dir / srt_name,
        max_chars=opts.max_subtitle_chars,
        strip_trailing_punct=opts.strip_trailing_punct,
    )
    write_ass_subtitles(
        remapped_subs,
        exports_dir / ass_name,
        width=state.video.width,
        height=state.video.height,
        style=opts.subtitle_style,
        max_chars=opts.max_subtitle_chars,
        strip_trailing_punct=opts.strip_trailing_punct,
    )
    export_autocut_md(state.video.filename, srt_name, state.segments, exports_dir / md_name)
    export_edl_json(state, intervals, remapped_subs, exports_dir / edl_name)
    export_fcpxml(state.video, intervals, exports_dir / xml_name)

    base_url = f"/api/projects/{state.project_id}/exports"
    export_summary = {
        "elapsed_sec": cut_meta["elapsed_sec"],
        "encoder_used": cut_meta["encoder_used"],
        "nvenc_fallback_reason": cut_meta["nvenc_fallback_reason"],
        "burn_subtitles": cut_meta["burn_subtitles"],
        "subtitle_style": cut_meta.get("subtitle_style", opts.subtitle_style),
        "normalize_audio": cut_meta.get("normalize_audio", opts.normalize_audio),
        "audio_fade_ms": cut_meta.get("audio_fade_ms", opts.audio_fade_ms),
        "max_subtitle_chars": opts.max_subtitle_chars,
        "strip_trailing_punct": opts.strip_trailing_punct,
        "intervals_count": cut_meta["intervals_count"],
        "input_duration_sec": cut_meta["input_duration_sec"],
        "output_duration_sec": cut_meta["output_duration_sec"],
        "file_size_bytes": cut_meta["file_size_bytes"],
        "remapped_subtitles": remapped_subs,
        "zip_url": f"/api/projects/{state.project_id}/export.zip",
        "files": {
            "mp4": f"{base_url}/{mp4_name}",
            "srt": f"{base_url}/{srt_name}",
            "ass": f"{base_url}/{ass_name}",
            "md": f"{base_url}/{md_name}",
            "edl": f"{base_url}/{edl_name}",
            "xml": f"{base_url}/{xml_name}",
        },
    }
    state.last_export = export_summary
    _save_project(state)
    return export_summary


@app.get("/api/projects/{pid}/export.zip")
def download_export_bundle(pid: str) -> FileResponse:
    """将已导出的全套成片与字幕/工程文件打包为 ZIP 下载。"""
    state = _load_project(pid)
    exports_dir = _project_dir(pid) / "exports"
    if not exports_dir.is_dir():
        raise HTTPException(status_code=404, detail="尚未导出任何文件")

    stem = Path(state.video.filename).stem
    candidates = [
        exports_dir / f"{stem}_pro_cut.mp4",
        exports_dir / f"{stem}_pro_cut.srt",
        exports_dir / f"{stem}_pro_cut.ass",
        exports_dir / f"{stem}_autocut.md",
        exports_dir / f"{stem}_edl.json",
        exports_dir / f"{stem}_premiere.xml",
    ]
    existing = [fp for fp in candidates if fp.is_file()]
    if not existing:
        raise HTTPException(status_code=404, detail="导出文件目录为空")

    zip_name = f"{stem}_autocut_pro_bundle.zip"
    zip_path = exports_dir / zip_name
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for fp in existing:
            zf.write(fp, arcname=fp.name)

    return FileResponse(path=zip_path, media_type="application/zip", filename=zip_name)


@app.get("/api/projects/{pid}/exports/{filename}")
def download_export(pid: str, filename: str) -> FileResponse:
    """下载或在线播放已导出的文件。"""
    safe_name = _safe_filename(filename)
    file_path = Path(os.path.abspath(_project_dir(pid) / "exports" / safe_name))
    exports_root = Path(os.path.abspath(_project_dir(pid) / "exports"))
    try:
        file_path.relative_to(exports_root)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail="非法导出文件路径") from exc
    if not file_path.is_file():
        raise HTTPException(status_code=404, detail="导出文件不存在")

    mime_type, _ = mimetypes.guess_type(str(file_path))
    return FileResponse(
        path=file_path,
        media_type=mime_type or "application/octet-stream",
        filename=safe_name,
    )


@app.get("/api/benchmark")
def get_benchmark_report() -> dict[str, Any]:
    """读取已生成的全链路基准评测报告与图表列表。"""
    report_file = BENCHMARK_OUT_DIR / "benchmark_report.json"
    if not report_file.is_file():
        return {"ready": False, "charts": []}

    data = json.loads(report_file.read_text(encoding="utf-8"))
    charts = [
        {
            "name": fp.name,
            "url": f"/api/benchmark/charts/{fp.name}",
        }
        for fp in sorted(BENCHMARK_OUT_DIR.glob("0[1-4]_*.png"))
    ]
    return {"ready": True, "report": data, "charts": charts}


@app.get("/api/benchmark/charts/{filename}")
def get_benchmark_chart(filename: str) -> FileResponse:
    """提供基准评测对比图表文件。"""
    safe_name = _safe_filename(filename)
    chart_path = Path(os.path.abspath(BENCHMARK_OUT_DIR / safe_name))
    try:
        chart_path.relative_to(Path(os.path.abspath(BENCHMARK_OUT_DIR)))
    except ValueError as exc:
        raise HTTPException(status_code=400, detail="非法图表路径") from exc
    if not chart_path.is_file():
        raise HTTPException(status_code=404, detail="图表不存在")
    return FileResponse(path=chart_path, media_type="image/png")

