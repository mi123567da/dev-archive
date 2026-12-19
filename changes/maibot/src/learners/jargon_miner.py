"""
黑话挖掘器（JargonMiner）

黑话系统的核心模块，负责：
1. 从表达学习器中接收候选黑话，去重后写入数据库
2. 在 count 达到阈值（4/8/25/100）时触发 LLM 含义推断
3. 通过两步推断+比较的三段式流程判定黑话含义
4. 维护 LRU 缓存，加速后续匹配

黑话完整生命周期：
  聊天消息 → ExpressionLearner 提取候选 → JargonMiner 持久化
  → count 累计 → 阈值触发 → infer_meaning() 三步推断
  → 判定 is_jargon + meaning → 运行时 query_jargon 工具查询

阈值说明：
  - count=4:  首次推断（上下文推断 + 纯文本推断 → 比较差异）
  - count=8:  二次推断（积累更多上下文后重新判定）
  - count=25: 三次推断（此时会随机采样一半上下文、引入上次含义作为参考）
  - count=100: 最终推断（之后标记 is_complete=True，不再推断）
"""

from collections import OrderedDict
from datetime import datetime
from typing import Any, Callable, Dict, List, Optional, Set, Tuple, TypedDict

from json_repair import repair_json
from sqlmodel import col, select

import asyncio
import json
import re

from src.common.data_models.jargon_data_model import MaiJargon
from src.common.data_models.llm_service_data_models import LLMGenerationOptions
from src.common.database.database import get_db_session
from src.common.database.database_model import Jargon, JargonCreatedBy, Messages
from src.common.logger import get_logger
from src.common.utils.utils_config import JargonConfigUtils
from src.config.config import global_config
from src.llm_models.payload_content.message import MessageBuilder, RoleType
from src.maisaka.display.prompt_cli_renderer import PromptCLIVisualizer
from src.plugin_runtime.hook_schema_utils import build_object_schema
from src.plugin_runtime.host.hook_spec_registry import HookSpec, HookSpecRegistry
from src.prompt.prompt_manager import prompt_manager
from src.services.llm_service import LLMServiceClient

from .expression_utils import is_single_char_jargon

logger = get_logger("jargon")

# 黑话推断专用 LLM 客户端，使用 learner 任务组的 jargon.inference 请求类型
llm_inference = LLMServiceClient(task_name="learner", request_type="jargon.inference")

# ========== 黑话推断阈值常量 ==========
# 当黑话出现次数达到这些阈值时，触发含义推断
JARGON_INFERENCE_THRESHOLDS = [4, 8, 25, 100]
EMOJI_ONLY_MESSAGE_PATTERN = re.compile(r"^(?:\s*\[表情包(?:\d+)?(?:[:：][^\]]*)?\]\s*)+$")


class JargonEvidenceMessageRef(TypedDict):
    platform: str
    message_id: str


JargonEvidenceMessageGroup = List[JargonEvidenceMessageRef]


class JargonEntry(TypedDict):
    """黑话条目结构：content=黑话文本, raw_content=出现该词的原始上下文集合"""
    content: str
    raw_content: Set[str]
    evidence_messages: List[JargonEvidenceMessageGroup]


class JargonMeaningEntry(TypedDict):
    """黑话含义条目：content=黑话文本, meaning=推断出的含义"""
    content: str
    meaning: str


def register_jargon_hook_specs(registry: HookSpecRegistry) -> List[HookSpec]:
    """注册黑话系统的 4 个内置 Hook 规格，供插件系统扩展。

    注册的 Hook：
        1. jargon.query.before_search  — 黑话查询前触发，可改写词条/参数或中止
        2. jargon.query.after_search   — 黑话查询后触发，可改写结果或中止
        3. jargon.extract.before_persist — 黑话写入数据库前触发，可过滤/改写条目
        4. jargon.inference.before_finalize — 含义推断完成后、写回数据库前触发

    Args:
        registry: 目标 Hook 规格注册中心。

    Returns:
        List[HookSpec]: 实际注册的 Hook 规格列表。
    """

    return registry.register_hook_specs(
        [
            HookSpec(
                name="jargon.extract.before_persist",
                description="黑话条目准备写入数据库前触发，可改写去重后的条目列表或跳过本次持久化。",
                parameters_schema=build_object_schema(
                    {
                        "session_id": {"type": "string", "description": "当前会话 ID。"},
                        "session_name": {"type": "string", "description": "当前会话展示名称。"},
                        "entries": {
                            "type": "array",
                            "items": {"type": "object"},
                            "description": "即将持久化的黑话条目列表。",
                        },
                    },
                    required=["session_id", "session_name", "entries"],
                ),
                default_timeout_ms=5000,
                allow_abort=True,
                allow_kwargs_mutation=True,
            ),
            HookSpec(
                name="jargon.inference.before_finalize",
                description="黑话含义推断完成、写回数据库前触发，可改写最终判定与含义结果。",
                parameters_schema=build_object_schema(
                    {
                        "session_id": {"type": "string", "description": "当前会话 ID。"},
                        "session_name": {"type": "string", "description": "当前会话展示名称。"},
                        "content": {"type": "string", "description": "当前黑话词条。"},
                        "count": {"type": "integer", "description": "当前词条累计命中次数。"},
                        "raw_content_list": {
                            "type": "array",
                            "items": {"type": "string"},
                            "description": "用于推断的原始上下文片段列表。",
                        },
                        "comparison_result": {"type": "object", "description": "比较阶段输出结果。"},
                        "is_jargon": {"type": "boolean", "description": "当前推断是否判定为黑话。"},
                        "meaning": {"type": "string", "description": "当前推断出的黑话含义。"},
                        "is_complete": {"type": "boolean", "description": "当前是否已完成全部推断流程。"},
                        "last_inference_count": {"type": "integer", "description": "本次推断完成后应写回的 last_inference_count。"},
                    },
                    required=[
                        "session_id",
                        "session_name",
                        "content",
                        "count",
                        "raw_content_list",
                        "comparison_result",
                        "is_jargon",
                        "meaning",
                        "is_complete",
                        "last_inference_count",
                    ],
                ),
                default_timeout_ms=5000,
                allow_abort=True,
                allow_kwargs_mutation=True,
            ),
        ]
    )


