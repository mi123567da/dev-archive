"""拟人回复速度插件入口"""

import asyncio

from maibot_sdk import MaiBotPlugin

from .config_models import HumanReplySpeedConfig
from .hook_handlers import HumanReplySpeedHookMixin
from .schema_i18n import apply_config_schema_i18n


class HumanReplySpeedPlugin(HumanReplySpeedHookMixin, MaiBotPlugin):
    """让 Bot 的回复节奏更接近真人输入"""

    config_model = HumanReplySpeedConfig

    def __init__(self) -> None:
        """初始化插件运行状态"""

        super().__init__()
        self._chat_locks: dict[str, asyncio.Lock] = {}
        self._command_reply_counts: dict[str, int] = {}
        self._command_reply_deadlines: dict[str, float] = {}

    async def on_load(self) -> None:
        """插件加载时输出当前状态"""

        self.ctx.logger.info("拟人回复速度已加载")

    async def on_unload(self) -> None:
        """插件卸载时清理运行状态"""

        self._command_reply_counts.clear()
        self._command_reply_deadlines.clear()
        self.ctx.logger.info("拟人回复速度已卸载")

    async def on_config_update(self, scope: str, config_data: dict[str, object], version: str) -> None:
        """配置热更新回调"""

        del scope
        del config_data
        del version
        self.ctx.logger.info("拟人回复速度配置已更新")

    async def _wait_in_chat_queue(self, session_id: str, delay_seconds: float) -> None:
        """按聊天流串行等待，避免连续回复乱序"""

        lock = self._chat_locks.setdefault(session_id, asyncio.Lock())
        async with lock:
            await asyncio.sleep(delay_seconds)

    async def _wait_for_chat_queue_turn(self, session_id: str) -> None:
        """不额外等待，只跟随聊天流发送队列"""

        if not self.config.speed.queue_by_chat or not session_id:
            return
        await self._wait_in_chat_queue(session_id, 0.0)

    @classmethod
    def build_config_schema(
        cls,
        *,
        plugin_id: str = "",
        plugin_name: str = "",
        plugin_version: str = "",
        plugin_description: str = "",
        plugin_author: str = "",
    ) -> dict[str, object]:
        """构造带本地化标签的 WebUI 配置 Schema"""

        schema = super().build_config_schema(
            plugin_id=plugin_id,
            plugin_name=plugin_name,
            plugin_version=plugin_version,
            plugin_description=plugin_description,
            plugin_author=plugin_author,
        )
        return apply_config_schema_i18n(schema)


def create_plugin() -> HumanReplySpeedPlugin:
    """创建插件实例"""

    return HumanReplySpeedPlugin()
