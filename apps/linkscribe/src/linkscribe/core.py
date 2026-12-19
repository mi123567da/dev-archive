from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sysconfig
import tempfile
import threading
from collections.abc import Callable, Iterable
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path

from linkscribe.bilibili_download import (
    BilibiliDownloadError,
    BilibiliPart,
    BilibiliSelection,
    download_bilibili_part,
    download_bilibili_video,
    is_bilibili_url,
    probe_bilibili_parts,
)
from linkscribe.browser_download import is_douyin_url, resolve_video

Log = Callable[[str], None]
URL_PATTERN = re.compile(r"https?://[^\s\])}>，。！；]+", re.IGNORECASE)
DEFAULT_OUTPUT = Path(r"./output")
MODEL_REPOSITORY = "mobiuslabsgmbh/faster-whisper-large-v3-turbo"
MODEL_CACHE_NAME = "models--mobiuslabsgmbh--faster-whisper-large-v3-turbo"
MODEL_FILES = ("config.json", "model.bin", "tokenizer.json", "vocabulary.json")
MODEL_DOWNLOAD_BYTES = 1_622_000_000
_PINNED_MODEL_SOURCE: str | None = None
_WHISPER_MODEL = None
_DLL_HANDLES = []
_DLL_PATHS: set[str] = set()
_TRANSCRIBE_LOCK = threading.RLock()


class PipelineError(RuntimeError):
    """An actionable pipeline failure that can be shown directly to the user."""


@dataclass(frozen=True, slots=True)
class TranscriptSegment:
    start: float
    end: float
    text: str


@dataclass(frozen=True, slots=True)
class PipelineResult:
    folder: Path
    video: Path
    transcript: Path
    subtitles: Path


@dataclass(frozen=True, slots=True)
class BilibiliBatchResult:
    folder: Path
    media: tuple[Path, ...]


def discover_latest_result(output_root: Path) -> PipelineResult | None:
    """Recover the newest complete task when UI settings were not saved."""
    if not output_root.is_dir():
        return None
    candidates = []
    try:
        folders = [path for path in output_root.iterdir() if path.is_dir()]
    except OSError:
        return None
    for folder in folders:
        video = next(folder.rglob("视频.mp4"), None)
        transcript = next(folder.rglob("文字稿.txt"), None)
        subtitles = next(folder.rglob("字幕.srt"), None)
        if all(
            path and path.is_file() and path.stat().st_size > 0
            for path in (video, transcript, subtitles)
        ):
            candidates.append(
                (
                    max(path.stat().st_mtime for path in (video, transcript, subtitles)),
                    PipelineResult(folder, video, transcript, subtitles),
                )
            )
    return max(candidates, key=lambda item: item[0])[1] if candidates else None


def extract_url(text: str) -> str:
    """Extract the first HTTP(S) URL from copied share text."""
    match = URL_PATTERN.search(text.strip())
    if not match:
        raise PipelineError("没有找到有效链接，请粘贴完整的分享链接。")
    return match.group(0)


def format_srt_timestamp(seconds: float) -> str:
    milliseconds = max(0, round(seconds * 1000))
    hours, milliseconds = divmod(milliseconds, 3_600_000)
    minutes, milliseconds = divmod(milliseconds, 60_000)
    secs, milliseconds = divmod(milliseconds, 1000)
    return f"{hours:02}:{minutes:02}:{secs:02},{milliseconds:03}"


def write_transcript_files(
    segments: Iterable[TranscriptSegment], output_dir: Path
) -> tuple[Path, Path]:
    rows = [segment for segment in segments if segment.text.strip()]
    if not rows:
        raise PipelineError("没有识别到人声，未生成文字稿。")

    transcript = output_dir / "文字稿.txt"
    subtitles = output_dir / "字幕.srt"
    transcript.write_text(
        "\n".join(segment.text.strip() for segment in rows) + "\n",
        encoding="utf-8-sig",
    )
    with subtitles.open("w", encoding="utf-8-sig", newline="\n") as stream:
        for index, segment in enumerate(rows, 1):
            stream.write(
                f"{index}\n{format_srt_timestamp(segment.start)} --> "
                f"{format_srt_timestamp(segment.end)}\n{segment.text.strip()}\n\n"
            )
    return transcript, subtitles


