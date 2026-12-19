"""
本地可控主动发言 + 定时发言 + 计划消息插件 (local_proactive_scheduler)

功能:
  1. 定时按时间点向指定群/私聊发送消息（固定文本或 LLM 生成）
  2. 主动闲聊：群长时间沉默时低概率发起自然话题
  3. /proactive 管理命令：status / on / off / dryrun / test
  4. 多层安全限制：白名单、静默时间、冷却、每日上限、@全体防护、dry_run

设计原则:
  - 默认关闭，必须用户主动配置白名单并启用后才工作
  - 所有开关和限制都在配置文件中可控
  - 每条决策（发送/跳过/拦截）都写日志，方便排查
"""

from __future__ import annotations

import asyncio
import hashlib
import inspect
import json
import os
import random
import re
import sqlite3
import time
from datetime import datetime, timedelta
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

try:
    from maibot_sdk import Command, Field, MaiBotPlugin, PluginConfigBase
except ImportError:
    # 兼容旧版本 SDK（部分用户可能还未升级）
    from pydantic import BaseModel as PluginConfigBase  # type: ignore[assignment]
    from pydantic import Field  # type: ignore[assignment]

    class Command:  # type: ignore[no-redef]
        """最小 Command 兼容定义。"""

        def __init__(self, name: str = "", description: str = "", pattern: str = "", **kwargs: Any) -> None:
            self.name = name
            self.description = description
            self.pattern = pattern

        def __call__(self, func: Any) -> Any:
            func._maibot_command_name = self.name
            func._maibot_command_description = self.description
            func._maibot_command_pattern = self.pattern
            return func


# ============================================================
# 工具函数
# ============================================================

def _build_target_key(target_type: str, target_id: str) -> str:
    """构建目标唯一键，用于冷却和每日计数器。"""
    return f"{target_type}_{target_id}"


def _build_stream_id(platform: str, target_type: str, target_id: str) -> str:
    """构建 stream_id（MD5 哈希），与 MaiBot 框架保持一致。

    规则（参考 ChatSession 模型）：
      - 群聊: MD5("平台_群号")
      - 私聊: MD5("平台_QQ号_private")
    """
    if target_type == "group":
        raw = f"{platform}_{target_id}"
    else:
        raw = f"{platform}_{target_id}_private"
    return hashlib.md5(raw.encode()).hexdigest()


def _contains_at_all(text: str) -> bool:
    """检查文本是否包含 @全体成员 相关模式。"""
    patterns = [
        r"@全体成员",
        r"@all",
        r"@everyone",
        r"@所有人",
    ]
    return any(re.search(p, text, re.IGNORECASE) for p in patterns)


def _parse_time(time_str: str) -> Tuple[int, int]:
    """解析 "HH:MM" 格式的时间字符串，返回 (hour, minute)。"""
    parts = time_str.strip().split(":")
    if len(parts) != 2:
        raise ValueError(f"时间格式错误: {time_str}，应为 HH:MM")
    return int(parts[0]), int(parts[1])


def _time_in_range(current_h: int, current_m: int, start_h: int, start_m: int, end_h: int, end_m: int) -> bool:
    """判断当前时间是否在 [start, end) 区间内（支持跨天，如 22:00-08:00）。"""
    current_minutes = current_h * 60 + current_m
    start_minutes = start_h * 60 + start_m
    end_minutes = end_h * 60 + end_m

    if start_minutes <= end_minutes:
        # 同一天内，如 00:00-08:30
        return start_minutes <= current_minutes < end_minutes
    else:
        # 跨天，如 22:00-08:00
        return current_minutes >= start_minutes or current_minutes < end_minutes


# ============================================================
# 配置模型
# ============================================================

class InitiativeRulesConfig(PluginConfigBase):
    """主动闲聊规则配置。"""

    enabled: bool = Field(default=False, description="是否启用主动闲聊")
    check_interval_minutes: int = Field(default=10, description="检查间隔（分钟）")
    idle_timeout_minutes_min: int = Field(default=30, description="群至少沉默多少分钟才考虑发言")
    idle_timeout_minutes_max: int = Field(default=90, description="超过多少分钟不再等待")
    probability: float = Field(default=0.15, description="每次检查时发言的概率 (0.0-1.0)")
    context_messages: int = Field(default=3, description="发言前参考的最近消息数量")
    use_persona: bool = Field(default=True, description="是否使用 Bot 人格设定")
    random_delay_seconds: List[int] = Field(default_factory=lambda: [30, 300], description="命中后随机延迟秒数 [min, max]")


class RandomDelayConfig(PluginConfigBase):
    """随机延迟配置。"""

    enabled: bool = Field(default=True, description="是否启用随机延迟")
    min_minutes: int = Field(default=0, description="最小随机延迟分钟数")
    max_minutes: int = Field(default=5, description="最大随机延迟分钟数")


