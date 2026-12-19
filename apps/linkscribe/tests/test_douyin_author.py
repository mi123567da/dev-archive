from __future__ import annotations

import threading
import time
from contextlib import contextmanager
from dataclasses import replace
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from io import BytesIO
from types import SimpleNamespace
from urllib.error import HTTPError

import pytest
from PIL import Image

from linkscribe import douyin_author as author


def _jpeg_bytes() -> bytes:
    stream = BytesIO()
    Image.new("RGB", (5, 5), "purple").save(stream, format="JPEG")
    return stream.getvalue()


@contextmanager
def local_server(handler):
    class Server(ThreadingHTTPServer):
        daemon_threads = True

    class RequestHandler(BaseHTTPRequestHandler):
        def do_GET(self):
            handler(self)

        def log_message(self, *_args):
            pass

    server = Server(("127.0.0.1", 0), RequestHandler)
    server_thread = threading.Thread(target=server.serve_forever, daemon=True)
    server_thread.start()
    original_urlopen = author.urllib.request.urlopen
    direct_opener = author.urllib.request.build_opener(author.urllib.request.ProxyHandler({}))
    author.urllib.request.urlopen = direct_opener.open
    try:
        yield f"http://127.0.0.1:{server.server_port}"
    finally:
        author.urllib.request.urlopen = original_urlopen
        server.shutdown()
        server.server_close()
        server_thread.join(timeout=2)


def respond(request, body: bytes, *, declared_length: int | None = None, close: bool = True):
    request.send_response(200)
    request.send_header("Content-Type", "application/octet-stream")
    request.send_header("Content-Length", str(declared_length if declared_length is not None else len(body)))
    request.end_headers()
    request.wfile.write(body)
    request.wfile.flush()
    if close:
        request.close_connection = True


def aweme(aweme_id="123", *, images=None, video=None, author_id="sec123"):
    return {
        "aweme_id": aweme_id,
        "desc": "测试作品 / title",
        "create_time": 1_700_000_000,
        "author": {"sec_uid": author_id, "nickname": "测试用户", "unique_id": "fish0302"},
        "images": images or [],
        "video": video or {},
    }


def test_normalizes_photo_and_ranked_video_payloads():
    photo = author._work_from_aweme(aweme(images=[
        {"url_list": ["http://insecure.test/a", "https://cdn.test/a"]},
        {"download_url_list": ["https://cdn.test/b"]},
        {"display_image": {"url_list": ["https://cdn.test/c"]}},
    ]))
    assert photo is not None
    assert photo.kind == "image"
    assert photo.author_id == "sec123"
    assert photo.images == (("https://cdn.test/a",), ("https://cdn.test/b",), ("https://cdn.test/c",))

    video = author._work_from_aweme(aweme(video={"duration": 12_000, "bit_rate": [
        {"bit_rate": 100, "play_addr": {"url_list": ["https://cdn.test/low"]}},
        {"bit_rate": 900, "play_addr": {"url_list": ["https://cdn.test/high"]}},
    ]}))
    assert video is not None
    assert video.kind == "video"
    assert video.urls == ("https://cdn.test/high",)
    assert video.duration == 12


