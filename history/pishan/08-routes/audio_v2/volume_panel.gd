extends VBoxContainer
## Reusable panel; settings persistence errors remain visible to the player.
var audio: Node
var sliders: Dictionary = {}
var mute: CheckButton
var status: Label

func configure(service: Node) -> void:
	audio = service

func _ready() -> void:
	add_theme_constant_override("separation", 14)
	var title := Label.new()
	title.text = "声音设置"
	title.add_theme_font_size_override("font_size", 26)
	add_child(title)
	for channel in ["master", "music", "sfx"]:
		var label := Label.new()
		label.text = {"master":"总音量", "music":"音乐", "sfx":"音效与环境声"}[channel]
		add_child(label)
		var row := HBoxContainer.new()
		add_child(row)
		var slider := HSlider.new()
		slider.min_value = 0
		slider.max_value = 100
		slider.step = 1
		slider.custom_minimum_size = Vector2(270, 32)
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(slider)
		var percent := Label.new()
		percent.custom_minimum_size.x = 50
		row.add_child(percent)
		sliders[channel] = slider
		slider.value_changed.connect(func(value: float):
			percent.text = "%d%%" % int(value)
			audio.set_volume(channel, value / 100.0)
		)
		slider.drag_ended.connect(func(_changed: bool): _save())
		slider.focus_exited.connect(_save)
		percent.text = "%d%%" % int(float(audio.settings[channel]) * 100)
	mute = CheckButton.new()
	mute.text = "静音"
	add_child(mute)
	mute.toggled.connect(func(value: bool):
		audio.set_muted(value)
		_save()
	)
	var save := Button.new()
	save.text = "保存设置"
	save.pressed.connect(_save)
	add_child(save)
	status = Label.new()
	status.text = "调整后立即生效；环境声跟随音效音量。"
	add_child(status)
	audio.settings_changed.connect(_sync)
	_sync()

func _sync() -> void:
	for channel in sliders:
		sliders[channel].value = float(audio.settings[channel]) * 100
	mute.set_pressed_no_signal(bool(audio.settings.muted))

func _save() -> void:
	if not is_instance_valid(status):
		return
	var result: Error = audio.save_settings()
	status.text = "声音设置已保存。" if result == OK else "保存失败（%d），当前设置仍已生效。" % result