class LLMConfig(PluginConfigBase):
    """LLM 调用配置。"""

    timeout_seconds: int = Field(default=180, description="LLM 请求超时秒数")
    retry_times: int = Field(default=2, description="重试次数")
    retry_delay_seconds: float = Field(default=2.0, description="重试间隔秒数")


class ScheduleItem(PluginConfigBase):
    """单个定时消息。"""

    time: str = Field(default="08:00", description="发送时间 HH:MM")
    target_type: str = Field(default="group", description="目标类型: group / private")
    target_id: str = Field(default="", description="目标群号或 QQ 号")
    message: str = Field(default="", description="固定文本（与 prompt 二选一）")
    prompt: str = Field(default="", description="LLM 生成提示词（需设置 use_llm=true）")
    use_llm: bool = Field(default=False, description="是否使用 LLM 生成")


class PluginSectionConfig(PluginConfigBase):
    """插件主配置。"""

    config_version: str = Field(default="1.0.0", description="配置版本号")
    enabled: bool = Field(default=False, description="总开关")
    dry_run: bool = Field(default=True, description="演练模式")
    command_prefix: str = Field(default="/proactive", description="命令前缀")
    allow_groups: List[str] = Field(default_factory=list, description="允许主动发言的群号白名单")
    allow_private_users: List[str] = Field(default_factory=list, description="允许主动私聊的QQ号白名单")
    auto_allow_known_private_users: bool = Field(default=False, description="自动把本地数据库中出现过的私聊用户加入主动私聊白名单")
    auto_allow_private_exclude_users: List[str] = Field(default_factory=list, description="自动加入私聊白名单时排除的QQ号")
    quiet_hours_start: str = Field(default="00:00", description="静默开始时间")
    quiet_hours_end: str = Field(default="08:30", description="静默结束时间")
    max_per_day_per_target: int = Field(default=3, description="每个目标每天最多主动发几条")
    cooldown_minutes: int = Field(default=15, description="同一目标最小发言间隔（分钟）")
    schedules: List[ScheduleItem] = Field(default_factory=list, description="定时消息列表")
    initiative_rules: InitiativeRulesConfig = Field(default_factory=InitiativeRulesConfig, description="主动闲聊规则")
    random_delay: RandomDelayConfig = Field(default_factory=RandomDelayConfig, description="随机延迟配置")
    llm: LLMConfig = Field(default_factory=LLMConfig, description="LLM 配置")


class ProactiveSchedulerConfig(PluginConfigBase):
    """插件配置根。"""

    plugin: PluginSectionConfig = Field(default_factory=PluginSectionConfig)


# ============================================================
# 插件主类
# ============================================================