def test_reads_exact_work_from_camel_case_ssr_hydration():
    payload = {
        "found": [
            {"awemeId": "123", "aweme": {"statusCode": 0, "detail": {
                "awemeId": "123", "awemeType": 68, "createTime": 1_700_000_000,
                "authorInfo": {"secUid": "sec123", "nickname": "测试用户", "uniqueId": "fish0302"},
                "desc": "图片", "images": [{"urlList": ["https://cdn.test/photo.webp"]}],
                "video": {"playAddr": [{"src": "https://cdn.test/music.mp3"}]},
            }}},
            {"awemeId": "999", "aweme": {"statusCode": 0, "detail": {
                "awemeId": "999", "awemeType": 68, "createTime": 1_700_000_001,
                "authorInfo": {"secUid": "other", "nickname": "推荐用户"},
                "desc": "推荐", "images": [{"urlList": ["https://cdn.test/recommended.webp"]}],
            }}},
        ]
    }

    class FakePage:
        def evaluate(self, _script):
            import json

            return [json.dumps(payload)]

    works, author_info = author._ssr_works(FakePage(), expected_id="123")
    assert len(works) == 1
    assert works[0].aweme_id == "123"
    assert works[0].kind == "image"
    assert works[0].images == (("https://cdn.test/photo.webp",),)
    assert works[0].author_handle == "fish0302"
    assert author_info == {"sec_uid": "sec123", "nickname": "测试用户"}
    rejected, rejected_author = author._ssr_works(FakePage(), expected_id="888")
    assert rejected == []
    assert rejected_author is None


def test_reads_escaped_react_server_chunks_and_rejects_recommendations():
    import json
    detail = {"awemeId": "123", "awemeType": 68, "createTime": 1700000000,
              "authorInfo": {"secUid": "sec123", "nickname": "测试用户"},
              "images": [{"urlList": ["https://cdn.test/photo.webp"]}]}
    chunk = "8:" + json.dumps(["$", "div", None, {"aweme": {"detail": detail}}]) + "\n"

    class Page:
        def evaluate(self, _script):
            return [json.dumps([[0], [1, chunk]])]

    works, _info = author._ssr_works(Page(), "123")
    assert len(works) == 1 and works[0].images == (("https://cdn.test/photo.webp",),)
    assert author._ssr_works(Page(), "999")[0] == []


def test_author_store_upserts_orders_filters_and_bounds_page_size(tmp_path):
    store = author.AuthorStore(tmp_path / "author.db")
    first = author._work_from_aweme(aweme("123", images=[{"url_list": ["https://cdn.test/a"]}]))
    second = author._work_from_aweme(aweme("124", video={"play_addr": {"url_list": ["https://cdn.test/v"]}}))
    assert first and second
    store.upsert([first, second])
    store.upsert([first])
    assert store.count("sec123", "all") == 2
    assert store.count("sec123", "image") == 1
    assert store.ids("sec123", "video") == ["124"]
    assert store.works("sec123", "image", limit=10) == [first]
    assert store.works("sec123", "all", limit=10_000) == [second, first]


def test_batch_download_verifies_and_skips_existing_image_set(tmp_path, monkeypatch):
    store = author.AuthorStore(tmp_path / "author.db")
    work = author._work_from_aweme(aweme(images=[
        {"url_list": ["https://cdn.test/a"]},
        {"url_list": ["https://cdn.test/b"]},
    ]))
    assert work
    store.upsert([work])

    def fake_download(_url, target, _stop, progress):
        target.parent.mkdir(parents=True, exist_ok=True)
        Image.new("RGB", (4, 4), "red").save(target, format="JPEG")
        progress(100)

    monkeypatch.setattr(author, "_download", fake_download)
    events = []
    downloader = author.BatchDownloader(
        store, author.BrowserAuthorSource(tmp_path / "state"), tmp_path / "out",
        threading.Event(), lambda kind, payload: events.append((kind, payload)), workers=2,
    )
    result = downloader.run(["123"])
    assert result == author.BatchSummary(1, 1, 0, 0, 0), events
    assert store.downloaded("123", tmp_path / "out")

    second = downloader.run(["123"])
    assert second == author.BatchSummary(1, 0, 1, 0, 0)
    assert any(kind == "item" and payload["status"] == "skipped" for kind, payload in events)


def test_store_does_not_claim_partial_image_sets_complete(tmp_path, monkeypatch):
    store = author.AuthorStore(tmp_path / "author.db")
    work = author._work_from_aweme(aweme(images=[
        {"url_list": ["https://cdn.test/a"]},
        {"url_list": ["https://cdn.test/b"]},
    ]))
    assert work
    store.upsert([work])
    root = tmp_path / "out"
    folder = author._work_folder(root, work) / "图片"
    folder.mkdir(parents=True)
    Image.new("RGB", (3, 3)).save(folder / f"{author._date_title_id(work)}_01.png")
    assert not store.downloaded("123", root)


