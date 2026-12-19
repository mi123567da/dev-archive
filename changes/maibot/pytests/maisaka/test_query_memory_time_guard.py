from datetime import datetime, timedelta

from src.maisaka.builtin_tool.query_memory import _build_relative_time_warning
from src.services.memory_service import MemoryHit, MemorySearchResult


def test_relative_time_warning_marks_expired_numeric_event() -> None:
    old_timestamp = (datetime.now() - timedelta(hours=48)).timestamp()
    result = MemorySearchResult(
        hits=[
            MemoryHit(
                content="今天下午要检查服务日志",
                metadata={"time_meta": {"event_time_start": old_timestamp}},
            )
        ]
    )

    warning = _build_relative_time_warning(result)

    assert "EXPIRED EVENTS" in warning
    assert "DO NOT use as today's event" in warning


def test_relative_time_warning_ignores_today_event() -> None:
    result = MemorySearchResult(
        hits=[
            MemoryHit(
                content="今天下午要检查服务日志",
                metadata={"time_meta": {"event_time_start": datetime.now().timestamp()}},
            )
        ]
    )

    assert _build_relative_time_warning(result) == ""


def test_relative_time_warning_marks_stale_text_date() -> None:
    old_date = (datetime.now() - timedelta(days=5)).date().isoformat()
    result = MemorySearchResult(
        hits=[
            MemoryHit(
                content="上周提到要更新插件",
                metadata={"time_meta": {"effective_start_text": old_date}},
            )
        ]
    )

    assert "STALE EVENTS" in _build_relative_time_warning(result)
