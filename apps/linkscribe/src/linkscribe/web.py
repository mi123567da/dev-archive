"""Small self-hosted web front end for the local LinkScribe pipeline."""

from __future__ import annotations

import argparse
import hmac
import json
import mimetypes
import os
import queue
import re
import socket
import threading
import uuid
import webbrowser
from collections.abc import Callable
from dataclasses import dataclass, field
from datetime import datetime
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any
from urllib.parse import parse_qs, quote, urlsplit

from linkscribe.core import (
    DEFAULT_OUTPUT,
    PipelineError,
    PipelineResult,
    extract_url,
    is_supported_url,
    run_pipeline,
)

DEFAULT_WEB_OUTPUT = DEFAULT_OUTPUT / "网页任务"
MAX_REQUEST_BYTES = 8 * 1024
MAX_VISIBLE_JOBS = 100
WINDOWS_PATH = re.compile(r"(?i)(?:[a-z]:\\|\\\\)[^\r\n]+")


def _now() -> str:
    return datetime.now().astimezone().isoformat(timespec="seconds")


@dataclass(slots=True)
class WebJob:
    id: str
    token: str
    share_text: str
    status: str = "queued"
    progress: str = "等待处理"
    error: str | None = None
    result: PipelineResult | None = None
    created_at: str = field(default_factory=_now)
    updated_at: str = field(default_factory=_now)


PipelineRunner = Callable[[str, Path, Callable[[str], None]], PipelineResult]


class JobManager:
    """Keep one GPU pipeline worker and expose thread-safe job snapshots."""

    def __init__(
        self,
        output_root: Path,
        *,
        runner: PipelineRunner = run_pipeline,
        max_queued: int = 8,
        start_worker: bool = True,
    ) -> None:
        self.output_root = output_root.expanduser().resolve()
        self.runner = runner
        self.jobs: dict[str, WebJob] = {}
        self.pending: queue.Queue[str] = queue.Queue(maxsize=max_queued)
        self.lock = threading.Lock()
        if start_worker:
            threading.Thread(target=self._work, name="linkscribe-web-worker", daemon=True).start()

    def submit(self, share_text: str) -> WebJob:
        share_text = share_text.strip()
        url = extract_url(share_text)
        if not is_supported_url(url):
            raise PipelineError("网页服务只接受抖音或 B站分享链接。")
        job = WebJob(uuid.uuid4().hex, uuid.uuid4().hex, share_text)
        with self.lock:
            self._prune_locked()
            self.jobs[job.id] = job
        try:
            self.pending.put_nowait(job.id)
        except queue.Full as exc:
            with self.lock:
                self.jobs.pop(job.id, None)
            raise PipelineError("当前等待任务已满，请稍后再提交。") from exc
        return job

    def get(self, job_id: str) -> WebJob | None:
        with self.lock:
            return self.jobs.get(job_id)

    def snapshot(self, job: WebJob) -> dict[str, Any]:
        with self.lock:
            return {
                "id": job.id,
                "status": job.status,
                "progress": job.progress,
                "error": job.error,
                "created_at": job.created_at,
                "updated_at": job.updated_at,
                "files": (["transcript", "subtitles", "video"] if job.status == "done" else []),
            }

    def _update(self, job: WebJob, **values: Any) -> None:
        with self.lock:
            for name, value in values.items():
                setattr(job, name, value)
            job.updated_at = _now()

    def _safe_progress(self, message: str) -> str:
        clean = " ".join(str(message).split())
        if clean.startswith("任务文件夹："):
            return "视频已下载，正在准备转写…"
        if clean.startswith("正在加载本机语音模型："):
            return "正在加载本机语音模型…"
        return WINDOWS_PATH.sub("本机文件", clean)[:160]

    def _safe_error(self, exc: Exception) -> str:
        if not isinstance(exc, PipelineError):
            return "处理失败，请联系服务提供者查看本机日志。"
        return WINDOWS_PATH.sub("本机日志", str(exc))[:500]

    def _work(self) -> None:
        while True:
            job_id = self.pending.get()
            job = self.get(job_id)
            if job is None:
                self.pending.task_done()
                continue
            self._update(job, status="running", progress="开始处理…")
            try:
                result = self.runner(
                    job.share_text,
                    self.output_root,
                    lambda message, current_job=job: self._update(
                        current_job, progress=self._safe_progress(message)
                    ),
                )
            # A failed job must not terminate the only queue worker.
            except Exception as exc:  # noqa: BLE001
                self._update(job, status="error", progress="处理失败", error=self._safe_error(exc))
            else:
                self._update(job, status="done", progress="处理完成", result=result)
            finally:
                self.pending.task_done()

    def _prune_locked(self) -> None:
        if len(self.jobs) < MAX_VISIBLE_JOBS:
            return
        finished = [job for job in self.jobs.values() if job.status in {"done", "error"}]
        finished.sort(key=lambda item: item.updated_at)
        for job in finished[: max(1, len(self.jobs) - MAX_VISIBLE_JOBS + 1)]:
            self.jobs.pop(job.id, None)