def test_one_failed_item_does_not_stop_the_rest_of_the_batch(tmp_path, monkeypatch):
    store = author.AuthorStore(tmp_path / "author.db")
    works = [
        author._work_from_aweme(aweme("123", images=[{"url_list": ["https://cdn.test/bad"]}])),
        author._work_from_aweme(aweme("124", images=[{"url_list": ["https://cdn.test/good"]}])),
    ]
    assert all(works)
    store.upsert(works)

    def fake_download(url, target, _stop, progress):
        if url.endswith("bad"):
            raise RuntimeError("fixture media failure")
        Image.new("RGB", (4, 4), "green").save(target, format="JPEG")
        progress(100)

    monkeypatch.setattr(author, "_download", fake_download)
    source = author.BrowserAuthorSource(tmp_path / "state")
    source.refresh = lambda work, _stop, _log: work
    result = author.BatchDownloader(
        store, source, tmp_path / "out", threading.Event(), lambda *_: None, workers=2,
    ).run(["123", "124"])
    assert result == author.BatchSummary(2, 1, 0, 1, 0)
    assert store.downloaded("124", tmp_path / "out")
    assert not store.downloaded("123", tmp_path / "out")


def test_transcripts_get_per_work_names(tmp_path, monkeypatch):
    from linkscribe import core

    store = author.AuthorStore(tmp_path / "author.db")
    first = author._work_from_aweme(aweme("123", video={"play_addr": {"url_list": ["https://cdn.test/a"]}}))
    second = author._work_from_aweme(aweme("124", video={"play_addr": {"url_list": ["https://cdn.test/b"]}}))
    assert first and second
    store.upsert([first, second])

    def fake_transcribe(_video, folder, _log, *, stop):
        txt, srt = folder / "文字稿.txt", folder / "字幕.srt"
        txt.write_text("transcript", encoding="utf-8")
        srt.write_text("subtitle", encoding="utf-8")
        return txt, srt

    monkeypatch.setattr(core, "transcribe_video", fake_transcribe)
    downloader = author.BatchDownloader(
        store, author.BrowserAuthorSource(tmp_path / "state"), tmp_path / "out",
        threading.Event(), lambda *_: None,
    )
    downloader._transcribe(first, tmp_path / "first.mp4")
    downloader._transcribe(second, tmp_path / "second.mp4")
    root = tmp_path / "out"
    first_dir = author._work_folder(root, first) / "文字"
    second_dir = author._work_folder(root, second) / "文字"
    assert (first_dir / f"{author._date_title_id(first)}.txt").is_file()
    assert (second_dir / f"{author._date_title_id(second)}.srt").is_file()
    assert store.transcribed("123", root)
    assert store.transcribed("124", root)


def test_download_retries_truncated_content_length_response(tmp_path):
    hits = 0
    body = _jpeg_bytes()

    def route(request):
        nonlocal hits
        hits += 1
        if hits == 1:
            respond(request, body[:12], declared_length=len(body) + 10)
        else:
            respond(request, body)

    target = tmp_path / "retry.jpg"
    with local_server(route) as base:
        author._download(base + "/truncated", target, threading.Event(), lambda _percent: None)
    assert hits == 2
    assert target.read_bytes() == body
    assert Image.open(target).format == "JPEG"
    assert not target.with_name(target.name + ".part").exists()