def _find_edge() -> Path:
    candidates = [
        Path(os.environ.get("PROGRAMFILES(X86)", "")) / "Microsoft/Edge/Application/msedge.exe",
        Path(os.environ.get("PROGRAMFILES", "")) / "Microsoft/Edge/Application/msedge.exe",
    ]
    for candidate in candidates:
        if candidate.is_file():
            return candidate
    raise PipelineError("未找到 Microsoft Edge，无法生成抖音下载所需的本地 Cookie。")


def _prepare_edge_profile(url: str, log: Log) -> Path:
    profile_root = Path(os.environ.get("LOCALAPPDATA", tempfile.gettempdir())) / (
        "LinkScribe/edge-profile"
    )
    profile_root.mkdir(parents=True, exist_ok=True)
    log("正在准备抖音访问环境…")
    command_base = [
        str(_find_edge()),
        "--headless=new",
        "--disable-gpu",
        "--no-first-run",
        "--no-default-browser-check",
        f"--user-data-dir={profile_root}",
        "--dump-dom",
    ]
    try:
        for page in ("https://www.douyin.com/", url):
            subprocess.run(
                [*command_base, page],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=45,
                check=False,
                creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
            )
    except subprocess.TimeoutExpired as exc:
        raise PipelineError("访问抖音超时，请检查网络后重试。") from exc
    profile = profile_root / "Default"
    if not (profile / "Network/Cookies").is_file():
        raise PipelineError("未能生成抖音访问 Cookie，请确认 Edge 可以正常联网。")
    return profile


def _find_yt_dlp() -> str:
    executable = shutil.which("yt-dlp") or shutil.which("yt-dlp.exe")
    if executable:
        return executable
    adjacent = Path(os.sys.executable).with_name("yt-dlp.exe")
    if adjacent.is_file():
        return str(adjacent)
    if os.name == "nt":
        user_scripts = Path(sysconfig.get_path("scripts", scheme="nt_user"))
        user_executable = user_scripts / "yt-dlp.exe"
        if user_executable.is_file():
            return str(user_executable)
    raise PipelineError("未找到 yt-dlp。请双击“安装并启动.cmd”自动安装依赖。")


def _create_job_folder(output_root: Path) -> Path:
    output_root.mkdir(parents=True, exist_ok=True)
    base = datetime.now().astimezone().strftime("%Y%m%d-%H%M%S")
    candidate = output_root / base
    counter = 2
    while candidate.exists():
        candidate = output_root / f"{base}-{counter}"
        counter += 1
    candidate.mkdir()
    return candidate


def _build_download_command(
    url: str, job_folder: Path, profile: Path, *, impersonate: bool
) -> list[str]:
    command = [
        _find_yt_dlp(),
        "--cookies-from-browser",
        f"edge:{profile}",
        "--no-playlist",
        "--newline",
        "--windows-filenames",
        "--merge-output-format",
        "mp4",
        "--output",
        str(job_folder / "视频.%(ext)s"),
        url,
    ]
    if impersonate:
        command[1:1] = ["--impersonate", "chrome"]
    return command


def _run_download_command(command: list[str], log: Log) -> tuple[int, list[str]]:
    process = subprocess.Popen(
        command,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        stdin=subprocess.DEVNULL,
        env={**os.environ, "PYTHONUTF8": "1", "PYTHONIOENCODING": "utf-8"},
        text=True,
        encoding="utf-8",
        errors="replace",
        creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
    )
    assert process.stdout is not None
    tail: list[str] = []
    for line in process.stdout:
        clean = line.strip()
        if clean:
            tail.append(clean)
            tail = tail[-8:]
            if "[download]" in clean and "%" in clean:
                match = re.search(r"(\d{1,3}(?:\.\d+)?)%", clean)
                if match:
                    log(f"视频下载 {match.group(1)}%")
    return process.wait(), tail


