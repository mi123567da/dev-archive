"""
黑话（Jargon）数据模型

定义黑话在内存中的数据结构 MaiJargon，提供与数据库 ORM 模型 Jargon 之间的双向转换。
黑话是指聊天中出现的、含义不明确的特定词汇或短语，系统会自动挖掘、推断含义并存储。

数据流：
  聊天消息 → 表达学习器提取候选 → JargonMiner 持久化 → JargonExplainer 推断含义 → 运行时查询
"""

from datetime import datetime
from typing import Dict, Optional

import json

from src.common.database.database_model import Jargon, JargonCreatedBy
from src.common.logger import get_logger

from . import BaseDatabaseDataModel

logger = get_logger("jargon_data_model")


class MaiJargon(BaseDatabaseDataModel[Jargon]):
    """黑话数据模型，在内存中表示一条黑话记录。

    与数据库 ORM 模型 Jargon 互转。MaiJargon 是业务逻辑层使用的对象，
    Jargon 是 SQLModel ORM 对象，通过 from_db_instance / to_db_instance 相互转换。

    字段说明：
        - content: 黑话文本（如 "典"、"绷"）
        - meaning: 推断出的含义（如 "典" 表示经典/典型）
        - count: 该黑话在聊天中出现的累计次数
        - is_jargon: True=黑话, False=白话（普通词汇）, None=待判定
        - is_complete: 是否已完成全部推断（count>=100后标记完成）
        - is_global: 是否为全局黑话（跨所有聊天流生效）
        - session_id_list: 该黑话在哪些聊天流中出现过及次数 {"session_id": count}
        - last_inference_count: 上次推断时的 count 值，避免重复推断
        - created_by: AI（自动学习）或 MANUAL（用户手动创建）
    """

    def __init__(
        self,
        content: str,
        meaning: str,
        item_id: Optional[int] = None,
        evidence_messages: Optional[str] = None,
        session_id_list: Optional[Dict[str, int]] = None,
        count: int = 0,
        is_jargon: Optional[bool] = False,
        is_complete: bool = False,
        is_global: bool = False,
        last_inference_count: int = 0,
        created_by: JargonCreatedBy = JargonCreatedBy.AI,
        created_timestamp: Optional[datetime] = None,
        updated_timestamp: Optional[datetime] = None,
    ):
        # ========== 基础字段 ==========
        self.item_id = item_id
        """自增主键 ID，新建对象时为 None，持久化后由数据库分配"""
        self.content = content
        """黑话内容"""
        self.evidence_messages = evidence_messages
        """黑话证据消息引用，格式为二维列表的 JSON 字符串"""
        self.meaning = meaning
        """黑话的含义解释，如 "典" 表示经典/典型，由 LLM 推断得出"""

        # ========== 会话关联 ==========
        self.session_id_list = session_id_list or {}
        """会话计数字典，key 为 session_id，value 为该会话中出现的次数。
        空字典表示全局黑话（is_global=True 时使用）。
        示例: {"session_abc": 5, "session_xyz": 3}"""

        # ========== 统计与状态字段 ==========
        self.count = count
        """该黑话在聊天中的累计命中次数，每次出现 +1"""
        self.is_jargon = is_jargon
        """是否为黑话：True=确认是黑话，False=白话（普通词汇），None=尚未判定"""
        self.is_complete = is_complete
        """是否已完成全部推断流程。count >= 100 后标记为 True，不再触发新推断"""
        self.is_global = is_global
        """是否为全局黑话。全局黑话跨所有聊天流生效，不受 session_id_list 限制"""

        # ========== 推断控制 ==========
        self.last_inference_count = last_inference_count
        """上一次执行含义推断时的 count 值。
        与当前 count 比较，只有跨过阈值（4/8/25/100）且 count > last_inference_count 时才触发新推断，
        避免每次重启都重复推断。"""

        # ========== 元数据 ==========
        self.created_by = created_by
        """创建来源：JargonCreatedBy.AI（系统自动学习）或 JargonCreatedBy.MANUAL（用户手动创建）。
        手动创建的记录不会被 AI 自动更新覆盖。"""
        self.created_timestamp = created_timestamp or datetime.now()
        """创建时间"""
        self.updated_timestamp = updated_timestamp or self.created_timestamp
        """最后更新时间"""

    @classmethod
    def from_db_instance(cls, db_record: Jargon) -> "MaiJargon":
        """从数据库 ORM 对象创建 MaiJargon 实例。

        将数据库中 JSON 字符串格式的 session_id_dict 解析为 Python 字典。
        """
        json_list: Dict[str, int] = {}
        try:
            # session_id_dict 在数据库中存储为 JSON 字符串，需要解析为字典
            json_list = json.loads(db_record.session_id_dict)
        except Exception as e:
            logger.error(f"Error parsing session_id_list: {e}")
        return cls(
            item_id=db_record.id,
            content=db_record.content,
            meaning=db_record.meaning,
            evidence_messages=db_record.evidence_messages,
            session_id_list=json_list,
            count=db_record.count,
            is_jargon=db_record.is_jargon,
            is_complete=db_record.is_complete,
            is_global=db_record.is_global,
            last_inference_count=db_record.last_inference_count,
            created_by=db_record.created_by,
            created_timestamp=db_record.created_timestamp,
            updated_timestamp=db_record.updated_timestamp,
        )

    def to_db_instance(self) -> Jargon:
        """将 MaiJargon 转换为数据库 ORM 模型 Jargon。

        将 session_id_list 字典序列化为 JSON 字符串存入数据库。
        """
        dumped_session_id_list = json.dumps(self.session_id_list)
        return Jargon(
            content=self.content,
            evidence_messages=self.evidence_messages,
            meaning=self.meaning,
            session_id_dict=dumped_session_id_list,
            count=self.count,
            is_jargon=self.is_jargon,
            is_complete=self.is_complete,
            is_global=self.is_global,
            last_inference_count=self.last_inference_count,
            created_by=self.created_by,
            created_timestamp=self.created_timestamp,
            updated_timestamp=self.updated_timestamp,
        )