INDEX_HTML = """<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="referrer" content="no-referrer"><title>LinkScribe 网页版</title>
<style>
:root{font-family:"Microsoft YaHei",system-ui,sans-serif;color:#172033;background:#f3f6fb}*{box-sizing:border-box}
body{margin:0;min-height:100vh;display:grid;place-items:center;padding:24px}.card{width:min(680px,100%);background:#fff;border:1px solid #dfe6f1;border-radius:20px;padding:28px;box-shadow:0 14px 40px #273b5914}
h1{font-size:27px;margin:0 0 8px}.sub{color:#68758a;margin:0 0 24px;line-height:1.65}.field{display:grid;gap:8px;margin:15px 0}label{font-weight:650}
input,textarea{font:inherit;border:1px solid #ccd5e3;border-radius:11px;padding:12px 14px;outline:none}textarea{min-height:120px;resize:vertical}input:focus,textarea:focus{border-color:#4a75ef;box-shadow:0 0 0 3px #4a75ef1c}
button{width:100%;border:0;border-radius:11px;padding:13px;background:#3867e8;color:#fff;font:inherit;font-weight:700;cursor:pointer}button:disabled{opacity:.55;cursor:wait}
#status{display:none;margin-top:20px;padding:16px;border-radius:12px;background:#f3f6fb;line-height:1.65}.links{display:flex;gap:10px;flex-wrap:wrap;margin-top:10px}.links a{color:#315fdb;text-decoration:none;font-weight:650}.small{font-size:13px;color:#7b8799;margin-top:18px}
</style></head><body><main class="card"><h1>链接转文字稿</h1><p class="sub">粘贴抖音或 B站分享链接。视频会在服务提供者的电脑上排队下载和转写，你可以关闭页面，稍后用结果链接回来查看。</p>
<form id="form"><div class="field"><label for="key">提交密码</label><input id="key" type="password" autocomplete="current-password" required></div>
<div class="field"><label for="share">分享链接或完整分享文案</label><textarea id="share" required placeholder="https://v.douyin.com/..."></textarea></div><button id="submit">提交任务</button></form>
<section id="status"></section><p class="small">任务逐个处理。视频越长，等待时间越久。</p></main>
<script>
const form=document.querySelector('#form'),box=document.querySelector('#status'),btn=document.querySelector('#submit');
const key=document.querySelector('#key'); key.value=sessionStorage.getItem('linkscribe-key')||'';
function esc(s){return String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));}
async function poll(url,resultUrl){try{const r=await fetch(url,{cache:'no-store'}),d=await r.json();if(!r.ok)throw Error(d.error||'读取状态失败');box.innerHTML='<b>'+esc(d.progress)+'</b>'+(d.error?'<br>'+esc(d.error):'')+'<div class="links"><a href="'+esc(resultUrl)+'">复制或打开专属结果页</a></div>';if(d.status==='queued'||d.status==='running')setTimeout(()=>poll(url,resultUrl),1800);}catch(e){box.textContent=e.message;}}
form.addEventListener('submit',async e=>{e.preventDefault();btn.disabled=true;box.style.display='block';box.textContent='正在提交…';sessionStorage.setItem('linkscribe-key',key.value);try{const r=await fetch('/api/jobs',{method:'POST',headers:{'Content-Type':'application/json','X-LinkScribe-Key':key.value},body:JSON.stringify({share_text:document.querySelector('#share').value})});const d=await r.json();if(!r.ok)throw Error(d.error||'提交失败');history.replaceState(null,'',d.result_url);poll(d.status_url,d.result_url);}catch(err){box.textContent=err.message;}finally{btn.disabled=false;}});
</script></body></html>"""