def _is_impersonation_transport_failure(details: str) -> bool:
    markers = (
        "BoringSSL SSL_connect",
        "curl: (35)",
        "SSL_ERROR_SYSCALL",
        "Connection closed abruptly",
    )
    return any(marker in details for marker in markers)


def _is_access_refusal(details: str) -> bool:
    return "fresh cookies" in details.lower() or "403" in details


def download_video(url: str, job_folder: Path, log: Log) -> Path:
    if is_douyin_url(url):
        return _download_browser_video(url, job_folder, log)
    if is_bilibili_url(url):
        try:
            return download_bilibili_video(
                url,
                job_folder,
                log,
                executable=_find_yt_dlp(),
                runner=_run_download_command,
            )
        except BilibiliDownloadError as exc:
            raise PipelineError(str(exc)) from exc
    return _download_legacy_video(url, job_folder, log)


def is_supported_url(url: str) -> bool:
    return is_douyin_url(url) or is_bilibili_url(url)


def inspect_bilibili_parts(url: str, log: Log = print) -> tuple[BilibiliPart, ...]:
    try:
        return probe_bilibili_parts(url, log, executable=_find_yt_dlp())
    except BilibiliDownloadError as exc:
        raise PipelineError(str(exc)) from exc


def run_bilibili_batch(
    selections: Iterable[BilibiliSelection], output_root: Path, log: Log = print
) -> BilibiliBatchResult:
    selected = tuple(selections)
    if not selected:
        raise PipelineError("请至少为一个分P选择下载规格。")
    job_folder = _create_job_folder(output_root.expanduser().resolve())
    try:
        (job_folder / "video-info.json").write_text(
            json.dumps(
                {"title": selected[0].part.title, "platform": "bilibili", "batch": True},
                ensure_ascii=False,
                indent=2,
            ),
            encoding="utf-8",
        )
        media = []
        for position, selection in enumerate(selected, 1):
            log(f"批量任务 {position}/{len(selected)}")
            try:
                media.append(
                    download_bilibili_part(
                        selection,
                        job_folder,
                        log,
                        executable=_find_yt_dlp(),
                        runner=_run_download_command,
                    )
                )
            except BilibiliDownloadError as exc:
                raise PipelineError(str(exc)) from exc
        old_folder = job_folder
        job_folder = _name_job_folder(job_folder)
        media = [job_folder / path.relative_to(old_folder) for path in media]
    except Exception:
        if job_folder.is_dir() and not any(job_folder.iterdir()):
            job_folder.rmdir()
        raise
    log("所选分P全部下载完成。")
    return BilibiliBatchResult(job_folder, tuple(media))


def _download_browser_video(url: str, job_folder: Path, log: Log) -> Path:
    diagnostic = job_folder / "download.log"
    try:
        media = resolve_video(url, log)
    except Exception as exc:
        diagnostic.write_text(f"Browser resolution failed: {exc}\n", encoding="utf-8")
        raise PipelineError(f"网页解析失败：{exc}\n日志：{diagnostic}") from exc
    (job_folder / "video-info.json").write_text(
        json.dumps(
            {
                "id": media.video_id,
                "title": media.title,
                "duration": media.duration,
                "source": media.page_url,
            },
            ensure_ascii=False,
            indent=2,
        ),
        encoding="utf-8",
    )
    target = job_folder / "视频.mp4"
    for index, media_url in enumerate(media.urls[:3], 1):
        log(f"正在下载视频（线路 {index}）…")
        command = [
            _find_yt_dlp(),
            "--ignore-config",
            "--force-generic-extractor",
            "--no-playlist",
            "--socket-timeout",
            "20",
            "--retries",
            "2",
            "--newline",
            "--referer",
            media.page_url,
            "--user-agent",
            media.user_agent,
            "--output",
            str(target),
            media_url,
        ]
        code, tail = _run_download_command(command, log)
        with diagnostic.open("a", encoding="utf-8") as stream:
            stream.write(f"Browser media {media.video_id}; source {index}; exit={code}\n")
            stream.write("\n".join(tail) + "\n")
        if code == 0 and target.is_file():
            import av

            with av.open(str(target)) as container:
                if not container.streams.video or not container.streams.audio:
                    raise PipelineError("下载文件缺少画面或音轨，未进入转写。")
                duration = (container.duration or 0) / 1_000_000
                if media.duration and abs(duration - media.duration) > 5:
                    raise PipelineError("视频时长不完整，未进入转写。")
            log(f"视频下载完成，已检查画面、音轨与时长（{duration:.0f} 秒）")
            return target
    raise PipelineError(f"已解析到视频，但媒体下载失败。日志：{diagnostic}")


