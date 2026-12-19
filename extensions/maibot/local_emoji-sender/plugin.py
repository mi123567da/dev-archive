"""本地表情包主动发送插件。

功能：
1. 关键词触发：检测到强制关键词时自动发送匹配类别的表情包
2. 概率发送：在非关键词消息上，按配置概率随机发送表情包
3. 冷却/限流：防止刷屏
4. Planner 工具：注册 send_emoji_action 供 MaiBot planner 主动调用
5. 命令：/emoji、/emoji <category>、/emoji reload、/emoji status

通过 chat.receive.after_process hook 监听入站消息，
检测关键词匹配后通过 self.ctx.send.emoji() 发送图片表情包。
"""
from __future__ import annotations

import asyncio
import base64
import hashlib
import logging
import os
import random
import time
from collections import defaultdict
from pathlib import Path
from typing import Any, ClassVar, Dict, List, Optional, Set, Tuple

from maibot_sdk import (
    Command,
    Field,
    HookHandler,
    MaiBotPlugin,
    PluginConfigBase,
    Tool,
)
from maibot_sdk.types import HookMode, ToolParameterInfo, ToolParamType

logger = logging.getLogger("local_emoji_sender")

# 尝试导入数据库模块用于检查封禁状态
try:
    from src.common.database import get_db_session
    from src.common.database.database_model import Images, ImageType
    from sqlmodel import select as sql_select
    _DB_AVAILABLE = True
except ImportError:
    _DB_AVAILABLE = False
    get_db_session = None  # type: ignore[assignment]
    Images = None  # type: ignore[assignment]
    ImageType = None  # type: ignore[assignment]
    sql_select = None  # type: ignore[assignment]
    logger.warning("[EmojiSender] 无法导入数据库模块，封禁检查功能不可用")

# ─── 严肃话题关键词（不在这些上下文里发表情包） ───

SERIOUS_TOPICS = [
    "报错", "bug", "error", "崩溃", "死机", "蓝屏",
    "考试", "成绩", "面试", "毕业", "论文",
    "投资", "股票", "基金", "理财", "亏损", "赔了",
    "生病", "医院", "手术", "住院", "吃药",
    "去世", "死", "过世", "离世", "走了",
    "抑郁", "焦虑", "失眠", "心理医生",
    "怎么办", "急", "help",
]

# ─── 配置模型 ───────────────────────────────────────────────────


class PluginSectionConfig(PluginConfigBase):
    """插件基础配置。"""
    enabled: bool = Field(default=True, description="是否启用插件")
    config_version: str = Field(default="1.0.0", description="配置版本号")


class GeneralSectionConfig(PluginConfigBase):
    """通用设置。"""
    emoji_dir: str = Field(
        default="plugins/data/emojis",
        description="本地表情包目录（相对于项目根目录）",
    )
    allowed_extensions: List[str] = Field(
        default_factory=lambda: ["png", "jpg", "jpeg", "gif", "webp"],
        description="允许的图片扩展名",
    )
    send_as_image: bool = Field(
        default=True,
        description="以图片形式发送表情包",
    )
    fallback_to_text_emoji: bool = Field(
        default=True,
        description="没有图片表情时回退到文字 emoji",
    )


class ProbabilitySectionConfig(PluginConfigBase):
    """概率与频率控制。"""
    enabled: bool = Field(default=True, description="是否启用概率发送")
    base_probability: float = Field(
        default=0.2,
        description="基础发送概率 (0.0 ~ 1.0)",
    )
    cooldown_seconds: int = Field(
        default=60,
        description="同一会话的表情发送冷却时间（秒）",
    )
    max_per_10min: int = Field(
        default=3,
        description="同一会话 10 分钟内最大发送次数",
    )
    force_keywords: List[str] = Field(
        default_factory=lambda: [
            "难绷", "笑死", "乐", "绷不住", "草",
            "急了", "蚌埠住了", "发个表情", "来个表情包",
        ],
        description="强制触发关键词列表",
    )