def test_download_retries_timeout_then_uses_local_http_server(tmp_path):
    body = _jpeg_bytes()
    hits = 0

    def route(request):
        nonlocal hits
        hits += 1
        respond(request, body)

    target = tmp_path / "timeout-retry.jpg"
    with local_server(route) as base:
        real_urlopen = author.urllib.request.urlopen
        attempts = 0

        def timeout_once(request, timeout):
            nonlocal attempts
            attempts += 1
            if attempts == 1:
                raise TimeoutError("simulated read/connect timeout")
            return real_urlopen(request, timeout=timeout)

        author.urllib.request.urlopen = timeout_once
        try:
            author._download(base + "/timeout", target, threading.Event(), lambda _percent: None)
        finally:
            author.urllib.request.urlopen = real_urlopen
    assert attempts == 2
    assert hits == 1
    assert target.read_bytes() == body


def test_download_cancellation_cleans_partial_file(tmp_path):
    stop = threading.Event()
    body_started = threading.Event()

    def route(request):
        request.send_response(200)
        request.send_header("Content-Length", "1000000")
        request.end_headers()
        request.wfile.write(b"x" * 1024)
        request.wfile.flush()
        body_started.set()
        # Keep the response open long enough for the downloader to observe stop.
        time.sleep(0.25)
        try:
            request.wfile.write(b"y" * 1024)
            request.wfile.flush()
        except (ConnectionError, OSError):
            pass

    target = tmp_path / "cancelled.bin"
    errors = []
    with local_server(route) as base:
        worker = threading.Thread(
            target=lambda: _capture_error(
                errors, lambda: author._download(base + "/slow", target, stop, lambda _p: None)
            ),
            daemon=True,
        )
        worker.start()
        assert body_started.wait(3)
        stop.set()
        worker.join(timeout=3)
    assert not worker.is_alive()
    assert errors and isinstance(errors[0], InterruptedError)
    assert not target.exists()
    assert not target.with_name(target.name + ".part").exists()


def _capture_error(errors, action):
    try:
        action()
    except Exception as exc:  # noqa: BLE001 - surface worker outcome to the test thread.
        errors.append(exc)


def test_failed_force_download_preserves_previous_verified_file(tmp_path):
    target = tmp_path / "existing.jpg"
    old = _jpeg_bytes()
    target.write_bytes(old)

    def route(request):
        respond(request, b"not an image")

    with local_server(route) as base, pytest.raises(ValueError, match="校验失败"):
        author._download_verified(
            base + "/bad-image", target, threading.Event(), lambda _p: None,
            author._valid_image, image=True,
        )
    assert target.read_bytes() == old
    assert not target.with_name("existing.stage.jpg").exists()


def test_video_validator_checks_av_stream_and_duration(tmp_path, monkeypatch):
    import av

    path = tmp_path / "video.mp4"
    path.write_bytes(b"container fixture")

    class Container:
        def __init__(self, *, video_stream=True, duration=10):
            self.streams = SimpleNamespace(video=[object()] if video_stream else [])
            self.duration = duration * 1_000_000

        def __enter__(self):
            return self

        def __exit__(self, *_args):
            return False

    current = Container()
    monkeypatch.setattr(av, "open", lambda _path: current)
    assert author._valid_video(path, expected_duration=12)
    assert not author._valid_video(path, expected_duration=20)
    current = Container(video_stream=False)
    assert not author._valid_video(path)


def test_concurrent_batch_never_exceeds_three_workers(tmp_path, monkeypatch):
    store = author.AuthorStore(tmp_path / "author.db")
    works = [
        author._work_from_aweme(
            aweme(str(100 + index), images=[{"url_list": [f"https://cdn.test/{index}"]}])
        )
        for index in range(8)
    ]
    assert all(works)
    store.upsert(works)
    guard = threading.Lock()
    active = peak = 0

    def fake_download(_url, target, _stop, progress):
        nonlocal active, peak
        with guard:
            active += 1
            peak = max(peak, active)
        time.sleep(0.03)
        if _url.endswith("/3"):
            with guard:
                active -= 1
            raise RuntimeError("fixture failure among concurrent items")
        Image.new("RGB", (3, 3), "blue").save(target, format="JPEG")
        progress(100)
        with guard:
            active -= 1

    monkeypatch.setattr(author, "_download", fake_download)
    result = author.BatchDownloader(
        store, author.BrowserAuthorSource(tmp_path / "state"), tmp_path / "out",
        threading.Event(), lambda *_: None, workers=20,
    ).run([work.aweme_id for work in works])
    assert peak == 3
    assert result == author.BatchSummary(8, 7, 0, 1, 0)