def _download_legacy_video(url: str, job_folder: Path, log: Log) -> Path:
    """Download one public video, retrying without TLS impersonation when needed."""
    profile = _prepare_edge_profile(url, log)
    log("正在下载视频…")
    diagnostic = job_folder / "download.log"
    for attempt in range(3):
        if attempt == 1:
            log("下载被拒绝或连接异常，正在切换普通网络模式重试（2/3）…")
        elif attempt == 2:
            log("普通模式仍被拒绝，正在刷新访问环境后重试（3/3）…")
            profile = _prepare_edge_profile(url, log)
        command = _build_download_command(url, job_folder, profile, impersonate=attempt == 0)
        return_code, tail = _run_download_command(command, log)
        details = "\n".join(tail)
        with diagnostic.open("a", encoding="utf-8") as stream:
            stream.write(f"Attempt {attempt + 1}; exit={return_code}\n{details}\n\n")
        if return_code == 0:
            break
        retryable = _is_access_refusal(details) or _is_impersonation_transport_failure(details)
        if not retryable:
            break
    if return_code:
        if _is_access_refusal(details):
            raise PipelineError(f"抖音仍拒绝访问，自动切换与刷新后未恢复。\n下载日志：{diagnostic}")
        raise PipelineError(f"视频下载失败。\n{details}\n下载日志：{diagnostic}")

    videos = [
        path
        for path in job_folder.glob("视频.*")
        if path.suffix.lower() not in {".part", ".ytdl"} and path.is_file()
    ]
    if not videos:
        raise PipelineError("下载器已结束，但没有找到视频文件。")
    return max(videos, key=lambda path: path.stat().st_size)


def _is_complete_model(path: Path) -> bool:
    try:
        return (
            path.is_dir()
            and all((path / filename).is_file() for filename in MODEL_FILES)
            and (path / "model.bin").stat().st_size > 1_000_000_000
        )
    except OSError:
        return False


def _find_local_model() -> str:
    """Find and pin a complete local model before any worker starts."""
    global _PINNED_MODEL_SOURCE
    if _PINNED_MODEL_SOURCE and _is_complete_model(Path(_PINNED_MODEL_SOURCE)):
        return _PINNED_MODEL_SOURCE

    local_app_data = Path(os.environ.get("LOCALAPPDATA", ""))
    user_profile = Path(os.environ.get("USERPROFILE", ""))
    explicit = os.environ.get("LINKSCRIBE_MODEL_PATH")
    roots = [
        local_app_data / "LinkScribe/model",
        local_app_data / "Buzz/Buzz/Cache/models" / MODEL_CACHE_NAME / "snapshots",
    ]
    for cache_root in filter(None, (os.environ.get("HF_HUB_CACHE"),)):
        roots.append(Path(cache_root) / MODEL_CACHE_NAME / "snapshots")
    for home in filter(None, (os.environ.get("HF_HOME"),)):
        roots.append(Path(home) / "hub" / MODEL_CACHE_NAME / "snapshots")
    roots.append(user_profile / ".cache/huggingface/hub" / MODEL_CACHE_NAME / "snapshots")

    candidates = [Path(explicit)] if explicit else []
    for root in roots:
        if _is_complete_model(root):
            candidates.append(root)
        elif root.is_dir():
            try:
                candidates.extend(path for path in root.iterdir() if _is_complete_model(path))
            except OSError:
                continue
    if candidates:
        selected = max(candidates, key=lambda path: (path / "model.bin").stat().st_mtime)
        _PINNED_MODEL_SOURCE = str(selected.resolve())
        os.environ["LINKSCRIBE_MODEL_PATH"] = _PINNED_MODEL_SOURCE
        return _PINNED_MODEL_SOURCE
    return MODEL_REPOSITORY


