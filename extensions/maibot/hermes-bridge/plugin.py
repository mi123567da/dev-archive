"""Hermes Agent 桥接插件

把 QQ 私聊消息桥接到电脑上的 Hermes Agent：
- 用户私聊 bot（林笙）以 /hermes 开头 → 插件调用 `hermes -z "<任务>"` 单次执行
- 执行结果通过 MaiBot 发回用户 QQ
- 提供 HTTP API，Hermes 侧完成任务后可主动推送消息给用户 QQ

白名单机制：只有 config 里 whitelist_users 的用户能触发。
"""

import asyncio
import os
import subprocess
from typing import Any

from maibot_sdk import API, Command, EventHandler, Field, MaiBotPlugin, PluginConfigBase
from maibot_sdk.types import EventType


class PluginSectionConfig(PluginConfigBase):
    """插件基础配置"""

    __ui_label__ = "基础设置"
    __ui_icon__ = "package"
    __ui_order__ = 0

    enabled: bool = Field(default=False, description="是否启用此插件")
    config_version: str = Field(default="1.0.0", description="配置版本号")
    whitelist_users: str = Field(
        default="0",
        description="白名单用户 QQ 号，多个用英文逗号分隔",
    )
    hermes_path: str = Field(
        default="",
        description="Hermes 可执行文件路径（留空自动用 PATH 中的 hermes）",
    )
    working_dir: str = Field(
        default="./workspace",
        description="Hermes 工作目录（任务执行上下文）",
    )
    command_prefix: str = Field(
        default="/hermes",
        description="命令前缀，只有以此开头的私聊消息会转发给 Hermes",
    )
    timeout_seconds: int = Field(
        default=300,
        description="Hermes 单次执行最长等待秒数",
    )
    report_port: int = Field(
        default=8765,
        description="汇报用 HTTP 端口（Hermes 侧 POST 推送消息到此端口）",
    )


class HermesBridgeConfig(PluginConfigBase):
    """完整配置"""

    plugin: PluginSectionConfig = Field(default_factory=PluginSectionConfig)


