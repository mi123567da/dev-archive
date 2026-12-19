"""出站消息载荷解析工具"""

from typing import Any


def extract_message_text(message: dict[str, Any]) -> str:
    """从 Hook 消息载荷中提取用于计算打字速度的文本"""

    raw_parts = message.get("raw_message", [])
    if isinstance(raw_parts, list):
        texts: list[str] = []
        for part in raw_parts:
            if not isinstance(part, dict):
                continue
            if part.get("type") != "text":
                continue
            raw_text = part.get("data")
            if isinstance(raw_text, str):
                texts.append(raw_text)
        if texts:
            return "".join(texts).strip()

    raw_processed = message.get("processed_plain_text")
    if isinstance(raw_processed, str) and raw_processed.strip():
        return raw_processed.strip()
    return ""


def message_session_id(message: dict[str, Any]) -> str:
    """提取消息所属聊天流 ID"""

    raw_session_id = message.get("session_id")
    return raw_session_id.strip() if isinstance(raw_session_id, str) else ""


def is_pure_emoji_message(message: dict[str, Any]) -> bool:
    """判断消息是否为纯表情消息"""

    if bool(message.get("is_emoji")):
        return True

    raw_parts = message.get("raw_message", [])
    if not isinstance(raw_parts, list) or not raw_parts:
        return False
    return all(isinstance(part, dict) and part.get("type") == "emoji" for part in raw_parts)


def has_non_text_component(message: dict[str, Any]) -> bool:
    """判断消息中是否存在非文本主体组件"""

    raw_parts = message.get("raw_message", [])
    if not isinstance(raw_parts, list):
        return False

    ignored_types = {"text", "reply", "at"}
    return any(isinstance(part, dict) and str(part.get("type") or "") not in ignored_types for part in raw_parts)