def prepare_model_source() -> str:
    """Resolve the model on the UI thread so later jobs use the same path."""
    return _find_local_model()


def _download_model(log: Log) -> str:
    """Download the model to one stable local directory with visible byte progress."""
    from huggingface_hub import snapshot_download

    target = Path(os.environ.get("LOCALAPPDATA", Path.home())) / "LinkScribe/model"
    target.mkdir(parents=True, exist_ok=True)
    failure: list[BaseException] = []

    def worker() -> None:
        try:
            snapshot_download(
                MODEL_REPOSITORY,
                local_dir=target,
                allow_patterns=list(MODEL_FILES),
                max_workers=1,
            )
        except BaseException as exc:  # noqa: BLE001 - forwarded to the UI thread
            failure.append(exc)

    thread = threading.Thread(target=worker, name="linkscribe-model-download", daemon=True)
    thread.start()
    last_percent = -1
    while thread.is_alive():
        try:
            downloaded = sum(path.stat().st_size for path in target.rglob("*") if path.is_file())
        except OSError:
            downloaded = 0
        percent = min(99, int(downloaded / MODEL_DOWNLOAD_BYTES * 100))
        if percent >= last_percent + 2:
            log(f"语音模型下载 {percent}%")
            last_percent = percent
        thread.join(0.5)
    if failure:
        raise PipelineError(f"语音模型下载失败：{failure[0]}") from failure[0]
    if not _is_complete_model(target):
        raise PipelineError("语音模型下载结束，但文件不完整，请检查磁盘空间后重试。")
    log("语音模型下载 100%")
    return str(target.resolve())


def _configure_nvidia_dlls() -> None:
    """Expose pip and toolkit CUDA DLLs to CTranslate2 on Windows."""
    if os.name != "nt" or not hasattr(os, "add_dll_directory"):
        return
    candidates = []
    try:
        import nvidia.cublas

        candidates.extend(Path(path) / "bin" for path in nvidia.cublas.__path__)
    except ImportError:
        pass
    try:
        import nvidia.cudnn

        candidates.extend(Path(path) / "bin" for path in nvidia.cudnn.__path__)
    except ImportError:
        pass
    cuda_path = os.environ.get("CUDA_PATH")
    if cuda_path:
        candidates.append(Path(cuda_path) / "bin")
    for path in candidates:
        normalized = str(path.resolve()).lower() if path.is_dir() else ""
        if normalized and normalized not in _DLL_PATHS:
            _DLL_HANDLES.append(os.add_dll_directory(str(path)))
            _DLL_PATHS.add(normalized)
            os.environ["PATH"] = str(path) + os.pathsep + os.environ.get("PATH", "")


def _load_whisper_model(log: Log):
    global _WHISPER_MODEL
    if _WHISPER_MODEL is not None:
        log("正在使用已加载的本机语音模型…")
        return _WHISPER_MODEL
    from faster_whisper import WhisperModel

    model_source = _find_local_model()
    if Path(model_source).is_dir():
        log(f"正在加载本机语音模型：{model_source}")
    else:
        log("未找到完整模型，准备下载语音模型（约 1.6 GB）…")
        model_source = _download_model(log)
        global _PINNED_MODEL_SOURCE
        _PINNED_MODEL_SOURCE = model_source
        os.environ["LINKSCRIBE_MODEL_PATH"] = model_source
        log("语音模型已保存到本机，后续任务将直接复用。")
    try:
        _configure_nvidia_dlls()
        import ctranslate2

        if ctranslate2.get_cuda_device_count() < 1:
            raise PipelineError("未检测到可用的 NVIDIA 显卡，无法启用 GPU 转写。")
        log("正在启用 RTX GPU 加速（CUDA / float16）…")
        _WHISPER_MODEL = WhisperModel(model_source, device="cuda", compute_type="float16")
        log("RTX GPU 语音模型已加载。")
    except (OSError, RuntimeError) as exc:
        raise PipelineError(f"GPU 语音模型加载失败：{exc}") from exc
    return _WHISPER_MODEL