class EmojiSenderConfig(PluginConfigBase):
    """表情包发送器配置。"""
    plugin: PluginSectionConfig = Field(default_factory=PluginSectionConfig)
    general: GeneralSectionConfig = Field(default_factory=GeneralSectionConfig)
    probability: ProbabilitySectionConfig = Field(
        default_factory=ProbabilitySectionConfig
    )


# ─── 关键词 → 分类映射 ───────────────────────────────────────────

DEFAULT_KEYWORD_CATEGORY_MAP: Dict[str, str] = {
    # laugh 类
    "难绷": "laugh",
    "笑死": "laugh",
    "绷不住": "laugh",
    "草": "laugh",
    "乐": "laugh",
    "蚌埠住了": "laugh",
    "哈哈": "laugh",
    "笑": "laugh",
    # happy 类
    "好耶": "happy",
    "开心": "happy",
    "高兴": "happy",
    # confused 类
    "？": "confused",
    "什么情况": "confused",
    "疑惑": "confused",
    "啊这": "awkward",
    "尴尬": "awkward",
    # angry 类
    "急了": "angry",
    "生气": "angry",
    # comfort 类
    "抱抱": "comfort",
    "没事": "comfort",
    "安慰": "comfort",
}

# 文字 emoji 回退
TEXT_EMOJI_FALLBACK: Dict[str, List[str]] = {
    "happy": ["(≧▽≦)", "(*^▽^*)", "٩(◕‿◕)۶", "ヽ(・∀・)ﾉ"],
    "laugh": ["(笑)", "www", "2333", "hhhh"],
    "awkward": ["(´・ω・`)", "呃...", "啊这..."],
    "confused": ["(⊙_⊙)", "？", "嗯？"],
    "comfort": ["(´･ω･`)", "拍拍", "抱抱"],
    "angry": ["(╬ Ò﹏Ó)", "哼！", ">_<"],
}


# ─── 插件主类 ───────────────────────────────────────────────────