class JargonMiner:
    """黑话挖掘器 — 黑话系统的核心引擎。

    职责：
        1. 接收 ExpressionLearner 提取的黑话候选条目
        2. 去重合并后写入数据库（或更新已有记录）
        3. 管理 LRU 缓存（最近 50 条），供 ExpressionLearner 快速匹配
        4. 在 count 达到阈值时触发 LLM 三段式含义推断

    三段式推断流程（infer_meaning）：
        步骤1 上下文推断 — 基于 raw_content（出现该词时的对话上下文）推断含义
        步骤2 纯文本推断 — 仅基于 content（词本身）推断含义
        步骤3 比较判定   — LLM 比较两个推断结果：
            - 相似（is_similar=True）→ 说明是普通词汇（is_jargon=False）
            - 有差异（is_similar=False）→ 说明是黑话（is_jargon=True），取步骤1的含义

    每个聊天流（session）应持有独立的 JargonMiner 实例，
    缓存和 extraction_lock 都与具体聊天流绑定。
    """

    def __init__(self, session_id: str, session_name: str) -> None:
        """初始化黑话学习器。

        Args:
            session_id: 当前会话 ID。
            session_name: 当前会话展示名称（用于日志输出）。
        """

        self.session_id = session_id
        self.session_name = session_name

        # ========== 缓存相关 ==========
        # LRU 缓存：记录最近出现过的黑话（OrderedDict 维护插入顺序）
        # 用途：ExpressionLearner 在提取候选时会先检查缓存，如果消息中包含已
        # 知的缓存黑话，直接将其加入候选列表，避免 LLM 遗漏
        self.cache_limit = 50
        self.cache: OrderedDict[str, None] = OrderedDict()

        # ========== 并发控制 ==========
        # 黑话提取锁：同一聊天流同一时间只允许一个提取任务执行
        # 防止并发写入导致数据竞争或重复记录
        self._extraction_lock = asyncio.Lock()

    @staticmethod
    def _get_runtime_manager() -> Any:
        """获取插件运行时管理器。

        Returns:
            Any: 插件运行时管理器单例。
        """

        from src.plugin_runtime.integration import get_plugin_runtime_manager

        return get_plugin_runtime_manager()

    @staticmethod
    def _coerce_int(value: Any, default: int) -> int:
        """将任意值安全转换为整数。

        Args:
            value: 待转换的值。
            default: 转换失败时使用的默认值。

        Returns:
            int: 转换后的整数结果。
        """

        try:
            return int(value)
        except (TypeError, ValueError):
            return default

    @staticmethod
    def _serialize_jargon_entries(entries: List[JargonEntry]) -> List[Dict[str, object]]:
        """将黑话条目列表序列化为 Hook 可传输结构。

        Args:
            entries: 原始黑话条目列表。

        Returns:
            List[Dict[str, object]]: 序列化后的条目列表。
        """

        return [
            {
                "content": str(entry["content"]).strip(),
                "raw_content": sorted(str(item).strip() for item in entry["raw_content"] if str(item).strip()),
                "evidence_messages": entry["evidence_messages"],
            }
            for entry in entries
            if str(entry["content"]).strip()
        ]

    @classmethod
    def _deserialize_jargon_entries(cls, raw_entries: Any) -> List[JargonEntry]:
        """从 Hook 载荷恢复黑话条目列表。

        Args:
            raw_entries: Hook 返回的条目数据。

        Returns:
            List[JargonEntry]: 恢复后的黑话条目列表。
        """

        if not isinstance(raw_entries, list):
            return []

        normalized_entries: List[JargonEntry] = []
        for raw_entry in raw_entries:
            if not isinstance(raw_entry, dict):
                continue
            content = str(raw_entry.get("content") or "").strip()
            if not content:
                continue
            raw_content_values = raw_entry.get("raw_content")
            raw_content: Set[str] = set()
            if isinstance(raw_content_values, list):
                raw_content = {str(item).strip() for item in raw_content_values if str(item).strip()}
            evidence_messages = cls._normalize_evidence_message_groups(raw_entry.get("evidence_messages"))
            normalized_entries.append(
                {"content": content, "raw_content": raw_content, "evidence_messages": evidence_messages}
            )
        return normalized_entries

    @staticmethod
    def _normalize_evidence_message_groups(raw_groups: Any) -> List[JargonEvidenceMessageGroup]:
        """规范化黑话证据消息引用。"""

        if not isinstance(raw_groups, list):
            return []

        normalized_groups: List[JargonEvidenceMessageGroup] = []
        seen_groups: Set[Tuple[Tuple[str, str], ...]] = set()
        for raw_group in raw_groups:
            if not isinstance(raw_group, list):
                continue
            group: JargonEvidenceMessageGroup = []
            seen_refs: Set[Tuple[str, str]] = set()
            for raw_ref in raw_group:
                if not isinstance(raw_ref, dict):
                    continue
                platform = str(raw_ref.get("platform") or "").strip()
                message_id = str(raw_ref.get("message_id") or "").strip()
                if not platform or not message_id:
                    continue
                ref_key = (platform, message_id)
                if ref_key in seen_refs:
                    continue
                seen_refs.add(ref_key)
                group.append({"platform": platform, "message_id": message_id})
            if not group:
                continue
            group_key = tuple((ref["platform"], ref["message_id"]) for ref in group)
            if group_key in seen_groups:
                continue
            seen_groups.add(group_key)
            normalized_groups.append(group)
        return normalized_groups

    def get_cached_jargons(self) -> List[str]:
        """获取缓存中的所有黑话列表"""
        return list(self.cache.keys())

    @staticmethod
    def _is_emoji_only_message(message: Messages) -> bool:
        """判断证据消息是否为单独表情包，避免送入含义推断上下文。"""

        if message.is_emoji:
            return True

        text = (message.processed_plain_text or "").strip()
        return bool(text and EMOJI_ONLY_MESSAGE_PATTERN.fullmatch(text))

    @staticmethod
    def _format_evidence_context_segments(context_texts: List[str]) -> str:
        """把多个证据上下文组格式化为明确分隔的对话片段。"""

        return "\n\n".join(
            f"【对话片段 {index}】\n{context_text}" for index, context_text in enumerate(context_texts, start=1)
        )

    def _load_evidence_contexts(self, jargon_obj: MaiJargon) -> Tuple[List[str], Optional[str], bool]:
        """从证据消息引用还原上下文，并剔除包含缺失消息的证据组。"""

        evidence_groups = self._normalize_evidence_message_groups(
            self._load_json_list(jargon_obj.evidence_messages, "evidence_messages")
        )
        if not evidence_groups:
            return [], jargon_obj.evidence_messages, False

        context_texts: List[str] = []
        valid_groups: List[JargonEvidenceMessageGroup] = []
        removed_count = 0

        with get_db_session() as session:
            for group in evidence_groups:
                messages: List[Messages] = []
                group_missing = False
                for ref in group:
                    message = session.exec(
                        select(Messages)
                        .where(col(Messages.platform) == ref["platform"])
                        .where(col(Messages.message_id) == ref["message_id"])
                        .limit(1)
                    ).first()
                    if message is None:
                        group_missing = True
                        break
                    messages.append(message)

                if group_missing:
                    removed_count += 1
                    continue

                context_lines: List[str] = []
                valid_group: JargonEvidenceMessageGroup = []
                for ref, message in zip(group, messages, strict=True):
                    if self._is_emoji_only_message(message):
                        continue
                    message_text = (message.processed_plain_text or "").strip()
                    if message_text:
                        context_lines.append(f"[{len(context_lines) + 1}] {message_text}")
                        valid_group.append(ref)

                context_text = "\n".join(context_lines)
                if context_text:
                    context_texts.append(context_text)
                    valid_groups.append(valid_group)
                else:
                    removed_count += 1

        cleaned_evidence_messages = json.dumps(valid_groups, ensure_ascii=False) if valid_groups else None
        changed = removed_count > 0 or cleaned_evidence_messages != jargon_obj.evidence_messages
        if removed_count:
            logger.info(f"jargon {jargon_obj.content} 移除了 {removed_count} 组缺失或无有效文本的证据消息引用")
        return context_texts, cleaned_evidence_messages, changed

    @staticmethod
    def _load_json_list(value: Optional[str], field_name: str) -> List[Any]:
        """读取 JSON 列表字段，格式错误时返回空列表并记录日志。"""

        if not value:
            return []
        try:
            parsed = json.loads(value)
        except (json.JSONDecodeError, TypeError):
            logger.warning(f"无法解析黑话 {field_name} 字段，按空列表处理")
            return []
        return parsed if isinstance(parsed, list) else []

    def _cleanup_jargon_evidence_messages(self, jargon_obj: MaiJargon, cleaned_evidence_messages: Optional[str]) -> None:
        """写回清理后的证据消息引用。"""

        if not jargon_obj.item_id:
            return

        with get_db_session() as session:
            statement = select(Jargon).filter_by(id=jargon_obj.item_id).limit(1)
            if db_record := session.exec(statement).first():
                db_record.evidence_messages = cleaned_evidence_messages
                db_record.updated_timestamp = datetime.now()
                session.add(db_record)
                jargon_obj.evidence_messages = cleaned_evidence_messages

    def _log_inference_prompt_preview(
        self,
        *,
        jargon_content: str,
        stage_name: str,
        prompt: str,
        output_content: str,
        model_name: str,
    ) -> None:
        """保存黑话含义推断阶段的可重放 LLM Prompt。"""

        try:
            preview_access = PromptCLIVisualizer.build_prompt_preview_access(
                [MessageBuilder().set_role(RoleType.User).add_text_content(prompt).build()],
                category="jargon_learning_update",
                chat_id=self.session_id,
                request_kind="jargon_learning_update",
                selection_reason=(
                    f"会话ID: {self.session_id}\n"
                    f"会话名: {self.session_name}\n"
                    f"词条: {jargon_content}\n"
                    f"推断阶段: {stage_name}\n"
                    "用途: 基于数据库消息证据推断或更新黑话含义，本记录保存单次 LLM prompt，可在推理过程页面直接重放。"
                ),
                output_title=f"黑话含义推断输出 - {stage_name}",
                output_content=output_content,
                metadata={"model_name": model_name},
            )
        except Exception as exc:
            logger.warning(f"jargon {jargon_content} 推断 Prompt 保存失败: stage={stage_name}, error={exc}")
            return

        logger.debug(
            f"jargon {jargon_content} 推断 Prompt 已生成: stage={stage_name} "
            f"WebUI={preview_access.preview_web_uri} "
            f"推理详情={preview_access.reasoning_web_uri} "
            f"JSON={preview_access.record_path}"
        )

    async def infer_meaning(self, jargon_obj: MaiJargon) -> None:
        """对黑话条目执行三段式 LLM 含义推断。

        三段式流程：
            步骤1（上下文推断）— 基于 raw_content（出现该词时的实际对话上下文）
                              让 LLM 结合语境推断含义。如果信息不足（no_info=true），
                              放弃本次推断并更新 last_inference_count 防止重试。
            步骤2（纯文本推断）— 仅基于 content（词本身），不提供任何上下文，
                              让 LLM 给出该词的"字面"理解。
            步骤3（比较判定）  — 将两次推断结果交给 LLM 比较：
                              - 如果两次推断结果相似（is_similar=True），说明这个词
                                的上下文含义和字面含义一致 → 是普通词汇（is_jargon=False）
                              - 如果两次推断结果有显著差异（is_similar=False），说明
                                该词在语境中有特殊含义 → 是黑话（is_jargon=True）
                              取步骤1的 meaning 作为最终含义。

        特殊处理：
            - 手动创建（MANUAL）的记录跳过推断
            - count 在 {25} 时随机采样一半 raw_content，防止 prompt 过长
            - count 在 {25, 100} 时附带上次推断的 meaning 作为参考
            - 推断完成后触发 jargon.inference.before_finalize Hook

        Args:
            jargon_obj: 待推断的黑话数据对象。
        """
        content = jargon_obj.content

        # 手动创建的记录由用户自行定义含义，跳过 AI 推断
        if jargon_obj.created_by == JargonCreatedBy.MANUAL:
            logger.debug(f"jargon {content} 是手动记录，跳过含义推断")
            return

        raw_content_list, cleaned_evidence_messages, evidence_changed = self._load_evidence_contexts(jargon_obj)
        used_evidence_messages = bool(raw_content_list)
        if used_evidence_messages:
            self._cleanup_jargon_evidence_messages(jargon_obj, None)
        elif evidence_changed:
            self._cleanup_jargon_evidence_messages(jargon_obj, cleaned_evidence_messages)

        if not raw_content_list:
            logger.warning(f"jargon {content} 没有可用证据上下文，跳过推断")
            return

        current_count = jargon_obj.count
        previous_meaning = jargon_obj.meaning

        # 步骤1: 基于raw_content和content推断
        raw_content_text = self._format_evidence_context_segments(raw_content_list)

        # 只要已有上一次推断含义，就放入 prompt 作为参考。
        previous_meaning_section = ""
        previous_meaning_instruction = ""
        previous_meaning = previous_meaning.strip()
        if previous_meaning:
            previous_meaning_section = f"\n**上一次推断的含义（仅供参考）**\n{previous_meaning}"
            previous_meaning_instruction = "- 请参考上一次推断的含义，结合新的上下文信息，给出更准确或更新的推断结果"

        prompt1_template = prompt_manager.get_prompt("jargon_inference_with_context")
        prompt1_template.add_context("bot_name", global_config.bot.nickname)
        prompt1_template.add_context("content", str(content))
        prompt1_template.add_context("raw_content_list", raw_content_text)
        prompt1_template.add_context("previous_meaning_section", previous_meaning_section)
        prompt1_template.add_context("previous_meaning_instruction", previous_meaning_instruction)
        prompt1 = await prompt_manager.render_prompt(prompt1_template)

        generation_result_1 = await llm_inference.generate_response(
            prompt1, options=LLMGenerationOptions(temperature=0.3), session_id=self.session_id
        )
        llm_response_1 = generation_result_1.response
        self._log_inference_prompt_preview(
            jargon_content=content,
            stage_name="with_context",
            prompt=prompt1,
            output_content=llm_response_1,
            model_name=str(getattr(generation_result_1, "model_name", "") or ""),
        )
        if not llm_response_1:
            logger.warning(f"jargon {content} 推断1失败：无响应")
            return

        inference1 = self._parse_result(llm_response_1)
        if not inference1:
            logger.warning(f"jargon {content} 推断1解析失败")
            return

        # 如果 LLM 返回 no_info=true，说明上下文不足以推断，放弃本次并记录 last_inference_count
        # 这样等 count 增长到下一个阈值时才会再次尝试
        no_info = inference1.get("no_info", False)
        meaning1: str = inference1.get("meaning", "").strip()
        if no_info or not meaning1:
            logger.info(f"jargon {content} 推断1表示信息不足无法推断，放弃本次推断，待下次更新")
            jargon_obj.last_inference_count = jargon_obj.count or 0
            try:
                self._modify_jargon_entry(jargon_obj)
            except Exception as e:
                logger.error(f"jargon {content} 推断1更新last_inference_count失败: {e}")
            return

        # ========== 步骤2: 纯文本推断 ==========
        # 使用 jargon_inference_content_only.prompt 模板，只提供词本身
        # 目的：获取该词的"字面含义"作为对照组
        prompt2_template = prompt_manager.get_prompt("jargon_inference_content_only")
        prompt2_template.add_context("content", content)
        prompt2 = await prompt_manager.render_prompt(prompt2_template)

        generation_result_2 = await llm_inference.generate_response(
            prompt2, options=LLMGenerationOptions(temperature=0.3), session_id=self.session_id
        )
        llm_response_2 = generation_result_2.response
        self._log_inference_prompt_preview(
            jargon_content=content,
            stage_name="content_only",
            prompt=prompt2,
            output_content=llm_response_2,
            model_name=str(getattr(generation_result_2, "model_name", "") or ""),
        )
        if not llm_response_2:
            logger.warning(f"jargon {content} 推断2失败：无响应")
            return

        inference2 = self._parse_result(llm_response_2)
        if not inference2:
            logger.warning(f"jargon {content} 推断2解析失败")
            return

        # 步骤3: 比较两个推断结果
        prompt3_template = prompt_manager.get_prompt("jargon_compare_inference")
        prompt3_template.add_context("inference1", json.dumps(inference1, ensure_ascii=False))
        prompt3_template.add_context("inference2", json.dumps(inference2, ensure_ascii=False))
        prompt3 = await prompt_manager.render_prompt(prompt3_template)

        generation_result_3 = await llm_inference.generate_response(
            prompt3, options=LLMGenerationOptions(temperature=0.3), session_id=self.session_id
        )
        llm_response_3 = generation_result_3.response
        self._log_inference_prompt_preview(
            jargon_content=content,
            stage_name="compare",
            prompt=prompt3,
            output_content=llm_response_3,
            model_name=str(getattr(generation_result_3, "model_name", "") or ""),
        )
        if not llm_response_3:
            logger.warning(f"jargon {content} 比较失败：无响应")
            return

        comparison_result = self._parse_result(llm_response_3)
        if not comparison_result:
            logger.warning(f"jargon {content} 比较解析失败")
            return

        # 比较结果判定：不相似=黑话, 相似=普通词汇
        is_similar = comparison_result.get("is_similar", False)
        is_jargon = not is_similar

        inferred_meaning = str(inference1.get("meaning", "") or "").strip()
        finalized_meaning = inferred_meaning if is_jargon else previous_meaning
        is_complete = (jargon_obj.count or 0) >= 100
        last_inference_count = jargon_obj.count or 0

        # ========== 触发 before_finalize Hook，允许插件改写最终结果 ==========
        finalize_result = await self._get_runtime_manager().invoke_hook(
            "jargon.inference.before_finalize",
            session_id=self.session_id,
            session_name=self.session_name,
            content=content,
            count=current_count,
            raw_content_list=list(raw_content_list),
            comparison_result=dict(comparison_result),
            is_jargon=is_jargon,
            meaning=finalized_meaning,
            is_complete=is_complete,
            last_inference_count=last_inference_count,
        )
        if finalize_result.aborted:
            logger.info(f"jargon {content} 的推断结果被 Hook 中止写回")
            return

        # 应用 Hook 可能改写的结果
        finalize_kwargs = finalize_result.kwargs
        is_jargon = bool(finalize_kwargs.get("is_jargon", is_jargon))
        finalized_meaning = str(finalize_kwargs.get("meaning", finalized_meaning) or "").strip()
        is_complete = bool(finalize_kwargs.get("is_complete", is_complete))
        last_inference_count = self._coerce_int(
            finalize_kwargs.get("last_inference_count"),
            last_inference_count,
        )

        # ========== 安全审核：检查黑话内容和含义是否合规 ==========
        if is_jargon and finalized_meaning:
            safe, reason = self._check_jargon_safety(content, finalized_meaning)
            if not safe:
                logger.warning(
                    f"[{self.session_name}] 黑话 '{content}' 未通过安全审核，放弃写回: {reason}"
                )
                return

        # ========== 将推断结果写回数据库 ==========
        jargon_obj.is_jargon = is_jargon
        jargon_obj.meaning = finalized_meaning
        jargon_obj.last_inference_count = last_inference_count
        jargon_obj.is_complete = is_complete

        try:
            self._modify_jargon_entry(jargon_obj)
        except Exception as e:
            logger.error(f"jargon {content} 推断结果更新失败: {e}")

        logger.debug(
            f"jargon {content} 推断完成: is_jargon={is_jargon}, meaning={jargon_obj.meaning}, "
            f"last_inference_count={jargon_obj.last_inference_count}, is_complete={jargon_obj.is_complete}"
        )

        # ========== 日志输出推断结论 ==========
        if is_jargon:
            meaning = jargon_obj.meaning or "无详细说明"
            is_global = jargon_obj.is_global
            if is_global:
                logger.info(f"[黑话]{content}的含义是 {meaning}")
            else:
                logger.info(f"[{self.session_name}]{content}的含义是 {meaning}")
        else:
            logger.info(f"[{self.session_name}]{content} 不是黑话")

    async def process_extracted_entries(
        self, entries: List[JargonEntry], person_name_filter: Optional[Callable[[str], bool]] = None
    ) -> Tuple[int, int]:
        """
        处理 ExpressionLearner 路由过来的黑话候选条目。

        流程：
            1. 合并去重 — 同名黑话合并 raw_content 集合
            2. 人物名过滤 — 过滤掉包含人物名称的条目
            3. 触发 before_persist Hook — 允许插件过滤/改写
            4. 遍历去重后的条目，对每个条目：
               a. 查找数据库中是否已有同名记录（同作用域内）
               b. 有 → 更新 count+1、合并 raw_content、检查是否需要触发推断
               c. 无 → 新建记录，count=1
            5. 输出日志：打印所有疑似黑话内容

        Args:
            entries: 黑话候选条目列表。
            person_name_filter: 可选过滤函数，返回 True 表示该词应被排除。

        Returns:
            Tuple[int, int]: (新增条数, 更新条数)
        """
        if not entries:
            return 0, 0

        # -------- 步骤1: 安全过滤 --------
        # 预过滤明显不当的黑话内容
        safe_entries: List[JargonEntry] = []
        for entry in entries:
            content = entry["content"].strip()
            safe, reason = self._check_jargon_safety(content, "")
            if not safe:
                logger.info(f"[{self.session_name}] 黑话条目 '{content}' 未通过安全过滤，已丢弃: {reason}")
                continue
            safe_entries.append(entry)
        if not safe_entries:
            return 0, 0
        entries = safe_entries

        # -------- 步骤2: 合并去重 --------
        # 同 content 的多条记录合并 raw_content，避免重复写入
        merged_entries: Dict[str, JargonEntry] = {}
        for entry in entries:
            content = entry["content"].strip()

            # 过滤包含人物名称的词（如用户昵称）
            if person_name_filter and person_name_filter(content):
                logger.info(f"条目 '{content}' 包含人物名称，已过滤")
                continue
            raw_list = entry["raw_content"] or set()
            evidence_groups = entry["evidence_messages"]
            if content in merged_entries:
                merged_entries[content]["raw_content"].update(raw_list)
                merged_entries[content]["evidence_messages"] = self._merge_evidence_message_groups(
                    merged_entries[content]["evidence_messages"],
                    evidence_groups,
                )
            else:
                merged_entries[content] = {
                    "content": content,
                    "raw_content": set(raw_list),
                    "evidence_messages": self._merge_evidence_message_groups([], evidence_groups),
                }

        uniq_entries: List[JargonEntry] = list(merged_entries.values())

        # -------- 步骤3: 触发 before_persist Hook --------
        before_persist_result = await self._get_runtime_manager().invoke_hook(
            "jargon.extract.before_persist",
            session_id=self.session_id,
            session_name=self.session_name,
            entries=self._serialize_jargon_entries(uniq_entries),
        )
        if before_persist_result.aborted:
            logger.info(f"[{self.session_name}] 黑话提取结果被 Hook 中止，不写入数据库")
            return 0, 0

        raw_hook_entries = before_persist_result.kwargs.get("entries")
        if raw_hook_entries is not None:
            uniq_entries = self._deserialize_jargon_entries(raw_hook_entries)
            if not uniq_entries:
                logger.info(f"[{self.session_name}] Hook 过滤后没有可写入的黑话条目")
                return 0, 0

        # -------- 步骤4: 逐个条目录入/更新数据库 --------
        saved = 0
        updated = 0
        for entry in uniq_entries:
            content = entry["content"]
            evidence_messages = entry["evidence_messages"]
            try:
                with get_db_session(auto_commit=False) as session:
                    jargon_items = session.exec(select(Jargon).filter_by(content=content)).all()
            except Exception as e:
                logger.error(f"查询黑话 '{content}' 失败: {e}")
                continue

            # 解析当前聊天流所属的黑话互通组范围
            related_session_ids, _ = JargonConfigUtils.resolve_jargon_group_scope(self.session_id)

            # 在同名记录中查找属于同一作用域的匹配记录
            # 优先匹配手动记录（MANUAL），其次匹配 AI 记录
            matched_jargon: Optional[Jargon] = None
            matched_ai_jargon: Optional[Jargon] = None
            for item in jargon_items:
                # 检查该记录是否与当前聊天流在同一作用域
                item_matches_scope = False
                if item.is_global:
                    item_matches_scope = True
                elif item.session_id_dict:
                    try:
                        session_id_dict = json.loads(item.session_id_dict)
                        item_matches_scope = bool(related_session_ids.intersection(session_id_dict))
                    except Exception as e:
                        logger.error(f"解析Jargon id={item.id} session_id_list失败: {e}")
                        continue

                if not item_matches_scope:
                    continue
                # 手动记录优先级最高，找到即停止
                if item.created_by == JargonCreatedBy.MANUAL:
                    matched_jargon = item
                    break
                # 记录第一个匹配的 AI 记录作为备选
                if matched_ai_jargon is None:
                    matched_ai_jargon = item

            matched_jargon = matched_jargon or matched_ai_jargon

            if matched_jargon:
                # 手动记录保持不变（用户定义的优先级最高）
                if matched_jargon.created_by == JargonCreatedBy.MANUAL:
                    logger.debug(f"黑话 '{content}' 已存在手动记录，跳过 AI 更新与推断")
                    self._add_to_cache(content)
                    continue
                # 已存在记录，更新 count 和证据消息引用
                self._update_jargon(matched_jargon, evidence_messages)
                if self._should_infer_meaning(matched_jargon):
                    asyncio.create_task(self._infer_meaning_by_id(matched_jargon.id))  # type: ignore
                updated += 1
            else:
                # 无匹配记录 → 创建新记录
                session_dict_str = json.dumps({self.session_id: 1})
                now = datetime.now()
                new_jargon = Jargon(
                    content=content,
                    evidence_messages=json.dumps(evidence_messages, ensure_ascii=False) if evidence_messages else None,
                    session_id_dict=session_dict_str,
                    is_global=False,
                    count=1,
                    is_jargon=False,
                    meaning="",
                    created_by=JargonCreatedBy.AI,
                    created_timestamp=now,
                    updated_timestamp=now,
                )
                try:
                    with get_db_session() as session:
                        session.add(new_jargon)
                        session.flush()
                    saved += 1
                    self._add_to_cache(content)
                except Exception as e:
                    logger.error(f"保存新黑话 '{content}' 失败: {e}")
                    continue

        # -------- 步骤5: 输出提取结果日志 --------
        if uniq_entries:
            jargon_list = [entry["content"] for entry in uniq_entries]
            jargon_str = ",".join(jargon_list)
            logger.info(f"[{self.session_name}]疑似黑话: {jargon_str}")

        if saved or updated:
            logger.debug(f"jargon写入: 新增 {saved} 条，更新 {updated} 条，session_id={self.session_id}")

        return saved, updated

    def _add_to_cache(self, content: str):
        """将黑话内容添加到缓存，并维护缓存大小"""
        content = content.strip()
        if is_single_char_jargon(content):
            return
        if content in self.cache:
            # 已存在，移动到末尾表示最近使用
            self.cache.move_to_end(content)
        else:
            # 新内容，添加到缓存
            self.cache[content] = None
            # 如果超过限制，移除最旧的项
            if len(self.cache) > self.cache_limit:
                removed_content, _ = self.cache.popitem(last=False)
                logger.debug(f"缓存已满，移除最旧的黑话: {removed_content}")

    @classmethod
    def _merge_evidence_message_groups(
        cls,
        current_groups: List[JargonEvidenceMessageGroup],
        new_groups: List[JargonEvidenceMessageGroup],
    ) -> List[JargonEvidenceMessageGroup]:
        """合并证据消息引用组并保持顺序去重。"""

        merged_groups = cls._normalize_evidence_message_groups(current_groups)
        seen_groups = {
            tuple((ref["platform"], ref["message_id"]) for ref in group)
            for group in merged_groups
        }
        for group in cls._normalize_evidence_message_groups(new_groups):
            group_key = tuple((ref["platform"], ref["message_id"]) for ref in group)
            if group_key in seen_groups:
                continue
            seen_groups.add(group_key)
            merged_groups.append(group)
        return merged_groups

    def _update_jargon(
        self,
        db_jargon: Jargon,
        evidence_message_groups: List[JargonEvidenceMessageGroup],
    ) -> None:
        """更新已有黑话记录并写回数据库。

        Args:
            db_jargon: 已命中的黑话 ORM 对象。
            evidence_message_groups: 本次新增的证据消息引用组。
        """
        if db_jargon.created_by == JargonCreatedBy.MANUAL:
            logger.debug(f"黑话 '{db_jargon.content}' 是手动记录，跳过 AI 更新")
            return

        db_jargon.count += 1
        db_jargon.updated_timestamp = datetime.now()
        existing_evidence_groups = self._normalize_evidence_message_groups(
            self._load_json_list(db_jargon.evidence_messages, "evidence_messages")
        )
        merged_evidence_groups = self._merge_evidence_message_groups(existing_evidence_groups, evidence_message_groups)
        db_jargon.evidence_messages = (
            json.dumps(merged_evidence_groups, ensure_ascii=False) if merged_evidence_groups else db_jargon.evidence_messages
        )
        session_id_dict: Dict[str, int] = json.loads(db_jargon.session_id_dict)
        session_id_dict[self.session_id] = session_id_dict.get(self.session_id, 0) + 1
        db_jargon.session_id_dict = json.dumps(session_id_dict)

        try:
            with get_db_session() as session:
                if db_jargon.id is None:
                    raise ValueError("黑话记录缺少 id，无法更新数据库")
                statement = select(Jargon).filter_by(id=db_jargon.id).limit(1)
                if persisted_jargon := session.exec(statement).first():
                    persisted_jargon.count = db_jargon.count
                    persisted_jargon.evidence_messages = db_jargon.evidence_messages
                    persisted_jargon.session_id_dict = db_jargon.session_id_dict
                    persisted_jargon.is_global = db_jargon.is_global
                    persisted_jargon.updated_timestamp = db_jargon.updated_timestamp
                    session.add(persisted_jargon)
                else:
                    logger.warning(f"黑话 ID {db_jargon.id} 在数据库中未找到，无法更新")
        except Exception as e:
            logger.error(f"更新黑话 '{db_jargon.content}' 失败: {e}")

    def _parse_result(self, response: str) -> Optional[Dict[str, str]]:
        try:
            result = json.loads(response.strip())
        except Exception:
            try:
                repaired = repair_json(response.strip())
                result = json.loads(repaired)
            except Exception as e2:
                logger.error(f"推断结果解析失败: {e2}")
                return None
        if not isinstance(result, dict):
            logger.warning("推断结果格式错误")
            return None
        return result

    def _modify_jargon_entry(self, jargon_obj: MaiJargon) -> None:
        if jargon_obj.created_by == JargonCreatedBy.MANUAL:
            logger.debug(f"黑话 '{jargon_obj.content}' 是手动记录，跳过推断结果写回")
            return

        with get_db_session() as session:
            if not jargon_obj.item_id:
                raise ValueError("jargon_obj must have item_id to update")
            statement = select(Jargon).filter_by(id=jargon_obj.item_id).limit(1)
            if db_record := session.exec(statement).first():
                if db_record.created_by == JargonCreatedBy.MANUAL:
                    logger.debug(f"黑话 '{db_record.content}' 是手动记录，跳过推断结果写回")
                    return
                db_record.is_jargon = jargon_obj.is_jargon
                db_record.meaning = jargon_obj.meaning
                db_record.last_inference_count = jargon_obj.last_inference_count
                db_record.is_complete = jargon_obj.is_complete
                db_record.updated_timestamp = datetime.now()
                session.add(db_record)

    @staticmethod
    def _check_jargon_safety(content: str, meaning: str) -> Tuple[bool, str]:
        """对黑话内容及其推断含义进行安全审核。

        基于规则过滤：检查是否匹配全局禁用词、或包含明显不当内容。
        判定为不安全的黑话将被丢弃，不会写入数据库。

        Args:
            content: 黑话文本。
            meaning: 推断出的含义。

        Returns:
            Tuple[bool, str]: (是否安全, 不通过原因)。
        """
        # 规则1: 检查全局禁用词列表
        ban_words = global_config.message_receive.ban_words or set()
        content_lower = content.lower().strip()
        meaning_lower = meaning.lower().strip()
        for banned_word in ban_words:
            banned_lower = str(banned_word).lower().strip()
            if not banned_lower:
                continue
            if banned_lower in content_lower or content_lower in banned_lower:
                return False, f"黑话内容命中禁用词: {banned_word}"
            if len(banned_lower) >= 2 and banned_lower in meaning_lower:
                return False, f"黑话含义命中禁用词: {banned_word}"

        # 规则2: 检查是否明显涉及政治敏感/色情/暴力/违法内容（关键词模式）
        unsafe_patterns = [
            # 政治敏感
            "习近平", "习主席", "毛泽东", "邓小平", "反共", "台独", "藏独", "疆独",
            "法轮功", "六四", "天安门", "64事件",
            # 色情/低俗
            "逼", "屌", "操你", "艹", "鸡巴", "jb", "卖淫", "嫖娼", "约炮",
            "sm", "性交", "口交", "肛交", "淫", "裸照", "裸聊",
            # 暴力/违法
            "杀人", "自杀", "毒品", "吸毒", "贩毒", "枪支", "炸弹",
            "恐怖", "虐待",
            # 赌博
            "赌博", "赌场", "赌球",
        ]
        for pattern in unsafe_patterns:
            if pattern in content_lower or pattern in meaning_lower:
                return False, f"黑话内容或含义命中不安全模式: {pattern}"

        # 规则3: 检查是否是纯人身攻击/侮辱性词汇
        insult_only_patterns = [
            "傻逼", "sb", "脑残", "弱智", "白痴", "废物", "垃圾人",
            "贱人", "婊子", "狗日的", "日你", "你妈", "他妈",
        ]
        for pattern in insult_only_patterns:
            if content_lower == pattern or content_lower.startswith(pattern):
                return False, f"黑话内容为明显人身攻击词汇: {pattern}"

        return True, "通过安全审核"

    def _should_infer_meaning(self, jargon_obj: Jargon) -> bool:
        """
        判断是否需要进行含义推断
        在 count 达到 4, 8, 25, 100 时进行推断
        并且count必须大于last_inference_count，避免重启后重复判定
        如果is_complete为True，不再进行推断
        """
        # 如果已完成所有推断，不再推断
        if jargon_obj.created_by == JargonCreatedBy.MANUAL:
            return False

        if jargon_obj.is_complete:
            return False

        count = jargon_obj.count or 0
        last_inference = jargon_obj.last_inference_count or 0

        if count < JARGON_INFERENCE_THRESHOLDS[0]:
            return False
        # 如果count没有超过上次判定值，不需要判定
        if count <= last_inference:
            return False

        next_threshold = next(
            (threshold for threshold in JARGON_INFERENCE_THRESHOLDS if threshold > last_inference),
            None,
        )
        # 如果没有找到下一个阈值，说明已经超过100，不应该再推断
        return False if next_threshold is None else count >= next_threshold

    async def _infer_meaning_by_id(self, jargon_id: int):
        jargon_obj: Optional[MaiJargon] = None
        try:
            with get_db_session() as session:
                statement = select(Jargon).filter_by(id=jargon_id).limit(1)
                if db_record := session.exec(statement).first():
                    jargon_obj = MaiJargon.from_db_instance(db_record)
        except Exception as e:
            logger.error(f"查询Jargon id={jargon_id}失败: {e}")
            return
        if jargon_obj:
            await self.infer_meaning(jargon_obj)
