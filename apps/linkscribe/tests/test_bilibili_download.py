from http.cookiejar import Cookie, MozillaCookieJar
from pathlib import Path

from linkscribe import bilibili_download


def _cookie(name: str, value: str) -> Cookie:
    return Cookie(
        version=0,
        name=name,
        value=value,
        port=None,
        port_specified=False,
        domain=".bilibili.com",
        domain_specified=True,
        domain_initial_dot=True,
        path="/",
        path_specified=True,
        secure=True,
        expires=None,
        discard=False,
        comment=None,
        comment_url=None,
        rest={},
        rfc2109=False,
    )


def test_bilibili_domain_is_exact() -> None:
    assert bilibili_download.is_bilibili_url("https://www.bilibili.com/video/BV1xx?p=2")
    assert bilibili_download.is_bilibili_url("https://b23.tv/abc")
    assert not bilibili_download.is_bilibili_url("https://bilibili.com.evil.test/video/BV1xx")


def test_save_cookie_jar_uses_netscape_format(tmp_path: Path) -> None:
    jar = MozillaCookieJar()
    jar.set_cookie(_cookie("SESSDATA", "private-value"))
    target = tmp_path / "bilibili.cookies.txt"
    bilibili_download.save_cookie_jar(jar, target)

    text = target.read_text(encoding="utf-8")
    assert text.startswith("# Netscape HTTP Cookie File")
    assert "SESSDATA" in text


def test_download_command_uses_private_cookie_file(tmp_path: Path) -> None:
    cookie_file = tmp_path / "bilibili.cookies.txt"
    command = bilibili_download.build_download_command(
        "yt-dlp.exe",
        "https://www.bilibili.com/video/BV1xx/?p=2",
        tmp_path,
        cookie_file,
    )
    assert command[command.index("--cookies") + 1] == str(cookie_file)
    assert "--no-playlist" in command
    assert "bv*+ba/b" in command
    assert str(tmp_path / "视频.%(ext)s") in command


def test_parse_multi_part_playlist() -> None:
    payload = {
        "_type": "playlist",
        "id": "BV1abc",
        "title": "课程",
        "entries": [
            {
                "url": "https://www.bilibili.com/video/BV1abc?p=1",
                "title": "课程 p01 绪论",
                "duration": 60,
            },
            {
                "url": "https://www.bilibili.com/video/BV1abc?p=2",
                "title": "课程 p02 安装",
                "duration": 120,
            },
        ],
    }
    parts = bilibili_download.parse_parts(payload, "https://www.bilibili.com/video/BV1abc")
    assert [(part.index, part.title, part.duration) for part in parts] == [
        (1, "绪论", 60.0),
        (2, "安装", 120.0),
    ]
    assert parts[1].url.endswith("?p=2")


def test_parse_single_video() -> None:
    payload = {"id": "BV1abc", "title": "单集课程", "duration": 95}
    parts = bilibili_download.parse_parts(
        payload, "https://www.bilibili.com/video/BV1abc?p=2"
    )
    assert len(parts) == 1
    assert parts[0].index == 2
    assert parts[0].title == "单集课程"


def test_parse_pagelist_keeps_part_titles_and_durations() -> None:
    payload = {
        "code": 0,
        "data": [
            {"page": 1, "part": "Lecture 0 - Functions", "duration": 257},
            {"page": 2, "part": "Lecture 1 - Conditionals", "duration": 6338},
        ],
    }
    parts = bilibili_download.parse_pagelist(payload, "BV1abc")
    assert [(item.index, item.title, item.duration) for item in parts] == [
        (1, "Lecture 0 - Functions", 257.0),
        (2, "Lecture 1 - Conditionals", 6338.0),
    ]
    assert parts[1].url == "https://www.bilibili.com/video/BV1abc?p=2"


def test_quality_commands_have_expected_limits(tmp_path: Path) -> None:
    part = bilibili_download.BilibiliPart(
        3, "第三讲", "https://www.bilibili.com/video/BV1abc?p=3", 300
    )
    cookie = tmp_path / "cookie.txt"

    audio = bilibili_download.build_part_download_command(
        "yt-dlp.exe", part, "audio", tmp_path, cookie
    )
    assert audio[audio.index("--format") + 1] == "ba/bestaudio"
    assert "--extract-audio" in audio
    assert "--audio-format" in audio
    assert any("仅音频" in value for value in audio)

    for quality, height in (("360p", 360), ("720p", 720), ("1080p", 1080)):
        command = bilibili_download.build_part_download_command(
            "yt-dlp.exe", part, quality, tmp_path, cookie
        )
        selector = command[command.index("--format") + 1]
        assert f"height<={height}" in selector
        assert "--merge-output-format" in command
