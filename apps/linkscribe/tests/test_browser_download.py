from linkscribe.browser_download import is_douyin_url, select_video


def payload(video_id="123", field="play_addr_h264"):
    return {
        "aweme_detail": {
            "aweme_id": video_id,
            "desc": "测试片",
            "video": {
                "duration": 20000,
                field: {"url_list": ["https://v11-weba.douyinvod.com/test.mp4"]},
            },
        }
    }


def test_matches_requested_video_and_duration():
    result = select_video(payload(), "123", "browser-agent")
    assert result.video_id == "123"
    assert result.duration == 20
    assert result.urls == ("https://v11-weba.douyinvod.com/test.mp4",)


def test_rejects_recommendations_and_empty_responses():
    assert select_video(payload("999"), "123", "ua") is None
    assert select_video({"status_code": 0}, "123", "ua") is None


def test_accepts_combined_video_fallback():
    assert select_video(payload(field="play_addr"), "123", "ua") is not None


def test_domain_is_exact():
    assert is_douyin_url("https://v.douyin.com/abc/")
    assert not is_douyin_url("https://v.douyin.com.evil.test/abc/")
