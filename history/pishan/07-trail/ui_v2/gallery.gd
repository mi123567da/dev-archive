extends Node2D

signal closed
const LAND := preload("res://maps/lotus/living_land.gd")
const COUNTRIES := ["jade", "dawn", "kiln", "abyss", "heaven", "dawn", "abyss", "heaven"]
const HEADINGS := ["青萝潭", "栖日峰", "烛龙窟", "忘川渡", "云上天阙", "沉香", "三圣母", "杨戬"]
const VERSES := ["潭边的灯，还记得你小时候的脚步。", "云开一线，朝霞落在弓弦上。", "老匠人说，开山先要听见石头的心跳。", "隔着一川水，仍有人为你掌灯。", "月色连成桥，桥尽处是山的心脏。", "从前娘怕我走夜路，总在门口留一盏灯。", "沉香，你走慢些。娘还想看看你。", "我守了这么多年的山，今夜也该开了。"]
const FACES := ["chenxiang", "mother", "erlang"]
var backdrop := LAND.new()
var _figure := Sprite2D.new()
var _footer := Node2D.new()
var _controls := Node2D.new()
var _clock := 0.0
var _index := 0
var _paused := false
var _pause_button: Button
var _font: Font
var _fade := 0.0
var _veil := ColorRect.new()

func _ready() -> void:
	name = "MountainGallery"
	_font = get_parent().theme.default_font
	if _font == null: _font = ThemeDB.fallback_font
	add_child(backdrop)
	add_child(_figure)
	_figure.scale = Vector2.ONE * (680.0 / 1080.0)
	_figure.position = Vector2(864,380)
	add_child(_footer)
	_footer.draw.connect(_letter)
	add_child(_controls)
	_button("上一幅", 62, _step.bind(-1))
	_button("下一幅", 200, _step.bind(1))
	_pause_button = _button("暂停", 338, _freeze)
	_button("隐去文字", 476, _toggle)
	_button("返回", 1090, _leave)
	add_child(_veil)
	_veil.color = Color("091c27")
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_veil.position = Vector2(-800,-500)
	_veil.size = Vector2(2880,1720)
	get_viewport().size_changed.connect(_fit)
	_fit()
	_show_picture()

func _button(title: String, x: int, callback: Callable) -> Button:
	var b := Button.new()
	b.text = title
	b.position = Vector2(x,635)
	b.custom_minimum_size = Vector2(123,47)
	b.size = b.custom_minimum_size
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(callback)
	_controls.add_child(b)
	return b

func _fit() -> void:
	var extent := get_viewport_rect().size
	scale = Vector2.ONE * minf(extent.x/1280.0,extent.y/720.0)
	position = ((extent-Vector2(1280,720)*scale)*0.5).round()

func _draw() -> void:
	draw_rect(Rect2(-4096,-4096,10000,10000),Color("071a24"))

func _show_picture() -> void:
	backdrop.paint_land(COUNTRIES[_index])
	backdrop.show_moment(_clock)
	_figure.visible = _index >= 5
	_figure.texture = load("res://assets/gallery/"+FACES[_index-5]+".webp") if _figure.visible else null
	_footer.queue_redraw()
	_fade = 0.33
	_veil.modulate.a = 0.75

func _letter() -> void:
	for row in 80:
		var opacity := 0.93 * smoothstep(0.0,0.77,row/79.0)
		_footer.draw_rect(Rect2(-800,400+row*4,2880,4),Color(0.022,0.068,0.103,opacity))
	var gold := Color("f7c87c")
	_footer.draw_string(_font,Vector2(66,506),"山 河 画 卷      %02d   /   08" % (_index+1),HORIZONTAL_ALIGNMENT_LEFT,-1,18,gold)
	_footer.draw_string(_font,Vector2(62,561),HEADINGS[_index],HORIZONTAL_ALIGNMENT_LEFT,-1,43,Color("ffefd5"))
	_footer.draw_string(_font,Vector2(65,601),VERSES[_index],HORIZONTAL_ALIGNMENT_LEFT,-1,21,Color("e8f0eb"))
	_footer.draw_string(_font,Vector2(635,665),"←  →  切换      空格暂停      H 隐藏      Esc 返回",HORIZONTAL_ALIGNMENT_LEFT,-1,17,Color("d4e8dc"))

func _process(dt: float) -> void:
	if _fade > 0:
		_fade = maxf(_fade-dt,0.0)
		_veil.modulate.a = 0.75 * (_fade/0.33)
	if not _paused:
		_clock += dt
		backdrop.show_moment(_clock)

func _step(dir: int) -> void:
	_index = posmod(_index+dir,HEADINGS.size())
	_show_picture()

func _freeze() -> void:
	_paused = not _paused
	_pause_button.text = "继续" if _paused else "暂停"

func _toggle() -> void:
	_footer.visible = not _footer.visible
	_controls.visible = _footer.visible

func _leave() -> void:
	closed.emit()

func _input(event: InputEvent) -> void:
	if not visible or not event.is_pressed() or event.is_echo(): return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT: _leave()
		elif event.button_index == MOUSE_BUTTON_LEFT and not _controls.visible: _toggle()
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP: _step(-1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN: _step(1)
		else: return
	elif event is InputEventJoypadButton:
		match event.button_index:
			JOY_BUTTON_A: _freeze()
			JOY_BUTTON_B: _leave()
			JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_LEFT_SHOULDER: _step(-1)
			JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_RIGHT_SHOULDER: _step(1)
			JOY_BUTTON_Y: _toggle()
			_: return
	elif event.is_action_pressed("ui_cancel"): _leave()
	elif event.is_action_pressed("ui_left"): _step(-1)
	elif event.is_action_pressed("ui_right"): _step(1)
	elif event.is_action_pressed("ui_accept"): _freeze()
	elif event is InputEventKey and event.keycode == KEY_H: _toggle()
	else: return
	get_viewport().set_input_as_handled()
