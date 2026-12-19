"""拟人打字延迟计算"""

from dataclasses import dataclass

from .config_models import SpeedSectionConfig

PUNCTUATION_DELAY_SECONDS = 0.05
NEWLINE_DELAY_SECONDS = 0.05
CHINESE_CHAR_RANGES = (
    ("\u3400", "\u4dbf"),
    ("\u4e00", "\u9fff"),
    ("\uf900", "\ufaff"),
)
PUNCTUATION_CHARS = set("，。！？、；：,.!?;:~～…")


@dataclass(frozen=True)
class TextStats:
    """文本速度统计结果"""

    chinese_chars: int = 0
    latin_chars: int = 0
    punctuation_chars: int = 0
    newline_chars: int = 0
    other_chars: int = 0

    @property
    def visible_chars(self) -> int:
        """返回可见字符总数"""

        return self.chinese_chars + self.latin_chars + self.punctuation_chars + self.other_chars


def calculate_reply_delay(text: str, config: SpeedSectionConfig, random_factor: float = 1.0) -> float:
    """根据文本和配置计算发送前等待秒数"""

    stats = analyze_text(text)
    if stats.visible_chars <= 0:
        return 0.0

    chinese_speed = max(0.1, float(config.chinese_chars_per_second))
    latin_speed = max(0.1, float(config.latin_chars_per_second))
    delay = (
        stats.chinese_chars / chinese_speed
        + stats.latin_chars / latin_speed
        + stats.other_chars / chinese_speed
        + stats.punctuation_chars * PUNCTUATION_DELAY_SECONDS
        + stats.newline_chars * NEWLINE_DELAY_SECONDS
    )

    safe_random_factor = max(0.0, random_factor)
    delay *= safe_random_factor
    delay = _clamp(delay, float(config.min_delay_seconds), float(config.max_delay_seconds))

    short_text_chars = max(0, int(config.short_text_chars))
    if short_text_chars > 0 and stats.visible_chars <= short_text_chars:
        delay = min(delay, max(0.0, float(config.short_text_max_delay_seconds)))

    return delay


def analyze_text(text: str) -> TextStats:
    """统计文本中不同字符类型的数量"""

    chinese_chars = 0
    latin_chars = 0
    punctuation_chars = 0
    newline_chars = 0
    other_chars = 0

    for char in text:
        if char.isspace():
            if char in {"\n", "\r"}:
                newline_chars += 1
            continue
        if _is_chinese_char(char):
            chinese_chars += 1
        elif char.isascii() and char.isalnum():
            latin_chars += 1
        elif char in PUNCTUATION_CHARS:
            punctuation_chars += 1
        else:
            other_chars += 1

    return TextStats(
        chinese_chars=chinese_chars,
        latin_chars=latin_chars,
        punctuation_chars=punctuation_chars,
        newline_chars=newline_chars,
        other_chars=other_chars,
    )


def _is_chinese_char(char: str) -> bool:
    """判断字符是否属于常见 CJK 汉字范围"""

    return any(start <= char <= end for start, end in CHINESE_CHAR_RANGES)


def _clamp(value: float, min_value: float, max_value: float) -> float:
    """将数值限制在指定范围内"""

    lower = min(min_value, max_value)
    upper = max(min_value, max_value)
    return max(lower, min(upper, value))