class HermesBridgePlugin(MaiBotPlugin):
    """Hermes Agent 桥接插件"""

    config_model = HermesBridgeConfig

    async def on_load(self) -> None:
        self.ctx.logger.info("Hermes 桥接插件已加载")
        self._running_tasks: dict = {}
        self._last_report_target: str = ""

    async def on_unload(self) -> None:
        self.ctx.logger.info("Hermes 桥接插件已卸载")

    async def on_config_update(self, scope: str, config_data: dict, version: str) -> None:
        self.ctx.logger.info("Hermes 桥接插件配置已更新")

    def _extract_user_id(self, message: dict) -> str:
        """从消息结构中提取发送者用户 ID"""
        for key in ("user_id", "sender_id"):
            if key in message:
                return str(message[key])

        msg_info = message.get("message_info") or {}
        user_info = msg_info.get("user_info") or {}
        if user_info:
            uid = user_info.get("user_id") or user_info.get("id")
            if uid:
                return str(uid)

        sender = message.get("sender") or {}
        if sender:
            uid = sender.get("user_id") or sender.get("id")
            if uid:
                return str(uid)

        add_config = message.get("message_info", {}).get("additional_config") or {}
        uid = add_config.get("platform_io_target_user_id")
        if uid:
            return str(uid)

        return ""

    def _is_private_chat(self, message: dict) -> bool:
        """判断消息是否为私聊"""
        if message.get("is_private") is True:
            return True

        chat_type = (
            message.get("chat_type")
            or message.get("scene")
            or message.get("detail_type")
            or ""
        )
        if chat_type in ("private", "direct"):
            return True

        add_config = message.get("message_info", {}).get("additional_config") or {}
        napcat_type = (
            add_config.get("napcat_message_type")
            or add_config.get("napcat_notice_type")
            or ""
        )
        if napcat_type == "private":
            return True

        if add_config.get("platform_io_target_user_id") is not None:
            return True

        return False

    def _get_whitelist(self) -> list:
        raw = self.config.plugin.whitelist_users
        return [uid.strip() for uid in raw.split(",") if uid.strip()]

    async def _run_hermes(self, task_text: str) -> str:
        """异步执行 hermes -z，返回输出文本"""
        hermes = self.config.plugin.hermes_path.strip() or "hermes"
        wd = self.config.plugin.working_dir.strip() or os.path.expanduser("~")
        timeout = self.config.plugin.timeout_seconds

        self.ctx.logger.info(f"Hermes 执行任务: {task_text[:80]}...")

        cmd = [hermes, "-z", task_text, "--ignore-user-config"]

        try:
            proc = await asyncio.create_subprocess_exec(
                *cmd,
                cwd=wd,
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.PIPE,
                env={**os.environ, "PYTHONUTF8": "1"},
            )
            try:
                stdout, stderr = await asyncio.wait_for(proc.communicate(), timeout=timeout)
            except asyncio.TimeoutError:
                proc.kill()
                return f"超时（>{timeout}s），任务可能仍在后台继续，可稍后问我要结果。"

            out = stdout.decode("utf-8", errors="replace").strip()
            err = stderr.decode("utf-8", errors="replace").strip()

            if proc.returncode != 0:
                return f"退出码 {proc.returncode}\n{err[-800:] if err else '无错误输出'}"

            if not out:
                return "执行完成（无文本输出）"
            return out[-1500:]

        except FileNotFoundError:
            return f"找不到 Hermes 可执行文件: {hermes}"
        except Exception as e:
            return f"Hermes 执行异常: {e}"

    @EventHandler(
        "hermes_bridge_message",
        description="捕获私聊消息，/hermes 前缀转发给 Hermes Agent",
        event_type=EventType.ON_MESSAGE,
    )
    async def handle_message(self, message: Any = None, stream_id: str = "", **kwargs: Any):
        """私聊消息 → Hermes 桥接"""
        del kwargs

        if not self.config.plugin.enabled:
            return True, True, "插件未启用，跳过", None, None

        if not isinstance(message, dict) or not message:
            return True, True, "无消息内容", None, None

        user_id = self._extract_user_id(message)
        is_private = self._is_private_chat(message)

        if not is_private:
            return True, True, "非私聊，跳过", None, None

        if user_id not in self._get_whitelist():
            self.ctx.logger.debug(f"用户 {user_id} 不在白名单，跳过")
            return True, True, "非白名单用户，跳过", None, None

        raw = message.get("processed_plain_text") or message.get("raw_message") or ""
        text = str(raw).strip()

        prefix = self.config.plugin.command_prefix.strip() or "/hermes"
        if not text.startswith(prefix):
            return True, True, "非命令消息，跳过", None, None

        task_text = text[len(prefix):].strip()
        if not task_text:
            await self.ctx.send.text(
                f"用法：{prefix} <任务描述>\n例如：{prefix} 帮我看看工作目录下有什么",
                stream_id,
            )
            return True, True, "空任务提示", None, None

        self.ctx.logger.info(f"桥接 Hermes | 用户 {user_id} | 任务: {task_text[:100]}")
        self._last_report_target = stream_id

        await self.ctx.send.text(
            f"已收到任务，Hermes 处理中（{self.config.plugin.timeout_seconds}s 内回复）...",
            stream_id,
        )

        async def _task_wrapper():
            result = await self._run_hermes(task_text)
            try:
                await self.ctx.send.text(f"Hermes 结果：\n{result}", stream_id)
            except Exception as e:
                self.ctx.logger.error(f"发送 Hermes 结果失败: {e}")

        task = asyncio.create_task(_task_wrapper())
        self._running_tasks[stream_id] = task
        task.add_done_callback(lambda t: self._running_tasks.pop(stream_id, None))

        return True, True, "已转发 Hermes", None, None

    @API(
        "hermes_report",
        description="Hermes 侧推送消息给用户 QQ（汇报用）",
        version="1",
        public=True,
    )
    async def handle_report(self, message: str = "", target_stream_id: str = "", **kwargs: Any):
        """Hermes 完成任务后，主动推送消息给用户 QQ。"""
        del kwargs

        if not message:
            return {"ok": False, "error": "message 不能为空"}

        target = target_stream_id or self._last_report_target
        if not target:
            self.ctx.logger.warning("无已知 stream_id，推送失败，请传 target_stream_id")
            return {"ok": False, "error": "unknown target_stream_id"}

        self._last_report_target = target
        sent = await self.ctx.send.text(message, target)
        return {"ok": bool(sent), "sent_to": target}

    @Command("set_report_target", description="设置汇报目标", pattern=r"^/set_report_target\s+(\S+)$")
    async def handle_set_target(self, stream_id: str = "", **kwargs: Any):
        """手动设置汇报目标 stream_id"""
        matched = kwargs.get("matched_groups") or {}
        target = matched.get("1", "") if isinstance(matched, dict) else ""
        if not target:
            return False, "用法：/set_report_target <stream_id>", True
        self._last_report_target = target
        await self.ctx.send.text(f"汇报目标已设置为 {target}", stream_id)
        return True, f"已设置汇报目标 {target}", True


def create_plugin():
    return HermesBridgePlugin()
