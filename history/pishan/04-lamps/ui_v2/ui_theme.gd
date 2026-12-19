extends RefCounted
## Shared palette: opaque dark surfaces, warm white text, cyan focus borders.
static func panel(fill: Color, border: Color, width: int = 1) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(8)
	style.content_margin_left = 18
	style.content_margin_right = 18
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	return style

static func create() -> Theme:
	var theme := Theme.new()
	var text := SystemFont.new()
	text.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC", "Source Han Sans SC"])
	theme.default_font = text
	theme.default_font_size = 20
	var heading := SystemFont.new()
	heading.font_names = PackedStringArray(["STZhongsong", "Songti SC", "Noto Serif CJK SC", "Source Han Serif SC", "SimSun", "Microsoft YaHei"])
	heading.font_weight = 700
	theme.set_type_variation(&"JourneyHeading", &"Label")
	theme.set_font("font", "JourneyHeading", heading)
	theme.set_color("font_color", "JourneyHeading", Color("ffdf9f"))
	var emphasis := SystemFont.new()
	emphasis.font_names = text.font_names
	emphasis.font_weight = 600
	theme.set_type_variation(&"TaskText", &"Label")
	theme.set_font("font", "TaskText", emphasis)
	theme.set_color("font_color", "Label", Color("f7f0df"))
	theme.set_constant("line_spacing", "Label", 3)
	theme.set_color("font_color", "Button", Color("f7f0df"))
	theme.set_color("font_hover_color", "Button", Color.WHITE)
	theme.set_color("font_focus_color", "Button", Color.WHITE)
	theme.set_color("font_disabled_color", "Button", Color("a4b3b7"))
	var surface := panel(Color("10232c"), Color("9f9170"), 2)
	surface.content_margin_left = 26
	surface.content_margin_right = 26
	surface.content_margin_top = 16
	surface.content_margin_bottom = 16
	theme.set_stylebox("panel", "PanelContainer", surface)
	theme.set_stylebox("normal", "Button", _button_style("203b45", "58747c"))
	theme.set_stylebox("hover", "Button", _button_style("315360", "c5dfdd"))
	theme.set_stylebox("pressed", "Button", _button_style("3d6166", "ffdc94"))
	theme.set_stylebox("disabled", "Button", _button_style("182c35", "3b5058"))
	var focus := panel(Color.TRANSPARENT, Color("8ff4ed"), 3)
	focus.draw_center = false
	theme.set_stylebox("focus", "Button", focus)
	return theme

static func _button_style(fill: String, edge: String) -> StyleBoxFlat:
	var style := panel(Color(fill), Color(edge))
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	return style
