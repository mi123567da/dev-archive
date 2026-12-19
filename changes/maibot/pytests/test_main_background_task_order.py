from collections.abc import Awaitable, Callable

import pytest

from src import main
from src.emoji_system import emoji_cache_cleanup
from src.services import image_path_maintenance_service


@pytest.mark.asyncio
async def test_image_path_maintenance_finishes_before_emoji_cleanup(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    events: list[str] = []

    async def maintenance() -> None:
        events.extend(("maintenance-start", "maintenance-finish"))

    async def cleanup() -> None:
        events.append("cleanup-start")

    monkeypatch.setattr(image_path_maintenance_service, "run_image_path_maintenance_background", maintenance)
    monkeypatch.setattr(emoji_cache_cleanup, "periodic_emoji_cache_cleanup", cleanup)

    runner: Callable[[], Awaitable[None]] = main._run_image_path_maintenance_then_emoji_cache_cleanup
    await runner()

    assert events == ["maintenance-start", "maintenance-finish", "cleanup-start"]