class LocalEmojiSenderPlugin(MaiBotPlugin):
    """本地表情包主动发送插件。"""

    config_model: ClassVar[type[PluginConfigBase] | None] = EmojiSenderConfig

    def __init__(self) -> None:
        super().__init__()
        # 表情包索引: category -> [file_path]
        self._emoji_index: Dict[str, List[Path]] = {}
        # 会话冷却: stream_id -> last_send_time
        self._cooldowns: Dict[str, float] = {}
        # 10分钟窗口计数: stream_id -> [(timestamp, category)]
        self._send_history: Dict[str, List[Tuple[float, str]]] = defaultdict(list)
        # 插件目录
        self._plugin_dir: Path = Path(__file__).parent
        # 表情包根目录（相对于项目根目录）
        self._emoji_root: Optional[Path] = None
        # 上次重载时间
        self._last_reload: float = 0.0

    # ─── 生命周期 ────────────────────────────────────────────

    # ─── 封禁检查 ────────────────────────────────────────────

    @staticmethod
    def _compute_file_hash(file_path: Path) -> Optional[str]:
        """计算图片文件的 SHA-256 哈希值。"""
        try:
            file_bytes = file_path.read_bytes()
            return hashlib.sha256(file_bytes).hexdigest()
        except Exception as exc:
            logger.warning(f"[EmojiSender] 计算文件哈希失败: {file_path}, {exc}")
            return None

    @staticmethod
    def _is_emoji_banned_in_db(file_path: Path) -> bool:
        """检查文件是否在数据库中被标记为封禁（is_banned=True）。

        计算文件的 SHA-256 哈希后查询数据库，
        若数据库中该 hash 对应的记录 is_banned=True 则返回 True。
        数据库不可用或查询失败时返回 False（放行，不阻塞）。
        """
        if not _DB_AVAILABLE:
            return False

        file_hash = LocalEmojiSenderPlugin._compute_file_hash(file_path)
        if not file_hash:
            return False

        try:
            with get_db_session() as session:  # type: ignore[has-type]
                stmt = sql_select(Images).filter_by(  # type: ignore[has-type]
                    image_hash=file_hash,
                    image_type=ImageType.EMOJI,  # type: ignore[has-type]
                ).limit(1)
                record = session.exec(stmt).first()
                if record is not None and getattr(record, "is_banned", False):
                    logger.info(
                        f"[EmojiSender] 跳过封禁表情包: {file_path.name} "
                        f"(hash={file_hash[:12]}..., DB id={record.id})"
                    )
                    return True
        except Exception as exc:
            logger.warning(f"[EmojiSender] 查询封禁状态失败: {file_path.name}, {exc}")

        return False

    def _filter_banned_files(self, file_list: List[Path]) -> List[Path]:
        """从文件列表中移除在数据库中被标记为封禁的文件。

        对每个文件计算哈希并查询数据库，封禁的文件会被跳过。
        此方法不会修改磁盘上的文件。
        """
        if not _DB_AVAILABLE or not file_list:
            return list(file_list)

        allowed: List[Path] = []
        banned_count = 0
        for file_path in file_list:
            if self._is_emoji_banned_in_db(file_path):
                banned_count += 1
            else:
                allowed.append(file_path)

        if banned_count > 0:
            logger.info(
                f"[EmojiSender] 封禁过滤: 跳过 {banned_count} 个文件，"
                f"保留 {len(allowed)} 个文件"
            )
        return allowed

    # ─── 生命周期 ────────────────────────────────────────────

    async def on_load(self) -> None:
        """插件加载时扫描表情包目录。"""
        await self._resolve_emoji_root()
        self._scan_emoji_dirs()
        logger.info(
            f"[EmojiSender] 插件已加载，发现 {sum(len(v) for v in self._emoji_index.values())} 个表情包，"
            f"分类: {list(self._emoji_index.keys())}"
        )

    async def on_unload(self) -> None:
        """插件卸载。"""
        self._emoji_index.clear()
        self._cooldowns.clear()
        self._send_history.clear()
        logger.info("[EmojiSender] 插件已卸载")

    async def on_config_update(
        self, scope: str, config_data: dict[str, Any], version: str
    ) -> None:
        """配置热更新。"""
        if scope == "self":
            self.set_plugin_config(config_data)
            logger.info("[EmojiSender] 配置已热更新")
            await self._resolve_emoji_root()
            self._scan_emoji_dirs()

    # ─── 目录管理 ────────────────────────────────────────────

    async def _resolve_emoji_root(self) -> None:
        """解析表情包根目录。"""
        emoji_dir = self.config.general.emoji_dir
        # 尝试从 ctx 获取项目根目录
        project_root = None
        try:
            project_root_str = await self.ctx.config.get("project_root", "")
            if project_root_str:
                project_root = Path(project_root_str)
        except Exception:
            pass

        if project_root is None:
            # 回退：从插件目录向上推断
            project_root = self._plugin_dir.parent.parent

        candidate = project_root / emoji_dir
        if candidate.exists():
            self._emoji_root = candidate.resolve()
        else:
            # 尝试相对于插件目录
            candidate2 = self._plugin_dir.parent / emoji_dir
            if candidate2.exists():
                self._emoji_root = candidate2.resolve()
            else:
                self._emoji_root = candidate.resolve()  # 保留路径用于日志
                logger.warning(
                    f"[EmojiSender] 表情包目录不存在: {self._emoji_root}，"
                    f"请创建目录并放入表情包图片"
                )

    def _scan_emoji_dirs(self) -> None:
        """扫描表情包目录，构建分类索引。"""
        self._emoji_index.clear()
        if self._emoji_root is None or not self._emoji_root.exists():
            logger.warning(
                f"[EmojiSender] 表情包目录不存在，跳过扫描: {self._emoji_root}"
            )
            return

        allowed = set(
            ext.lower().lstrip(".") for ext in self.config.general.allowed_extensions
        )

        total = 0
        for entry in sorted(self._emoji_root.iterdir()):
            if not entry.is_dir():
                continue
            category = entry.name.lower()
            images: List[Path] = []
            for img in sorted(entry.iterdir()):
                if not img.is_file():
                    continue
                ext = img.suffix.lower().lstrip(".")
                if ext in allowed:
                    images.append(img)
            if images:
                # 过滤封禁的表情包
                filtered_images = self._filter_banned_files(images)
                if filtered_images:
                    self._emoji_index[category] = filtered_images
                    total += len(filtered_images)
                    logger.info(
                        f"[EmojiSender] 分类 '{category}': {len(filtered_images)} 个表情包"
                    )
                else:
                    logger.debug(f"[EmojiSender] 分类 '{category}' 过滤后为空，跳过")
            else:
                logger.debug(f"[EmojiSender] 分类 '{category}' 为空，跳过")

        if total == 0:
            logger.warning(
                f"[EmojiSender] 未发现任何表情包图片！请将图片放入: {self._emoji_root}"
            )
        else:
            logger.info(f"[EmojiSender] 共扫描到 {total} 个表情包，{len(self._emoji_index)} 个分类")

        self._last_reload = time.time()

    # ─── 表情包选择 ──────────────────────────────────────────

    def _pick_emoji(self, category: Optional[str] = None) -> Optional[Path]:
        """从指定分类随机选择一个表情包文件路径。

        Args:
            category: 目标分类名称，None 则从所有分类中随机选。

        Returns:
            Optional[Path]: 图片文件路径，没有可用表情包时返回 None。
        """
        if not self._emoji_index:
            return None

        if category:
            cat_lower = category.lower()
            candidates = self._emoji_index.get(cat_lower)
            if not candidates:
                # 模糊匹配
                for cat_name, images in self._emoji_index.items():
                    if cat_lower in cat_name or cat_name in cat_lower:
                        candidates = images
                        break
            if not candidates:
                logger.debug(
                    f"[EmojiSender] 分类 '{category}' 没有可用表情包，从全部中随机选择"
                )
                all_images = []
                for images in self._emoji_index.values():
                    all_images.extend(images)
                candidates = all_images
        else:
            all_images = []
            for images in self._emoji_index.values():
                all_images.extend(images)
            candidates = all_images

        if not candidates:
            return None
        return random.choice(candidates)

    def _categorize_by_keyword(self, text: str) -> Optional[str]:
        """根据文本中的关键词判断应该使用哪个表情分类。

        Args:
            text: 用户消息文本。

        Returns:
            Optional[str]: 匹配的分类名，未命中返回 None。
        """
        text_lower = text.lower()
        for keyword, category in DEFAULT_KEYWORD_CATEGORY_MAP.items():
            if keyword.lower() in text_lower:
                return category
        return None

    # ─── 冷却与限流 ──────────────────────────────────────────

    def _check_rate_limit(self, stream_id: str) -> Tuple[bool, str]:
        """检查会话是否允许发送表情包。

        Returns:
            Tuple[bool, str]: (是否允许, 原因描述)。
        """
        now = time.time()
        cooldown = self.config.probability.cooldown_seconds
        max_count = self.config.probability.max_per_10min
        window = 600  # 10 分钟

        # 冷却检查
        last_send = self._cooldowns.get(stream_id, 0)
        if now - last_send < cooldown:
            remaining = int(cooldown - (now - last_send))
            return False, f"冷却中，剩余 {remaining}s"

        # 10分钟窗口检查
        history = self._send_history.get(stream_id, [])
        # 清理过期记录
        history = [(ts, cat) for ts, cat in history if now - ts < window]
        self._send_history[stream_id] = history

        if len(history) >= max_count:
            return False, f"10 分钟内已发送 {len(history)} 次，达到上限 {max_count}"

        return True, "ok"

    def _record_send(self, stream_id: str, category: str) -> None:
        """记录一次成功发送。"""
        now = time.time()
        self._cooldowns[stream_id] = now
        self._send_history[stream_id].append((now, category))

    # ─── 严肃话题检测 ────────────────────────────────────────

    def _is_serious_context(self, text: str) -> bool:
        """检测文本是否包含严肃/敏感话题。"""
        text_lower = text.lower()
        for topic in SERIOUS_TOPICS:
            if topic in text_lower:
                return True
        return False

    # ─── 发送 ────────────────────────────────────────────────

    async def _send_emoji_file(
        self,
        stream_id: str,
        category: Optional[str] = None,
    ) -> Tuple[bool, str]:
        """选择并发送一个表情包。

        Args:
            stream_id: 目标会话 ID。
            category: 指定分类，None 表示自动选择。

        Returns:
            Tuple[bool, str]: (成功与否, 描述信息)。
        """
        # 1. 限流检查
        allowed, reason = self._check_rate_limit(stream_id)
        if not allowed:
            logger.debug(f"[EmojiSender] 限流阻止发送: {reason}")
            return False, reason

        # 2. 选择表情包文件
        image_path = self._pick_emoji(category)
        if image_path is None:
            # 回退到文字 emoji
            if self.config.general.fallback_to_text_emoji:
                cat_key = category or "happy"
                fallbacks = TEXT_EMOJI_FALLBACK.get(cat_key, TEXT_EMOJI_FALLBACK["happy"])
                fallback_text = random.choice(fallbacks)
                try:
                    await self.ctx.send.text(fallback_text, stream_id)
                    self._record_send(stream_id, cat_key)
                    return True, f"文字回退: {fallback_text}"
                except Exception as exc:
                    return False, f"文字回退发送失败: {exc}"
            return False, "没有可用表情包且文字回退已禁用"

        # 2.5 最终兜底封禁检查（防止扫描后到发送前之间被标记为封禁）
        if self._is_emoji_banned_in_db(image_path):
            logger.info(f"[EmojiSender] 发送前封禁检查拦截: {image_path.name}")
            # 从索引中移除
            for cat, files in self._emoji_index.items():
                if image_path in files:
                    files.remove(image_path)
                    break
            # 回退到文字 emoji
            if self.config.general.fallback_to_text_emoji:
                cat_key = category or "happy"
                fallbacks = TEXT_EMOJI_FALLBACK.get(cat_key, TEXT_EMOJI_FALLBACK["happy"])
                fallback_text = random.choice(fallbacks)
                try:
                    await self.ctx.send.text(fallback_text, stream_id)
                    self._record_send(stream_id, cat_key)
                    return True, f"文字回退: {fallback_text}"
                except Exception as exc:
                    return False, f"文字回退发送失败: {exc}"
            return False, "表情包已被封禁且文字回退已禁用"

        # 3. 读取文件并转 base64
        try:
            image_bytes = image_path.read_bytes()
            image_base64 = base64.b64encode(image_bytes).decode("utf-8")
        except Exception as exc:
            logger.error(f"[EmojiSender] 读取表情包文件失败: {image_path}, {exc}")
            return False, f"读取文件失败: {exc}"

        # 4. 发送
        try:
            send_result = await self.ctx.send.emoji(image_base64, stream_id)
            if send_result:
                actual_category = category or image_path.parent.name
                self._record_send(stream_id, actual_category)
                logger.info(
                    f"[EmojiSender] 表情包发送成功: {image_path.name} "
                    f"分类={actual_category} stream={stream_id[:12]}..."
                )
                return True, f"已发送: {image_path.name}"
            else:
                logger.warning(
                    f"[EmojiSender] ctx.send.emoji 返回 False: {image_path.name}"
                )
                return False, "发送接口返回失败"
        except Exception as exc:
            logger.error(f"[EmojiSender] 发送表情包异常: {exc}")
            return False, f"发送异常: {exc}"

    # ─── Hook: 关键词检测 ────────────────────────────────────

    @HookHandler(
        "chat.receive.after_process",
        mode=HookMode.BLOCKING,
    )
    async def on_message_received(self, **kwargs: Any) -> dict[str, Any]:
        """监听入站消息，检测关键词并触发表情包发送。

        在 BLOCKING 模式下执行，但内部使用异步发送不阻塞主链。
        """
        if not self.config.plugin.enabled:
            return {"modified_kwargs": kwargs}

        message = kwargs.get("message")
        if not isinstance(message, dict):
            return {"modified_kwargs": kwargs}

        # 提取消息文本和 stream_id
        stream_id = str(
            message.get("stream_id")
            or message.get("session_id")
            or ""
        )
        if not stream_id:
            return {"modified_kwargs": kwargs}

        # 获取消息文本
        text = ""
        processed_text = message.get("processed_plain_text", "")
        plain_text = message.get("plain_text", "")
        content = message.get("content", "")
        text = str(processed_text or plain_text or content or "").strip()
        if not text:
            # 尝试从 message_info 中提取
            msg_info = message.get("message_info", {})
            if isinstance(msg_info, dict):
                text = str(
                    msg_info.get("processed_plain_text")
                    or msg_info.get("plain_text")
                    or msg_info.get("content")
                    or ""
                ).strip()
        if not text:
            return {"modified_kwargs": kwargs}

        # 严肃话题检查
        if self._is_serious_context(text):
            logger.debug(f"[EmojiSender] 检测到严肃话题，跳过表情包发送")
            return {"modified_kwargs": kwargs}

        should_send = False
        category: Optional[str] = None
        reason = ""

        # 强制关键词检查
        for keyword in self.config.probability.force_keywords:
            if keyword in text:
                should_send = True
                category = self._categorize_by_keyword(text)
                reason = f"命中关键词: '{keyword}'"
                break

        # 概率发送（非关键词消息）
        if (
            not should_send
            and self.config.probability.enabled
            and random.random() < self.config.probability.base_probability
        ):
            should_send = True
            category = self._categorize_by_keyword(text) or random.choice(
                list(self._emoji_index.keys())
            ) if self._emoji_index else None
            reason = f"概率触发 (p={self.config.probability.base_probability})"

        if should_send:
            logger.info(
                f"[EmojiSender] 触发发送: {reason}, "
                f"分类={category or 'auto'}, text={text[:50]}..."
            )
            # 异步发送，不阻塞主链
            asyncio.create_task(
                self._send_emoji_file(stream_id, category)
            )

        return {"modified_kwargs": kwargs}

    # ─── Tool: 供 planner 主动调用 ────────────────────────────

    @Tool(
        name="send_emoji_action",
        description=(
            "发送一个本地图片表情包。"
            "根据当前对话情绪选择合适的表情包发送。"
            "可在以下情况使用："
            "1. 用户发了搞笑/有趣的内容，发送 laugh 类表情包回应"
            "2. 用户表达高兴/开心，发送 happy 类表情包"
            "3. 气氛尴尬或冷场时，发送表情包活跃气氛"
            "4. 用户表达疑惑时，发送 confused 类表情包"
            "注意：严肃话题（报错、健康、投资等）不要发送表情包。"
        ),
        parameters=[
            ToolParameterInfo(
                name="category",
                param_type=ToolParamType.STRING,
                description=(
                    "表情包分类。可选值: laugh(搞笑/笑死), happy(开心/高兴), "
                    "awkward(尴尬), confused(疑惑), comfort(安慰), angry(生气)。"
                    "留空则自动根据上下文选择。"
                ),
                required=False,
            ),
            ToolParameterInfo(
                name="reason",
                param_type=ToolParamType.STRING,
                description="发送表情包的原因，如'用户说了个笑话'、'气氛有点尴尬'。",
                required=False,
            ),
        ],
        core_tool=True,
    )
    async def handle_send_emoji(
        self,
        stream_id: str = "",
        category: str = "",
        reason: str = "",
        **kwargs: Any,
    ) -> dict[str, Any]:
        """处理 planner 的表情包发送请求。

        Args:
            stream_id: 会话 ID。
            category: 指定分类。
            reason: 发送原因。

        Returns:
            dict: 发送结果。
        """
        del kwargs

        if not stream_id:
            return {"success": False, "error": "缺少 stream_id"}

        if not self._emoji_index:
            return {
                "success": False,
                "error": "表情包目录为空，请先将表情包放入对应分类目录",
            }

        cat = category.strip() if category else None
        if reason:
            logger.info(
                f"[EmojiSender] Planner 请求发送表情包: "
                f"category={cat or 'auto'}, reason={reason}"
            )

        success, msg = await self._send_emoji_file(stream_id, cat)
        return {
            "success": success,
            "message": msg,
            "category": cat or "auto",
        }

    # ─── 命令 ────────────────────────────────────────────────

    @Command(
        "emoji",
        description="表情包管理命令。用法: /emoji [category|reload|status]",
        pattern=r"^/emoji(?:\s+(.+))?$",
    )
    async def cmd_emoji(
        self,
        stream_id: str = "",
        matched_groups: Optional[Dict[str, str]] = None,
        **kwargs: Any,
    ) -> tuple[bool, str, int]:
        """表情包命令处理。

        /emoji          - 随机发送一个表情包
        /emoji laugh    - 发送指定分类的表情包
        /emoji reload   - 重新扫描表情包目录
        /emoji status   - 查看表情包状态
        """
        del kwargs

        if not stream_id:
            return False, "无法获取当前会话 ID", 2

        subcommand = ""
        if matched_groups:
            subcommand = (matched_groups.get("1") or "").strip().lower()

        if not subcommand:
            # 随机发送
            success, msg = await self._send_emoji_file(stream_id)
            return success, msg, 1 if success else 2

        if subcommand == "reload":
            await self._resolve_emoji_root()
            self._scan_emoji_dirs()
            total = sum(len(v) for v in self._emoji_index.values())
            cats = list(self._emoji_index.keys())
            return (
                True,
                f"表情包已重新加载。共 {total} 个表情包，{len(cats)} 个分类: {', '.join(cats) if cats else '无'}",
                1,
            )

        if subcommand == "status":
            if not self._emoji_index:
                return True, "表情包目录为空或不存在。请将图片放入 plugins/data/emojis/<分类>/ 目录", 1

            lines = [f"表情包根目录: {self._emoji_root}"]
            lines.append(f"分类数量: {len(self._emoji_index)}")
            total = 0
            for cat, images in sorted(self._emoji_index.items()):
                count = len(images)
                total += count
                sample = images[0].name if images else ""
                lines.append(f"  {cat}: {count} 个 (示例: {sample})")
            lines.append(f"总计: {total} 个表情包")
            lines.append(f"允许的扩展名: {', '.join(self.config.general.allowed_extensions)}")
            lines.append(f"概率发送: {'启用' if self.config.probability.enabled else '禁用'}")
            lines.append(f"基础概率: {self.config.probability.base_probability}")
            lines.append(f"冷却时间: {self.config.probability.cooldown_seconds}s")
            lines.append(f"强制关键词: {', '.join(self.config.probability.force_keywords)}")

            # 会话状态
            if stream_id:
                now = time.time()
                last_send = self._cooldowns.get(stream_id, 0)
                cooldown_remaining = max(0, int(self.config.probability.cooldown_seconds - (now - last_send)))
                recent = len([
                    ts for ts, _ in self._send_history.get(stream_id, [])
                    if now - ts < 600
                ])
                lines.append(f"当前会话冷却剩余: {cooldown_remaining}s")
                lines.append(f"当前会话 10min 内已发: {recent} 次")

            return True, "\n".join(lines), 1

        # 指定分类发送
        available_cats = list(self._emoji_index.keys())
        if subcommand not in self._emoji_index:
            # 模糊匹配
            matched = None
            for cat in available_cats:
                if subcommand in cat or cat in subcommand:
                    matched = cat
                    break
            if matched:
                subcommand = matched
            else:
                return (
                    False,
                    f"未找到分类 '{subcommand}'。可用分类: {', '.join(available_cats) if available_cats else '无'}",
                    2,
                )

        success, msg = await self._send_emoji_file(stream_id, subcommand)
        return success, msg, 1 if success else 2


def create_plugin() -> LocalEmojiSenderPlugin:
    """插件工厂函数。"""
    return LocalEmojiSenderPlugin()