def transcribe_video(
    video: Path, job_folder: Path, log: Log, *, stop: threading.Event | None = None
) -> tuple[Path, Path]:
    """Serialize GPU work across single-link and author batch jobs."""
    while not _TRANSCRIBE_LOCK.acquire(timeout=0.2):
        if stop and stop.is_set():
            raise PipelineError("转写已停止。")
    try:
        if stop and stop.is_set():
            raise PipelineError("转写已停止。")
        return _transcribe_video(video, job_folder, log, stop=stop)
    finally:
        _TRANSCRIBE_LOCK.release()


def _transcribe_video(
    video: Path, job_folder: Path, log: Log, *, stop: threading.Event | None = None
) -> tuple[Path, Path]:
    """Reuse the existing local RTX model and transcript writer."""
    model = _load_whisper_model(log)
    log("正在识别语音…")
    segment_stream, info = model.transcribe(
        str(video),
        language="zh",
        beam_size=5,
        vad_filter=True,
        condition_on_previous_text=True,
    )
    rows: list[TranscriptSegment] = []
    last_percent = -1
    duration = max(float(info.duration), 0.001)
    for segment in segment_stream:
        if stop and stop.is_set():
            raise PipelineError("转写已停止。")
        text = segment.text.strip()
        if text:
            rows.append(TranscriptSegment(segment.start, segment.end, text))
        percent = min(100, int(segment.end / duration * 100))
        if percent >= last_percent + 5:
            log(f"语音识别 {percent}%")
            last_percent = percent
    log("正在写入文字稿和字幕…")
    if stop and stop.is_set():
        raise PipelineError("转写已停止。")
    return write_transcript_files(rows, job_folder)


def _name_job_folder(job_folder: Path) -> Path:
    """Name only this newly created job, keeping it inside its output root."""
    try:
        info = json.loads((job_folder / "video-info.json").read_text(encoding="utf-8"))
        title = str(info.get("title", "视频")).split("#")[0]
    except (OSError, ValueError, AttributeError):
        title = "视频"
    title = re.sub(r'[<>:"/\\|?*\x00-\x1f]', " ", title)
    title = re.sub(r"\s+", " ", title).strip(" .")[:40].rstrip(" .") or "视频"
    # Prefixing with the timestamp also avoids Windows reserved device names.
    name = f"{job_folder.name}_{title}"
    target = job_folder.with_name(name)
    counter = 2
    while target.exists():
        target = job_folder.with_name(f"{name}_{counter}")
        counter += 1
    if target.resolve().parent != job_folder.resolve().parent:
        raise PipelineError("输出目录不合法。")
    job_folder.rename(target)
    return target


def run_pipeline(
    share_text: str, output_root: Path, log: Log = print, *, separate_files: bool = False
) -> PipelineResult:
    url = extract_url(share_text)
    if not is_supported_url(url):
        raise PipelineError("目前只支持抖音或 B站分享链接。")
    job_folder = _create_job_folder(output_root.expanduser().resolve())
    try:
        video = download_video(url, job_folder, log)
        video_name = video.name
        job_folder = _name_job_folder(job_folder)
        video = job_folder / video_name
        log(f"任务文件夹：{job_folder}")
        transcript, subtitles = transcribe_video(video, job_folder, log)
        if separate_files:
            outputs = []
            for path, category in ((video, "视频"), (transcript, "文字稿"), (subtitles, "字幕")):
                directory = job_folder / category
                directory.mkdir(exist_ok=True)
                target = directory / path.name
                path.rename(target)
                outputs.append(target)
            video, transcript, subtitles = outputs
    except Exception:
        if not any(job_folder.iterdir()):
            job_folder.rmdir()
        raise
    log("处理完成。")
    return PipelineResult(job_folder, video, transcript, subtitles)