class ProactiveSchedulerPlugin(MaiBotPlugin):
    """可控主动发言 + 定时发言 + 计划消息插件。"""

    config_model = ProactiveSchedulerConfig

    # ---- 内部状态 ----
    # daily_counters: {"date": "2026-06-13", "counters": {"group_xxx": 2}, "last_send_times": {"group_xxx": 1718286420.0}}
    _daily_counters: Dict[str, Any] = {}
    # 已触发的定时消息记录：{(schedule_index, date_string)} 防止同一分钟重复触发
    _triggered_schedules: set = set()
    # 数据目录
    _data_dir: Path = None  # type: ignore[assignment]
    _counters_file: Path = None  # type: ignore[assignment]
    # 调度任务引用
    _schedule_task: Optional[asyncio.Task] = None
    _initiative_task: Optional[asyncio.Task] = None

    # ============================================================
    # 生命周期
    # ============================================================

    async def on_load(self) -> None:
        """插件加载时初始化数据和启动调度器。"""
        self._init_data_dir()
        self._load_daily_counters()
        allowed_private_users = self._get_allowed_private_users()
        self.ctx.logger.info(
            "[proactive] 插件已加载 | enabled=%s dry_run=%s allow_groups=%d allow_private_manual=%d "
            "allow_private_total=%d auto_private=%s schedules=%d quiet=%s-%s cooldown=%dmin max_per_day=%d",
            self.config.plugin.enabled,
            self.config.plugin.dry_run,
            len(self.config.plugin.allow_groups),
            len(self.config.plugin.allow_private_users),
            len(allowed_private_users),
            self.config.plugin.auto_allow_known_private_users,
            len(self.config.plugin.schedules),
            self.config.plugin.quiet_hours_start,
            self.config.plugin.quiet_hours_end,
            self.config.plugin.cooldown_minutes,
            self.config.plugin.max_per_day_per_target,
        )

        if self.config.plugin.enabled:
            self._start_schedulers()

    async def on_unload(self) -> None:
        """插件卸载时停止调度器。"""
        self._stop_schedulers()
        self.ctx.logger.info("[proactive] 插件已卸载")

    async def on_config_update(self, new_config: dict) -> None:
        """配置更新时重新加载。"""
        self.ctx.logger.info("[proactive] 配置已更新，重新加载调度器")
        self._stop_schedulers()
        # 配置由框架自动更新到 self.config
        if self.config.plugin.enabled:
            self._start_schedulers()

    # ============================================================
    # 数据持久化
    # ============================================================

    def _init_data_dir(self) -> None:
        """初始化数据目录。"""
        # 从日志路径推断 data 目录
        base_dir = Path(os.getcwd())
        self._data_dir = base_dir / "data" / "plugins" / "local_proactive_scheduler"
        self._data_dir.mkdir(parents=True, exist_ok=True)
        self._counters_file = self._data_dir / "daily_counters.json"

    def _load_daily_counters(self) -> None:
        """从文件加载每日计数器，如果日期已变更则重置。"""
        today = datetime.now().strftime("%Y-%m-%d")
        try:
            if self._counters_file and self._counters_file.exists():
                with open(self._counters_file, "r", encoding="utf-8") as f:
                    data = json.load(f)
                if data.get("date") == today:
                    self._daily_counters = data
                    self.ctx.logger.debug(
                        "[proactive] 已加载今日计数器: %d 个目标",
                        len(data.get("counters", {})),
                    )
                    return
        except Exception as e:
            self.ctx.logger.warning("[proactive] 加载计数器失败: %s", e)

        # 新的一天，重置
        self._daily_counters = {
            "date": today,
            "counters": {},
            "last_send_times": {},
        }
        self._save_counters()

    def _save_counters(self) -> None:
        """保存每日计数器到文件。"""
        try:
            if self._counters_file:
                with open(self._counters_file, "w", encoding="utf-8") as f:
                    json.dump(self._daily_counters, f, ensure_ascii=False, indent=2)
        except Exception as e:
            self.ctx.logger.error("[proactive] 保存计数器失败: %s", e)

    def _check_and_reset_counters(self) -> None:
        """检查日期是否变更，如是则重置计数器。"""
        today = datetime.now().strftime("%Y-%m-%d")
        if self._daily_counters.get("date") != today:
            self.ctx.logger.info("[proactive] 日期变更 %s → %s，重置每日计数器", self._daily_counters.get("date"), today)
            self._daily_counters = {
                "date": today,
                "counters": {},
                "last_send_times": {},
            }
            self._save_counters()

    # ============================================================
    # 安全校验（全部通过才允许发送）
    # ============================================================

    def _get_platform(self) -> str:
        """获取当前平台名称。"""
        value = self._safe_config_get("platform", "qq")
        return value or "qq"

    def _safe_config_get(self, key: str, default: str = "") -> str:
        """同步上下文里安全读取配置；若 SDK 返回协程则回退默认值。"""
        try:
            value = self.ctx.config.get(key, default)
        except Exception:
            return default
        if inspect.isawaitable(value):
            close = getattr(value, "close", None)
            if callable(close):
                close()
            return default
        return str(value or default).strip()

    def _get_bot_account_id(self) -> str:
        """获取当前机器人账号，用于避免把自己加入私聊白名单。"""
        for key in ("qq_account", "account_id"):
            value = self._safe_config_get(key, "")
            if value:
                return value
        return ""

    def _get_auto_allowed_private_users(self) -> List[str]:
        """从本地 chat_sessions 中读取已出现过的私聊用户。"""
        if not self.config.plugin.auto_allow_known_private_users:
            return []

        db_path = Path("data") / "MaiBot.db"
        if not db_path.exists():
            self.ctx.logger.warning("[proactive] 自动私聊白名单跳过：未找到 %s", db_path)
            return []

        platform = self._get_platform()
        bot_account_id = self._get_bot_account_id()
        excluded = {
            str(user_id).strip()
            for user_id in self.config.plugin.auto_allow_private_exclude_users
            if str(user_id).strip()
        }
        if bot_account_id:
            excluded.add(bot_account_id)

        try:
            with sqlite3.connect(db_path) as conn:
                rows = conn.execute(
                    """
                    SELECT DISTINCT user_id
                    FROM chat_sessions
                    WHERE platform = ?
                      AND group_id IS NULL
                      AND user_id IS NOT NULL
                      AND TRIM(CAST(user_id AS TEXT)) <> ''
                    """,
                    (platform,),
                ).fetchall()
        except Exception as exc:
            self.ctx.logger.warning("[proactive] 自动私聊白名单读取失败: %s", exc)
            return []

        return sorted(
            {
                str(row[0]).strip()
                for row in rows
                if str(row[0]).strip() and str(row[0]).strip() not in excluded
            }
        )

    def _get_allowed_private_users(self) -> List[str]:
        """合并手动白名单和自动发现的私聊用户。"""
        manual = [str(user_id).strip() for user_id in self.config.plugin.allow_private_users if str(user_id).strip()]
        return sorted(set(manual + self._get_auto_allowed_private_users()))

    def _check_whitelist(self, target_type: str, target_id: str) -> Tuple[bool, str]:
        """检查目标是否在白名单中。

        Returns:
            (allowed, reason)
        """
        if target_type == "group":
            allowed = self.config.plugin.allow_groups
            if not allowed:
                return False, "allow_groups 为空，拒绝向任何群主动发言"
            if target_id not in allowed:
                return False, f"群 {target_id} 不在 allow_groups 白名单中"
        elif target_type == "private":
            allowed = self._get_allowed_private_users()
            if not allowed:
                return False, "allow_private_users 为空，拒绝向任何私聊主动发言"
            if target_id not in allowed:
                return False, f"用户 {target_id} 不在 allow_private_users 白名单中"
        else:
            return False, f"未知目标类型: {target_type}"
        return True, "ok"

    def _check_quiet_hours(self) -> Tuple[bool, str]:
        """检查当前是否在静默时间内。

        Returns:
            (is_quiet, reason)
        """
        now = datetime.now()
        start_h, start_m = _parse_time(self.config.plugin.quiet_hours_start)
        end_h, end_m = _parse_time(self.config.plugin.quiet_hours_end)

        if _time_in_range(now.hour, now.minute, start_h, start_m, end_h, end_m):
            return True, (
                f"当前在静默时间 ({self.config.plugin.quiet_hours_start} - "
                f"{self.config.plugin.quiet_hours_end}) 内，不主动发言"
            )
        return False, "ok"

    def _check_daily_limit(self, target_key: str) -> Tuple[bool, str]:
        """检查目标今日是否已达上限。

        Returns:
            (exceeded, reason)
        """
        self._check_and_reset_counters()
        current = self._daily_counters.setdefault("counters", {}).get(target_key, 0)
        max_allowed = self.config.plugin.max_per_day_per_target
        if current >= max_allowed:
            return True, f"目标 {target_key} 今日已发 {current}/{max_allowed} 条，已达上限"
        return False, "ok"

    def _check_cooldown(self, target_key: str) -> Tuple[bool, str]:
        """检查目标是否在冷却期内。

        Returns:
            (in_cooldown, reason)
        """
        last_time = self._daily_counters.setdefault("last_send_times", {}).get(target_key, 0)
        if last_time > 0:
            elapsed = (time.time() - last_time) / 60.0
            cooldown = self.config.plugin.cooldown_minutes
            if elapsed < cooldown:
                return True, f"目标 {target_key} 距上次发言仅 {elapsed:.1f}min，冷却中 ({cooldown}min)"
        return False, "ok"

    def _check_at_all(self, text: str) -> Tuple[bool, str]:
        """检查文本是否包含 @全体成员。

        Returns:
            (contains, reason)
        """
        if _contains_at_all(text):
            return True, "消息包含 @全体成员/@all 等，已拦截"
        return False, "ok"

    def _full_safety_check(self, target_type: str, target_id: str, text: str) -> Tuple[bool, str]:
        """执行全部安全校验。

        Returns:
            (can_send, reason)
        """
        # 1. 白名单
        ok, reason = self._check_whitelist(target_type, target_id)
        if not ok:
            return False, reason

        # 2. 静默时间
        is_quiet, reason = self._check_quiet_hours()
        if is_quiet:
            return False, reason

        # 3. @全体 检查
        has_at, reason = self._check_at_all(text)
        if has_at:
            return False, reason

        # 4. 每日上限
        target_key = _build_target_key(target_type, target_id)
        exceeded, reason = self._check_daily_limit(target_key)
        if exceeded:
            return False, reason

        # 5. 冷却
        in_cd, reason = self._check_cooldown(target_key)
        if in_cd:
            return False, reason

        return True, "ok"

    # ============================================================
    # 记录发送（更新计数器）
    # ============================================================

    def _record_send(self, target_type: str, target_id: str) -> None:
        """记录一次成功发送，更新每日计数器和最后发送时间。"""
        self._check_and_reset_counters()
        target_key = _build_target_key(target_type, target_id)
        self._daily_counters.setdefault("counters", {})[target_key] = (
            self._daily_counters.setdefault("counters", {}).get(target_key, 0) + 1
        )
        self._daily_counters.setdefault("last_send_times", {})[target_key] = time.time()
        self._save_counters()

    # ============================================================
    # 消息发送（核心）
    # ============================================================

    async def _send_message(
        self,
        text: str,
        target_type: str,
        target_id: str,
        *,
        source: str = "unknown",
    ) -> bool:
        """向指定目标发送消息，经过完整安全校验。

        Args:
            text: 消息文本
            target_type: "group" 或 "private"
            target_id: 群号或 QQ 号
            source: 来源标记（用于日志，如 "scheduler"/"initiative"/"test"）

        Returns:
            bool: 实际是否发送（dry_run 时返回 False 但日志仍会记录）
        """
        self.ctx.logger.info(
            "[proactive] SEND_REQUEST source=%s target=%s:%s text_preview=%s",
            source,
            target_type,
            target_id,
            text[:60],
        )

        # 安全检查
        can_send, reason = self._full_safety_check(target_type, target_id, text)
        if not can_send:
            self.ctx.logger.info("[proactive] BLOCKED source=%s target=%s:%s reason=%s", source, target_type, target_id, reason)
            return False

        # dry_run 模式
        if self.config.plugin.dry_run:
            platform = self._get_platform()
            stream_id = _build_stream_id(platform, target_type, target_id)
            self.ctx.logger.info(
                "[proactive] DRY_RUN would_send source=%s target=%s:%s stream=%s text=%s",
                source,
                target_type,
                target_id,
                stream_id[:12],
                text[:120],
            )
            # dry_run 也记录计数器（模拟发送效果）
            self._record_send(target_type, target_id)
            return False

        # 实际发送
        try:
            platform = self._get_platform()
            stream_id = _build_stream_id(platform, target_type, target_id)
            await self.ctx.send.text(text, stream_id)
            self._record_send(target_type, target_id)
            self.ctx.logger.info(
                "[proactive] SENT source=%s target=%s:%s stream=%s text_preview=%s",
                source,
                target_type,
                target_id,
                stream_id[:12],
                text[:60],
            )
            return True
        except Exception as e:
            self.ctx.logger.error(
                "[proactive] SEND_FAILED source=%s target=%s:%s error=%s",
                source,
                target_type,
                target_id,
                e,
            )
            return False

    # ============================================================
    # LLM 生成
    # ============================================================

    async def _generate_text(self, prompt: str) -> Optional[str]:
        """使用 LLM 生成文本，带重试。

        Returns:
            Optional[str]: 生成的文本，失败时返回 None
        """
        llm_cfg = self.config.plugin.llm
        timeout_ms = llm_cfg.timeout_seconds * 1000

        for attempt in range(llm_cfg.retry_times + 1):
            try:
                result = await self.ctx.llm.generate(
                    prompt=prompt,
                    model="replyer",
                    temperature=0.8,
                    max_tokens=100,
                    timeout=timeout_ms,
                )
                if result.get("success") and result.get("response", "").strip():
                    text = result["response"].strip()
                    self.ctx.logger.info("[proactive] LLM_GENERATED length=%d text=%s", len(text), text[:60])
                    return text
                else:
                    error = result.get("error") or result.get("message") or "未知错误"
                    self.ctx.logger.warning("[proactive] LLM生成失败 (尝试 %d/%d): %s", attempt + 1, llm_cfg.retry_times + 1, error)
            except Exception as e:
                self.ctx.logger.warning("[proactive] LLM请求异常 (尝试 %d/%d): %s", attempt + 1, llm_cfg.retry_times + 1, e)

            if attempt < llm_cfg.retry_times:
                await asyncio.sleep(llm_cfg.retry_delay_seconds)

        return None

    async def _get_message_content(self, schedule: ScheduleItem) -> Optional[str]:
        """获取定时消息的内容（固定文本或 LLM 生成）。

        Returns:
            Optional[str]: 消息内容，失败时返回 None
        """
        if schedule.use_llm and schedule.prompt:
            # 如果有 persona，拼接到 prompt 前面
            persona = ""
            try:
                persona = self.ctx.config.get("persona", "")
            except Exception:
                pass
            if persona:
                full_prompt = f"你是{persona}。\n{schedule.prompt}\n只输出一句自然的话，不要加前缀、引号或解释。"
            else:
                full_prompt = f"{schedule.prompt}\n只输出一句自然的话，不要加前缀、引号或解释。"

            return await self._generate_text(full_prompt)

        elif schedule.message:
            return schedule.message

        return None

    async def _get_initiative_text(self, target_type: str, target_id: str) -> Optional[str]:
        """生成主动闲聊文本（带上下文感知）。"""
        cfg = self.config.plugin.initiative_rules

        # 获取 persona
        persona = ""
        if cfg.use_persona:
            try:
                persona = self.ctx.config.get("persona", "")
            except Exception:
                pass

        persona_part = f"你是{persona}。" if persona else ""

        # 尝试获取近期聊天记录
        context_part = ""
        if cfg.context_messages > 0:
            try:
                platform = self._get_platform()
                stream_id = _build_stream_id(platform, target_type, target_id)
                recent = await self._get_recent_messages(stream_id, cfg.context_messages)
                if recent:
                    lines = ["近期聊天记录："]
                    for msg in recent:
                        lines.append(f"{msg.get('sender', '?')}: {msg.get('content', '')}")
                    context_part = "\n".join(lines) + "\n"
            except Exception:
                pass

        prompt = (
            f"{persona_part}\n"
            f"{context_part}"
            "请根据当前对话氛围，自然地发起一个新话题，或者轻轻抛出一个大家可能感兴趣的点。\n"
            "只说一句话，不要加任何前缀、解释或引号。保持自然、口语化，20-50字。"
        )
        return await self._generate_text(prompt)

    async def _get_recent_messages(self, stream_id: str, limit: int = 3) -> List[Dict[str, str]]:
        """从数据库获取最近消息记录。"""
        try:
            from src.common.database.database_model import ChatSession
            from src.common.database import get_db

            with get_db().atomic():
                sessions = (
                    ChatSession.select()
                    .where(ChatSession.session_id == stream_id)
                    .limit(1)
                )
                if not list(sessions):
                    return []
        except ImportError:
            return []
        except Exception as e:
            self.ctx.logger.debug("[proactive] 查询会话记录失败: %s", e)
            return []

        # 尝试从 ChatHistory 获取最近消息
        try:
            from src.common.database.database_model import ChatHistory
            from src.common.database import get_db

            with get_db().atomic():
                histories = (
                    ChatHistory.select()
                    .where(ChatHistory.session_id == stream_id)
                    .order_by(ChatHistory.end_timestamp.desc())
                    .limit(limit)
                )
            messages = []
            for h in reversed(list(histories)):
                # ChatHistory 存的是完整对话 JSON，这里简化处理
                content = getattr(h, "summary", "") or getattr(h, "theme", "")
                if content:
                    messages.append({"sender": "群友", "content": content})
            return messages
        except ImportError:
            return []
        except Exception:
            return []

    # ============================================================
    # 调度器
    # ============================================================

    def _start_schedulers(self) -> None:
        """启动所有调度器任务。"""
        if self._schedule_task is None or self._schedule_task.done():
            self._schedule_task = asyncio.create_task(self._schedule_loop())
            self.ctx.logger.info("[proactive] 定时消息调度器已启动")
        if self._initiative_task is None or self._initiative_task.done():
            if self.config.plugin.initiative_rules.enabled:
                self._initiative_task = asyncio.create_task(self._initiative_loop())
                self.ctx.logger.info("[proactive] 主动闲聊调度器已启动")

    def _stop_schedulers(self) -> None:
        """停止所有调度器任务。"""
        for task_attr, name in [("_schedule_task", "定时消息"), ("_initiative_task", "主动闲聊")]:
            task = getattr(self, task_attr, None)
            if task and not task.done():
                task.cancel()
                self.ctx.logger.info("[proactive] %s调度器已停止", name)

    async def _schedule_loop(self) -> None:
        """定时消息调度循环：每 30 秒检查一次时间表。"""
        self.ctx.logger.info("[proactive] 定时消息调度循环已启动 (%d 条计划)", len(self.config.plugin.schedules))

        while True:
            try:
                if not self.config.plugin.enabled:
                    await asyncio.sleep(60)
                    continue

                # 检查静默时间
                is_quiet, _ = self._check_quiet_hours()
                if is_quiet:
                    await asyncio.sleep(30)
                    continue

                now = datetime.now()
                current_time = now.strftime("%H:%M")
                today = now.strftime("%Y-%m-%d")

                for idx, schedule in enumerate(self.config.plugin.schedules):
                    schedule_time = schedule.time.strip()

                    # 检查是否到了发送时间（匹配小时:分钟）
                    if current_time == schedule_time:
                        # 防止同一分钟重复触发
                        trigger_key = (idx, today, schedule_time)
                        if trigger_key in self._triggered_schedules:
                            continue

                        self._triggered_schedules.add(trigger_key)

                        # 清理旧触发记录（保留今天的）
                        old_keys = {k for k in self._triggered_schedules if k[1] != today}
                        self._triggered_schedules -= old_keys

                        # 随机延迟
                        if self.config.plugin.random_delay.enabled:
                            delay_min = self.config.plugin.random_delay.min_minutes
                            delay_max = self.config.plugin.random_delay.max_minutes
                            if delay_max > delay_min:
                                delay_seconds = random.uniform(delay_min * 60, delay_max * 60)
                                self.ctx.logger.info(
                                    "[proactive] 定时消息 %s 到达，随机延迟 %.0f 秒",
                                    schedule_time,
                                    delay_seconds,
                                )
                                await asyncio.sleep(delay_seconds)

                        # 获取消息内容
                        content = await self._get_message_content(schedule)
                        if not content:
                            self.ctx.logger.warning("[proactive] 定时消息 %s 内容为空，跳过", schedule_time)
                            continue

                        # 发送
                        source = f"scheduler:{schedule_time}"
                        await self._send_message(content, schedule.target_type, schedule.target_id, source=source)

                await asyncio.sleep(30)

            except asyncio.CancelledError:
                self.ctx.logger.info("[proactive] 定时消息调度循环已取消")
                return
            except Exception as e:
                self.ctx.logger.error("[proactive] 定时消息调度异常: %s", e, exc_info=True)
                await asyncio.sleep(30)

    async def _initiative_loop(self) -> None:
        """主动闲聊调度循环：检查白名单群，在合适时机主动发言。"""
        cfg = self.config.plugin.initiative_rules
        self.ctx.logger.info(
            "[proactive] 主动闲聊调度循环已启动 interval=%dmin probability=%.2f",
            cfg.check_interval_minutes,
            cfg.probability,
        )

        while True:
            try:
                if not self.config.plugin.enabled or not cfg.enabled:
                    await asyncio.sleep(60)
                    continue

                # 检查静默时间
                is_quiet, _ = self._check_quiet_hours()
                if is_quiet:
                    await asyncio.sleep(60)
                    continue

                # 对每个白名单群检查是否应该主动发言
                for group_id in self.config.plugin.allow_groups:
                    if random.random() < cfg.probability:
                        # 检查每日上限和冷却
                        target_key = _build_target_key("group", group_id)
                        exceeded, _ = self._check_daily_limit(target_key)
                        in_cd, _ = self._check_cooldown(target_key)

                        if exceeded or in_cd:
                            self.ctx.logger.debug(
                                "[proactive] 主动闲聊跳过 group=%s exceeded=%s cooldown=%s",
                                group_id,
                                exceeded,
                                in_cd,
                            )
                            continue

                        # 随机延迟
                        delay_range = cfg.random_delay_seconds
                        if len(delay_range) >= 2 and delay_range[1] > delay_range[0]:
                            delay = random.uniform(delay_range[0], delay_range[1])
                            self.ctx.logger.info("[proactive] 主动闲聊命中 group=%s，随机延迟 %.0f 秒", group_id, delay)
                            await asyncio.sleep(delay)

                        # 生成内容
                        content = await self._get_initiative_text("group", group_id)
                        if content:
                            await self._send_message(content, "group", group_id, source="initiative")

                await asyncio.sleep(cfg.check_interval_minutes * 60)

            except asyncio.CancelledError:
                self.ctx.logger.info("[proactive] 主动闲聊调度循环已取消")
                return
            except Exception as e:
                self.ctx.logger.error("[proactive] 主动闲聊调度异常: %s", e, exc_info=True)
                await asyncio.sleep(60)

    # ============================================================
    # 命令处理
    # ============================================================

    @Command("proactive", description="主动发言管理命令", pattern=r"^/proactive(\s+(?P<args>.+))?$")
    async def cmd_proactive(
        self,
        stream_id: str = "",
        matched_groups: dict | None = None,
        **kwargs: Any,
    ) -> tuple:
        """处理 /proactive 命令。

        子命令:
          /proactive status     — 查看状态
          /proactive on         — 开启主动发言
          /proactive off        — 关闭主动发言
          /proactive dryrun on  — 开启演练模式
          /proactive dryrun off — 关闭演练模式
          /proactive test group <群号> <文本>   — 测试发群消息
          /proactive test private <QQ号> <文本> — 测试发私聊
        """
        del kwargs  # 未使用

        # 从 matched_groups 获取参数
        args_str = str((matched_groups or {}).get("args", "")).strip()

        self.ctx.logger.info("[proactive] 收到命令: '%s' stream=%s", args_str, stream_id[:12] if stream_id else "?")

        # 解析子命令
        if not args_str or args_str == "status":
            return await self._cmd_status()

        elif args_str == "on":
            return await self._cmd_enable(True)

        elif args_str == "off":
            return await self._cmd_enable(False)

        elif args_str in ("dryrun on", "dry-run on"):
            return await self._cmd_dry_run(True)

        elif args_str in ("dryrun off", "dry-run off"):
            return await self._cmd_dry_run(False)

        # test 命令
        elif args_str.startswith("test "):
            return await self._cmd_test(args_str, stream_id)

        else:
            help_text = (
                "/proactive 命令:\n"
                "  status     — 查看主动发言状态\n"
                "  on         — 开启主动发言\n"
                "  off        — 关闭主动发言\n"
                "  dryrun on  — 开启演练模式\n"
                "  dryrun off — 关闭演练模式\n"
                "  test group <群号> <文本>   — 测试发群消息\n"
                "  test private <QQ号> <文本> — 测试发私聊"
            )
            return True, help_text, 2

    async def _cmd_status(self) -> tuple:
        """/proactive status — 查看状态。"""
        cfg = self.config.plugin

        self._check_and_reset_counters()
        auto_private_users = self._get_auto_allowed_private_users()
        allowed_private_users = self._get_allowed_private_users()

        lines = [
            "📊 主动发言状态",
            f"  总开关: {'✅ 已开启' if cfg.enabled else '❌ 已关闭'}",
            f"  演练模式: {'🔶 DRY_RUN (不真发消息)' if cfg.dry_run else '✅ 真实发送'}",
            f"  静默时间: {cfg.quiet_hours_start} - {cfg.quiet_hours_end}",
            f"  冷却时间: {cfg.cooldown_minutes} 分钟",
            f"  每日上限: 每目标 {cfg.max_per_day_per_target} 条",
            "",
            f"  白名单群: {len(cfg.allow_groups)} 个 — {cfg.allow_groups if cfg.allow_groups else '(空)'}",
            f"  手动白名单私聊: {len(cfg.allow_private_users)} 个 — {cfg.allow_private_users if cfg.allow_private_users else '(空)'}",
            f"  自动同步私聊: {'已启用' if cfg.auto_allow_known_private_users else '已禁用'}，发现 {len(auto_private_users)} 个",
            f"  合并后私聊白名单: {len(allowed_private_users)} 个 — {allowed_private_users if allowed_private_users else '(空)'}",
            f"  定时消息: {len(cfg.schedules)} 条",
            f"  主动闲聊: {'已启用' if cfg.initiative_rules.enabled else '已禁用'}",
            "",
            f"  今日日期: {self._daily_counters.get('date', '?')}",
        ]

        # 今日发送详情
        counters = self._daily_counters.get("counters", {})
        if counters:
            lines.append("  今日已发送:")
            for key, count in sorted(counters.items()):
                lines.append(f"    {key}: {count}/{cfg.max_per_day_per_target}")
        else:
            lines.append("  今日已发送: (无)")

        # 定时消息时间表
        if cfg.schedules:
            lines.append("")
            lines.append("📅 定时消息计划:")
            for s in cfg.schedules:
                mode = "🤖LLM" if s.use_llm else "📝固定"
                target = f"{s.target_type}:{s.target_id}" if s.target_id else "(未配置目标)"
                lines.append(f"  {s.time} {mode} → {target}")

        # 冷却状态
        last_times = self._daily_counters.get("last_send_times", {})
        if last_times:
            lines.append("")
            lines.append("⏱️ 最近发言时间:")
            now = time.time()
            for key, ts in sorted(last_times.items()):
                ago = (now - ts) / 60.0
                cd_remaining = max(0, cfg.cooldown_minutes - ago)
                if cd_remaining > 0:
                    lines.append(f"  {key}: {ago:.1f} 分钟前 (冷却中, 剩余 {cd_remaining:.1f} 分钟)")
                else:
                    lines.append(f"  {key}: {ago:.1f} 分钟前 (已冷却)")

        status_text = "\n".join(lines)
        return True, status_text, 2

    async def _cmd_enable(self, enable: bool) -> tuple:
        """/proactive on | off — 开关主动发言。"""
        label = "开启" if enable else "关闭"
        if enable and not self.config.plugin.allow_groups and not self._get_allowed_private_users():
            return (
                True,
                f"⚠️ 无法{label}：allow_groups 和私聊白名单均为空。\n请先在 config.toml 中配置至少一个白名单目标，或启用 auto_allow_known_private_users。",
                2,
            )

        self.config.plugin.enabled = enable
        if enable:
            self._start_schedulers()
        else:
            self._stop_schedulers()

        self.ctx.logger.info("[proactive] 主动发言已%s", label)
        return True, f"✅ 主动发言已{label}", 2

    async def _cmd_dry_run(self, enable: bool) -> tuple:
        """/proactive dryrun on | off — 开关演练模式。"""
        label = "开启" if enable else "关闭"
        self.config.plugin.dry_run = enable
        extra = ""
        if not enable:
            extra = "\n⚠️ 演练模式已关闭，消息将真实发送！请确保白名单配置正确。"
        self.ctx.logger.info("[proactive] dry_run 已%s", label)
        return True, f"✅ 演练模式已{label}{extra}", 2

    async def _cmd_test(self, args_str: str, stream_id: str) -> tuple:
        """/proactive test group <群号> <文本> 或 /proactive test private <QQ号> <文本>"""
        # 解析 test 命令
        # 格式: test group 123456789 消息文本
        #       test private 987654321 消息文本
        parts = args_str.strip().split(None, 3)  # ["test", "group", "123456789", "消息文本"]
        if len(parts) < 4:
            return True, "❌ 格式错误。用法: /proactive test group <群号> <文本>  或  /proactive test private <QQ号> <文本>", 2

        _, target_type, target_id, text = parts

        if target_type not in ("group", "private"):
            return True, f"❌ 未知目标类型: {target_type}，应为 group 或 private", 2

        if not target_id.isdigit():
            return True, f"❌ 目标 ID 必须为数字: {target_id}", 2

        if not text or not text.strip():
            return True, "❌ 消息文本不能为空", 2

        text = text.strip()

        self.ctx.logger.info(
            "[proactive] TEST 命令 target=%s:%s dry_run=%s text=%s",
            target_type,
            target_id,
            self.config.plugin.dry_run,
            text[:60],
        )

        # 执行安全检查（白名单、静默、@全体、冷却、上限）
        can_send, reason = self._full_safety_check(target_type, target_id, text)
        if not can_send:
            return True, f"❌ 安全检查未通过: {reason}", 2

        success = await self._send_message(text, target_type, target_id, source="test")

        if self.config.plugin.dry_run:
            return True, f"🔶 DRY_RUN: 已通过所有安全检查，日志中已记录模拟发送。\n目标: {target_type}:{target_id}\n内容: {text[:100]}", 2
        elif success:
            return True, f"✅ 消息已发送到 {target_type}:{target_id}", 2
        else:
            return True, f"❌ 消息发送失败，请查看日志获取详情", 2


# ============================================================
# 插件入口
# ============================================================

def create_plugin() -> ProactiveSchedulerPlugin:
    """MaiBot 插件工厂函数。"""
    return ProactiveSchedulerPlugin()
