"""插件配置 Schema 文案"""

from typing import Any

LocalizedText = dict[str, str]
DEFAULT_LOCALE = "zh_CN"

SECTION_TITLES: dict[str, LocalizedText] = {
    "plugin": {"zh_CN": "插件", "en_US": "Plugin"},
    "speed": {"zh_CN": "打字速度", "en_US": "Typing Speed"},
}

SECTION_DESCRIPTIONS: dict[str, LocalizedText] = {
    "plugin": {"zh_CN": "插件基础配置", "en_US": "Basic plugin settings"},
    "speed": {
        "zh_CN": "按回复文本长度模拟真人打字耗时",
        "en_US": "Simulate human typing time based on reply text length",
    },
}

FIELD_LABELS: dict[tuple[str, str], LocalizedText] = {
    ("plugin", "enabled"): {"zh_CN": "启用插件", "en_US": "Enable plugin"},
    ("plugin", "config_version"): {"zh_CN": "配置版本", "en_US": "Config version"},
    ("speed", "chinese_chars_per_second"): {"zh_CN": "中文打字速度", "en_US": "Chinese typing speed"},
    ("speed", "latin_chars_per_second"): {"zh_CN": "英文数字打字速度", "en_US": "Latin typing speed"},
    ("speed", "random_jitter_ratio"): {"zh_CN": "随机浮动比例", "en_US": "Random jitter ratio"},
    ("speed", "min_delay_seconds"): {"zh_CN": "最小等待秒", "en_US": "Minimum delay seconds"},
    ("speed", "max_delay_seconds"): {"zh_CN": "最大等待秒", "en_US": "Maximum delay seconds"},
    ("speed", "short_text_chars"): {"zh_CN": "短消息字数阈值", "en_US": "Short text threshold"},
    ("speed", "short_text_max_delay_seconds"): {"zh_CN": "短消息最大等待秒", "en_US": "Short text max delay"},
    ("speed", "queue_by_chat"): {"zh_CN": "同聊天流排队", "en_US": "Queue by chat"},
    ("speed", "show_simulation_log"): {"zh_CN": "显示模拟日志", "en_US": "Show simulation log"},
    ("speed", "skip_non_text_messages"): {"zh_CN": "跳过非文本消息", "en_US": "Skip non-text messages"},
    ("speed", "skip_emoji_messages"): {"zh_CN": "跳过纯表情消息", "en_US": "Skip emoji-only messages"},
}

FIELD_HINTS: dict[tuple[str, str], LocalizedText] = {
    ("speed", "chinese_chars_per_second"): {
        "zh_CN": "单位为字/秒，默认 3。数值越大，发送前等待越短",
        "en_US": "Characters per second, default 3. Larger values shorten the delay",
    },
    ("speed", "latin_chars_per_second"): {
        "zh_CN": "单位为字符/秒，默认 7。用于英文、数字等 ASCII 字符",
        "en_US": "Characters per second, default 7. Used for ASCII letters and digits",
    },
    ("speed", "random_jitter_ratio"): {
        "zh_CN": "默认 0.2，表示最终等待时间上下浮动 20%",
        "en_US": "Default 0.2, meaning the final delay varies by plus or minus 20%",
    },
    ("speed", "min_delay_seconds"): {
        "zh_CN": "最终等待不会低于这个值",
        "en_US": "The final delay will not be lower than this value",
    },
    ("speed", "max_delay_seconds"): {
        "zh_CN": "最终等待不会高于这个值，避免长文本拖太久",
        "en_US": "The final delay will not exceed this value to avoid long waits for long text",
    },
    ("speed", "short_text_chars"): {
        "zh_CN": "文本长度不超过该值时，会套用短消息最大等待限制",
        "en_US": "When text length is at or below this value, the short text max delay is applied",
    },
    ("speed", "short_text_max_delay_seconds"): {
        "zh_CN": "短消息最终等待不会超过这个值",
        "en_US": "Short messages will not wait longer than this value",
    },
    ("speed", "queue_by_chat"): {
        "zh_CN": "开启后，同一聊天流内连续回复会按顺序等待，避免后一条先发出去",
        "en_US": "When enabled, replies in the same chat wait in order so later messages are not sent first",
    },
    ("speed", "show_simulation_log"): {
        "zh_CN": "开启后用 info 级别输出本次模拟等待秒数和字数",
        "en_US": "When enabled, logs the simulated delay and character count at info level",
    },
    ("speed", "skip_non_text_messages"): {
        "zh_CN": "开启后，纯图片、语音、文件等非文本消息不会额外计算打字时间；如果同条消息含文字，仍按文字等待；开启排队时也会跟随前面的文本消息",
        "en_US": "When enabled, pure images, voice, files, and other non-text messages do not add typing delay. Mixed messages still wait for their text, and queued chats still follow earlier text messages",
    },
    ("speed", "skip_emoji_messages"): {
        "zh_CN": "开启后，纯表情消息不会额外计算打字时间；开启排队时仍会跟随前面的文本消息",
        "en_US": "When enabled, emoji-only messages do not add typing delay. Queued chats still follow earlier text messages",
    },
}

HIDDEN_VISUAL_FIELDS: set[tuple[str, str]] = {
    ("plugin", "config_version"),
}

FLOAT_LIMIT_FIELDS: set[tuple[str, str]] = {
    ("speed", "chinese_chars_per_second"),
    ("speed", "latin_chars_per_second"),
    ("speed", "random_jitter_ratio"),
    ("speed", "min_delay_seconds"),
    ("speed", "max_delay_seconds"),
    ("speed", "short_text_max_delay_seconds"),
}

INTEGER_LIMIT_FIELDS: set[tuple[str, str]] = {
    ("speed", "short_text_chars"),
}


def apply_config_schema_i18n(schema: dict[str, Any]) -> dict[str, Any]:
    """给插件 WebUI 配置 Schema 注入标题、标签和提示"""

    sections = schema.get("sections")
    if not isinstance(sections, dict):
        return schema

    for section_name, section in sections.items():
        if not isinstance(section, dict):
            continue
        if section_name in SECTION_TITLES:
            section["title"] = _resolve_text(SECTION_TITLES[section_name])
        if section_name in SECTION_DESCRIPTIONS:
            section["description"] = _resolve_text(SECTION_DESCRIPTIONS[section_name])

        fields = section.get("fields")
        if not isinstance(fields, dict):
            continue
        for field_name, field in fields.items():
            if not isinstance(field, dict):
                continue
            key = (str(section_name), str(field_name))
            if key in FIELD_LABELS:
                field["label"] = _resolve_text(FIELD_LABELS[key])
            if key in FIELD_HINTS:
                field["hint"] = _resolve_text(FIELD_HINTS[key])
            if key in HIDDEN_VISUAL_FIELDS:
                field["hidden"] = True
            if key in FLOAT_LIMIT_FIELDS:
                field["min"] = 0
                field["step"] = 0.1
            if key in INTEGER_LIMIT_FIELDS:
                field["min"] = 0
                field["step"] = 1
    return schema


def _resolve_text(text: LocalizedText, locale: str = DEFAULT_LOCALE) -> str:
    """从本地化文本中取出当前 WebUI 可安全渲染的字符串"""

    return text.get(locale) or text.get("zh_CN") or next(iter(text.values()), "")
