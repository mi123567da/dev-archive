"""拟人回复速度插件配置模型"""

from maibot_sdk import Field, PluginConfigBase


class PluginSectionConfig(PluginConfigBase):
    """插件基础配置"""

    __ui_label__ = "插件"
    __ui_icon__ = "timer"
    __ui_order__ = 0

    enabled: bool = Field(default=True, description="是否启用拟人回复速度")
    config_version: str = Field(default="1.0.0", description="配置版本")


class SpeedSectionConfig(PluginConfigBase):
    """打字速度配置"""

    __ui_label__ = "打字速度"
    __ui_icon__ = "keyboard"
    __ui_order__ = 1

    chinese_chars_per_second: float = Field(default=3.0, description="中文打字速度，单位：字/秒")
    latin_chars_per_second: float = Field(default=7.0, description="英文和数字打字速度，单位：字符/秒")
    random_jitter_ratio: float = Field(default=0.2, description="随机浮动比例，例如 0.2 表示上下浮动 20%")
    min_delay_seconds: float = Field(default=0.3, description="最小等待秒数")
    max_delay_seconds: float = Field(default=12.0, description="最大等待秒数")
    short_text_chars: int = Field(default=4, description="短消息字数阈值")
    short_text_max_delay_seconds: float = Field(default=1.2, description="短消息最大等待秒数")
    queue_by_chat: bool = Field(default=True, description="同一聊天流内按发送顺序排队等待")
    show_simulation_log: bool = Field(default=True, description="是否输出拟人打字等待日志")
    skip_non_text_messages: bool = Field(default=True, description="跳过图片、语音、文件等非文本消息")
    skip_emoji_messages: bool = Field(default=True, description="跳过纯表情消息")


class HumanReplySpeedConfig(PluginConfigBase):
    """拟人回复速度完整配置"""

    plugin: PluginSectionConfig = Field(default_factory=PluginSectionConfig)
    speed: SpeedSectionConfig = Field(default_factory=SpeedSectionConfig)