RESULT_HTML = """<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="referrer" content="no-referrer"><title>LinkScribe 任务结果</title><style>body{font-family:"Microsoft YaHei",system-ui;background:#f3f6fb;color:#172033;margin:0;min-height:100vh;display:grid;place-items:center;padding:24px}.card{width:min(620px,100%);background:white;padding:28px;border-radius:18px;box-shadow:0 14px 40px #273b5914}a{color:#315fdb;margin-right:16px;line-height:2}#state{line-height:1.7;color:#526078}</style></head><body><main class="card"><h1>任务结果</h1><div id="state">正在读取状态…</div><div id="files"></div></main><script>
const p=location.pathname.split('/'),id=p[p.length-1],token=new URLSearchParams(location.search).get('token')||'';const api='/api/jobs/'+encodeURIComponent(id)+'?token='+encodeURIComponent(token);function esc(s){return String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));}async function poll(){try{const r=await fetch(api,{cache:'no-store'}),d=await r.json();if(!r.ok)throw Error(d.error||'读取失败');document.querySelector('#state').innerHTML='<b>'+esc(d.progress)+'</b>'+(d.error?'<br>'+esc(d.error):'');if(d.status==='done'){const base='/api/jobs/'+encodeURIComponent(id)+'/files/';document.querySelector('#files').innerHTML='<a href="'+base+'transcript?token='+encodeURIComponent(token)+'">下载文字稿</a><a href="'+base+'subtitles?token='+encodeURIComponent(token)+'">下载字幕</a><a href="'+base+'video?token='+encodeURIComponent(token)+'">下载视频</a>';}else if(d.status==='queued'||d.status==='running')setTimeout(poll,1800);}catch(e){document.querySelector('#state').textContent=e.message;}}poll();
</script></body></html>"""


