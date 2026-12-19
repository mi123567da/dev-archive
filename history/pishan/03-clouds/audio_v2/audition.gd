extends Control
const SERVICE := preload("res://audio_v2/audio_service.gd")
const PANEL := preload("res://audio_v2/volume_panel.gd")
var audio: Node

func _ready() -> void:
	audio = SERVICE.new()
	audio.settings_path = ProjectSettings.globalize_path("res://../evidence/audition_settings.json")
	add_child(audio)
	var background := ColorRect.new()
	background.color = Color("15202e")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var layout := HBoxContainer.new()
	layout.position = Vector2(40, 35)
	layout.add_theme_constant_override("separation", 50)
	add_child(layout)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(400, 640)
	layout.add_child(scroll)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	scroll.add_child(box)
	var title := Label.new()
	title.text = "劈山 · 声音试听"
	title.add_theme_font_size_override("font_size", 30)
	box.add_child(title)
	for id in audio.catalog.events:
		var button := Button.new()
		button.text = audio.catalog.events[id].label
		button.custom_minimum_size = Vector2(370, 36)
		button.pressed.connect(func(): audio.play_event(id, true))
		box.add_child(button)
	var cue := Button.new()
	cue.text = "取弓 · 笛弦解决句"
	cue.pressed.connect(func(): audio.play_music_cue("bow_acquired"))
	box.add_child(cue)
	for id in ["foothill", "east_peak", "mountain", "underworld"]:
		var button := Button.new()
		button.text = {"foothill": "山脚 · 启程", "east_peak": "东峰 · 渐进笛弦", "mountain": "原华山配乐", "underworld": "幽冥环境与配乐"}[id]
		button.pressed.connect(func(): audio.set_region(id))
		box.add_child(button)
	var pause := CheckButton.new()
	pause.text = "暂停背景声音"
	pause.toggled.connect(audio.set_paused)
	box.add_child(pause)
	var panel := PANEL.new()
	panel.custom_minimum_size.x = 400
	panel.configure(audio)
	layout.add_child(panel)
	audio.set_region("foothill")