def test_cancelled_batch_does_not_start_pending_items(tmp_path, monkeypatch):
    store = author.AuthorStore(tmp_path / "author.db")
    works = [
        author._work_from_aweme(
            aweme(str(200 + index), images=[{"url_list": [f"https://cdn.test/{index}"]}])
        )
        for index in range(7)
    ]
    assert all(works)
    store.upsert(works)
    stop = threading.Event()
    three_started = threading.Barrier(3)
    started_ids = []

    def fake_download(url, target, _stop, progress):
        started_ids.append(url.rsplit("/", 1)[-1])
        three_started.wait(timeout=3)
        stop.set()
        Image.new("RGB", (3, 3), "orange").save(target, format="JPEG")
        progress(100)

    monkeypatch.setattr(author, "_download", fake_download)
    events = []
    result = author.BatchDownloader(
        store, author.BrowserAuthorSource(tmp_path / "state"), tmp_path / "out",
        stop, lambda kind, payload: events.append((kind, payload)), workers=3,
    ).run([work.aweme_id for work in works])
    assert len(started_ids) == 3
    # Cancellation before validation/commit must not publish the three staged files.
    assert result == author.BatchSummary(7, 0, 0, 0, 7)
    cancelled_ids = {
        payload["id"] for kind, payload in events
        if kind == "item" and payload["status"] == "cancelled"
    }
    assert cancelled_ids == {work.aweme_id for work in works}
    assert not list((tmp_path / "out").rglob("*.jpg"))


@pytest.mark.parametrize("wrong_field", ["aweme_id", "author_id"])
def test_expired_media_refresh_must_keep_exact_work_and_author(tmp_path, monkeypatch, wrong_field):
    store = author.AuthorStore(tmp_path / "author.db")
    work = author._work_from_aweme(
        aweme("321", video={"play_addr": {"url_list": ["https://expired.test/video"]}})
    )
    assert work
    store.upsert([work])
    wrong = author.Work(
        aweme_id="999" if wrong_field == "aweme_id" else work.aweme_id,
        author_id="other-author" if wrong_field == "author_id" else work.author_id,
        author_name=work.author_name,
        title=work.title,
        created=work.created,
        kind="video",
        cover="",
        images=(),
        urls=("https://cdn.test/recommended.mp4",),
        duration=0,
        author_handle=work.author_handle,
    )
    source = author.BrowserAuthorSource(tmp_path / "state")
    source.refresh = lambda *_args: wrong
    monkeypatch.setattr(author, "_download", lambda *_args: (_ for _ in ()).throw(HTTPError("", 403, "expired", {}, None)))
    monkeypatch.setattr(author, "_valid_video", lambda *_args: True)
    result = author.BatchDownloader(
        store, source, tmp_path / "out", threading.Event(), lambda *_: None,
    ).run([work.aweme_id])
    assert result == author.BatchSummary(1, 0, 0, 1, 0)
    assert not store.downloaded(work.aweme_id, tmp_path / "out")