class LinkScribeHandler(BaseHTTPRequestHandler):
    manager: JobManager
    access_key: str

    def do_GET(self) -> None:
        parsed = urlsplit(self.path)
        parts = [part for part in parsed.path.split("/") if part]
        if parsed.path == "/":
            self._html(INDEX_HTML)
            return
        if len(parts) == 2 and parts[0] == "result":
            job = self._authorized_job(parts[1], parse_qs(parsed.query))
            if job:
                self._html(RESULT_HTML)
            return
        if len(parts) == 3 and parts[:2] == ["api", "jobs"]:
            job = self._authorized_job(parts[2], parse_qs(parsed.query))
            if job:
                self._json(HTTPStatus.OK, self.manager.snapshot(job))
            return
        if len(parts) == 5 and parts[:2] == ["api", "jobs"] and parts[3] == "files":
            job = self._authorized_job(parts[2], parse_qs(parsed.query))
            if job:
                self._serve_result_file(job, parts[4])
            return
        self._json(HTTPStatus.NOT_FOUND, {"error": "页面不存在。"})

    def do_POST(self) -> None:
        if urlsplit(self.path).path != "/api/jobs":
            self._json(HTTPStatus.NOT_FOUND, {"error": "接口不存在。"})
            return
        supplied = self.headers.get("X-LinkScribe-Key", "")
        if not hmac.compare_digest(supplied, self.access_key):
            self._json(HTTPStatus.FORBIDDEN, {"error": "提交密码不正确。"})
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            length = 0
        if length < 1 or length > MAX_REQUEST_BYTES:
            self._json(HTTPStatus.REQUEST_ENTITY_TOO_LARGE, {"error": "提交内容过长。"})
            return
        try:
            payload = json.loads(self.rfile.read(length).decode("utf-8"))
            share_text = str(payload.get("share_text", ""))
            job = self.manager.submit(share_text)
        except (json.JSONDecodeError, UnicodeDecodeError):
            self._json(HTTPStatus.BAD_REQUEST, {"error": "提交格式不正确。"})
            return
        except PipelineError as exc:
            self._json(HTTPStatus.BAD_REQUEST, {"error": str(exc)})
            return
        token = quote(job.token, safe="")
        status_url = f"/api/jobs/{job.id}?token={token}"
        result_url = f"/result/{job.id}?token={token}"
        self._json(
            HTTPStatus.ACCEPTED,
            {"job_id": job.id, "status_url": status_url, "result_url": result_url},
        )

    def _authorized_job(self, job_id: str, query: dict[str, list[str]]) -> WebJob | None:
        job = self.manager.get(job_id)
        token = query.get("token", [""])[0]
        if job is None or not hmac.compare_digest(token, job.token):
            self._json(HTTPStatus.NOT_FOUND, {"error": "任务不存在或结果链接无效。"})
            return None
        return job

    def _serve_result_file(self, job: WebJob, kind: str) -> None:
        if job.status != "done" or job.result is None:
            self._json(HTTPStatus.CONFLICT, {"error": "任务尚未完成。"})
            return
        files = {
            "transcript": job.result.transcript,
            "subtitles": job.result.subtitles,
            "video": job.result.video,
        }
        path = files.get(kind)
        if path is None or not path.is_file():
            self._json(HTTPStatus.NOT_FOUND, {"error": "文件不存在。"})
            return
        content_type = mimetypes.guess_type(path.name)[0] or "application/octet-stream"
        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(path.stat().st_size))
        self.send_header("Content-Disposition", f"attachment; filename*=UTF-8''{quote(path.name)}")
        self._security_headers()
        self.end_headers()
        with path.open("rb") as stream:
            while chunk := stream.read(1024 * 1024):
                self.wfile.write(chunk)

    def _json(self, status: HTTPStatus, payload: dict[str, Any]) -> None:
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self._security_headers()
        self.end_headers()
        self.wfile.write(body)

    def _html(self, body: str) -> None:
        data = body.encode("utf-8")
        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self._security_headers()
        self.end_headers()
        self.wfile.write(data)

    def _security_headers(self) -> None:
        self.send_header("Cache-Control", "no-store")
        self.send_header(
            "Content-Security-Policy",
            "default-src 'self'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; "
            "connect-src 'self'; frame-ancestors 'none'",
        )
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("X-Frame-Options", "DENY")

    def log_message(self, format: str, *args: object) -> None:
        # Query strings contain private per-job result tokens.
        print(f"{self.client_address[0]} - {self.command} {urlsplit(self.path).path}")


def build_server(
    address: tuple[str, int], manager: JobManager, access_key: str
) -> ThreadingHTTPServer:
    class Handler(LinkScribeHandler):
        pass

    Handler.manager = manager
    Handler.access_key = access_key
    return ThreadingHTTPServer(address, Handler)


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="在本机运行 LinkScribe 网页服务")
    parser.add_argument("--host", default="127.0.0.1", help="监听地址")
    parser.add_argument("--port", type=int, default=8765, help="监听端口")
    parser.add_argument("--output", type=Path, default=DEFAULT_WEB_OUTPUT, help="网页任务目录")
    parser.add_argument("--access-key", default=os.environ.get("LINKSCRIBE_ACCESS_KEY", ""))
    parser.add_argument("--open-browser", action="store_true")
    return parser


def _lan_addresses() -> list[str]:
    addresses = {
        item[4][0]
        for item in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET)
        if item[4][0].startswith("10.")
        or item[4][0].startswith("192.168.")
        or any(item[4][0].startswith(f"172.{part}.") for part in range(16, 32))
    }
    return sorted(addresses)


def main() -> None:
    args = _build_parser().parse_args()
    if not args.access_key:
        raise SystemExit("请通过 --access-key 或 LINKSCRIBE_ACCESS_KEY 设置提交密码。")
    manager = JobManager(args.output)
    server = build_server((args.host, args.port), manager, args.access_key)
    local_url = f"http://127.0.0.1:{server.server_port}/"
    print(f"LinkScribe 网页服务：{local_url}")
    for address in _lan_addresses():
        print(f"同一局域网内可使用：http://{address}:{server.server_port}/")
    print("按 Ctrl+C 停止服务。")
    if args.open_browser:
        webbrowser.open(local_url)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
