"""拟人回复速度 Hook 处理器"""

from time import monotonic
from typing import Any

import asyncio
import random

from maibot_sdk import HookHandler
from maibot_sdk.types import HookMode, HookOrder

from .message_utils import extract_message_text, has_non_text_component, is_pure_emoji_message, message_session_id
from .speed_calculator import calculate_reply_delay

COMMAND_REPLY_CONTEXT_TTL_SECONDS = 60.0


class HumanReplySpeedHookMixin:
    """声明拟人回复速度 Hook 入口"""

    @HookHandler(
        "chat.command.before_execute",
        name="human_reply_speed_command_before_execute",
        description="标记命令执行窗口，避免命令回复被拟人打字延迟影响",
        mode=HookMode.BLOCKING,
        order=HookOrder.LATE,
    )
    async def handle_command_before_execute(self, message: dict[str, Any], **kwargs: Any) -> dict[str, Any] | None:
        """在命令执行前记录当前聊天流"""

        del kwargs

        if not self.config.plugin.enabled:
            return None

        session_id = message_session_id(message)
        if session_id:
            self._mark_command_reply_context(session_id)
        return None

    @HookHandler(
        "chat.command.after_execute",
        name="human_reply_speed_command_after_execute",
        description="清理命令执行窗口标记",
        mode=HookMode.BLOCKING,
        order=HookOrder.LATE,
    )
    async def handle_command_after_execute(self, message: dict[str, Any], **kwargs: Any) -> dict[str, Any] | None:
        """在命令执行后清理当前聊天流"""

        del kwargs

        session_id = message_session_id(message)
        if session_id:
            self._clear_command_reply_context(session_id)
        return None

    @HookHandler(
        "send_service.before_send",
        name="human_reply_speed_before_send",
        description="根据回复文本长度模拟真人打字耗时",
        mode=HookMode.BLOCKING,
        order=HookOrder.LATE,
        timeout_ms=60000,
    )
    async def handle_before_send(self, message: dict[str, Any], **kwargs: Any) -> dict[str, Any] | None:
        """在消息真正发出前按拟人打字速度等待"""

        del kwargs

        if not self.config.plugin.enabled:
            return None
        session_id = message_session_id(message)
        if self._is_command_related_send(message, session_id):
            if self.config.speed.show_simulation_log:
                self.ctx.logger.info(f"跳过命令消息拟人打字等待: session={session_id or 'unknown'}")
            return None
        if self.config.speed.skip_emoji_messages and is_pure_emoji_message(message):
            await self._wait_for_chat_queue_turn(session_id)
            return None

        text = extract_message_text(message)
        if self.config.speed.skip_non_text_messages and has_non_text_component(message) and not text:
            await self._wait_for_chat_queue_turn(session_id)
            return None
        if not text:
            return None

        jitter_ratio = max(0.0, float(self.config.speed.random_jitter_ratio))
        random_factor = random.uniform(max(0.0, 1.0 - jitter_ratio), 1.0 + jitter_ratio)
        delay_seconds = calculate_reply_delay(text, self.config.speed, random_factor=random_factor)
        if delay_seconds <= 0:
            return None

        if self.config.speed.show_simulation_log:
            self.ctx.logger.info(
                f"正在模拟拟人打字速度: delay={delay_seconds:.2f}s chars={len(text)} "
                f"session={session_id or 'unknown'}"
            )
        if self.config.speed.queue_by_chat and session_id:
            await self._wait_in_chat_queue(session_id, delay_seconds)
        else:
            await asyncio.sleep(delay_seconds)
        return None

    def _mark_command_reply_context(self, session_id: str) -> None:
        """标记聊天流正在执行命令"""

        self._cleanup_expired_command_reply_contexts()
        self._command_reply_counts[session_id] = self._command_reply_counts.get(session_id, 0) + 1
        self._command_reply_deadlines[session_id] = monotonic() + COMMAND_REPLY_CONTEXT_TTL_SECONDS

    def _clear_command_reply_context(self, session_id: str) -> None:
        """清理聊天流命令执行标记"""

        current_count = self._command_reply_counts.get(session_id, 0)
        if current_count <= 1:
            self._command_reply_counts.pop(session_id, None)
            self._command_reply_deadlines.pop(session_id, None)
            return
        self._command_reply_counts[session_id] = current_count - 1
        self._command_reply_deadlines[session_id] = monotonic() + COMMAND_REPLY_CONTEXT_TTL_SECONDS

    def _is_command_related_send(self, message: dict[str, Any], session_id: str) -> bool:
        """判断出站消息是否属于命令或命令回复"""

        if bool(message.get("is_command")):
            return True
        if session_id and self._is_command_reply_context_active(session_id):
            return True
        text = extract_message_text(message)
        return text.startswith("/")

    def _is_command_reply_context_active(self, session_id: str) -> bool:
        """判断聊天流是否仍处于命令回复窗口"""

        self._cleanup_expired_command_reply_contexts()
        return self._command_reply_counts.get(session_id, 0) > 0

    def _cleanup_expired_command_reply_contexts(self) -> None:
        """清理过期的命令回复窗口"""

        now = monotonic()
        expired_session_ids = [
            session_id
            for session_id, deadline in self._command_reply_deadlines.items()
            if deadline <= now
        ]
        for session_id in expired_session_ids:
            self._command_reply_counts.pop(session_id, None)
            self._command_reply_deadlines.pop(session_id, None)