def test_expired_video_url_refreshes_once_for_same_work(tmp_path, monkeypatch):
    store = author.AuthorStore(tmp_path / "author.db")
    work = author._work_from_aweme(
        aweme("654", video={"play_addr": {"url_list": ["https://cdn.test/expired"]}})
    )
    assert work
    store.upsert([work])
    refresh_calls = []
    source = author.BrowserAuthorSource(tmp_path / "state")

    def refresh(received, _stop, _log):
        refresh_calls.append(received.aweme_id)
        return replace(received, urls=("https://cdn.test/refreshed",))

    def fake_download(url, target, _stop, _progress):
        if url.endswith("expired"):
            raise HTTPError(url, 403, "expired", {}, None)
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(b"validated fixture video")

    source.refresh = refresh
    monkeypatch.setattr(author, "_download", fake_download)
    monkeypatch.setattr(author, "_valid_video", lambda _path, _duration=0: True)
    result = author.BatchDownloader(
        store, source, tmp_path / "out", threading.Event(), lambda *_: None,
    ).run([work.aweme_id])
    assert result == author.BatchSummary(1, 1, 0, 0, 0)
    assert refresh_calls == [work.aweme_id]
    assert store.downloaded(work.aweme_id, tmp_path / "out")
    target = author._work_folder(tmp_path / "out", work) / "视频" / f"{author._date_title_id(work)}.mp4"
    assert target.read_bytes() == b"validated fixture video"


def test_video_transcription_is_optional_unique_and_reused_when_missing(tmp_path, monkeypatch):
    from linkscribe import core

    store = author.AuthorStore(tmp_path / "author.db")
    first = author._work_from_aweme(
        aweme("701", video={"play_addr": {"url_list": ["https://cdn.test/first"]}})
    )
    second = author._work_from_aweme(
        aweme("702", video={"play_addr": {"url_list": ["https://cdn.test/second"]}})
    )
    assert first and second
    store.upsert([first, second])
    download_calls = []
    transcript_calls = []

    def fake_download(url, target, _stop, progress):
        download_calls.append(url)
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(b"fixture mp4")
        progress(100)

    def fake_transcribe(video, folder, _log, *, stop):
        transcript_calls.append(video.name)
        txt, srt = folder / "文字稿.txt", folder / "字幕.srt"
        txt.write_text(f"text for {video.name}", encoding="utf-8")
        srt.write_text(f"subtitle for {video.name}", encoding="utf-8")
        return txt, srt

    monkeypatch.setattr(author, "_download", fake_download)
    monkeypatch.setattr(author, "_valid_video", lambda _path, _duration=0: True)
    monkeypatch.setattr(core, "transcribe_video", fake_transcribe)
    source = author.BrowserAuthorSource(tmp_path / "state")
    no_transcription = author.BatchDownloader(
        store, source, tmp_path / "out", threading.Event(), lambda *_: None,
        auto_transcribe=False,
    ).run([first.aweme_id])
    assert no_transcription.completed == 1
    assert not transcript_calls
    assert not store.transcribed(first.aweme_id, tmp_path / "out")

    with_transcription = author.BatchDownloader(
        store, source, tmp_path / "out", threading.Event(), lambda *_: None,
        auto_transcribe=True, workers=2,
    ).run([first.aweme_id, second.aweme_id])
    assert with_transcription == author.BatchSummary(2, 2, 0, 0, 0)
    # First was already downloaded, so only its missing transcript is generated.
    assert len(download_calls) == 2
    assert len(transcript_calls) == 2
    assert store.transcribed(first.aweme_id, tmp_path / "out")
    assert store.transcribed(second.aweme_id, tmp_path / "out")
    first_text = author._work_folder(tmp_path / "out", first) / "文字" / f"{author._date_title_id(first)}.txt"
    second_text = author._work_folder(tmp_path / "out", second) / "文字" / f"{author._date_title_id(second)}.txt"
    assert first_text.read_text(encoding="utf-8").endswith("701.mp4")
    assert second_text.read_text(encoding="utf-8").endswith("702.mp4")

    selected_again = author.BatchDownloader(
        store, source, tmp_path / "out", threading.Event(), lambda *_: None,
        auto_transcribe=True,
    ).run([first.aweme_id])
    assert selected_again.skipped == 1
    assert len(transcript_calls) == 2
