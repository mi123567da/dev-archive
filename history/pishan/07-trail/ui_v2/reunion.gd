extends Window

const ART := preload("res://ui_v2/reunion_art.gd")
const DESIGN := Vector2(1280,720)
const LIGHT := Color("f7e4b8")
const INK := Color("10212c")
const TEAL := Color("a6d8d0")
var dialog_text := ""
var _stage := Control.new()
var _continue := Button.new()
var _painter := ART.new()
var _time := 0.0
var _petals := 0
var _saved := false
var _waiting := true

func _init() -> void:
	visible = false
	title = "劈山 · 母亲获救"
	borderless = true
	transient = true
	exclusive = true
	unresizable = true

func _ready() -> void:
	set_process(false)
	_stage.theme = preload("res://ui_v2/ui_theme.gd").create()
	_stage.size = DESIGN
	_stage.draw.connect(_paint)
	add_child(_stage)
	_continue.text = "继续探索华山与幽冥"
	_continue.position = Vector2(95,549)
	_continue.custom_minimum_size = Vector2(308,58)
	_continue.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_continue.pressed.connect(_dismiss)
	_stage.add_child(_continue)
	visibility_changed.connect(func(): set_process(visible))
	close_requested.connect(_dismiss)
	window_input.connect(_handle)
	get_parent().get_viewport().size_changed.connect(_fit)
	size_changed.connect(_layout)

func present(saved: bool, progress: Variant) -> void:
	_saved = saved
	_petals = 0
	if progress is Dictionary and progress.get("seeds") is Array:
		_petals = mini(17,progress.seeds.size())
	dialog_text = "旅程已保存" if saved else "保存未成功，请返回旅程菜单重试。"
	_time = 0.0
	_waiting = true
	_continue.disabled = true
	_stage.modulate.a = 0.0
	popup(Rect2i(Vector2i.ZERO,Vector2i(get_parent().get_viewport().get_visible_rect().size)))
	_fit()

func _fit() -> void:
	if not visible: return
	size = Vector2i(get_parent().get_viewport().get_visible_rect().size)
	position = Vector2i.ZERO
	_layout()

func _layout() -> void:
	var scale_factor := minf(size.x / DESIGN.x,size.y / DESIGN.y)
	_stage.scale = Vector2.ONE * scale_factor
	_stage.position = ((Vector2(size) - DESIGN * scale_factor) * 0.5).round()

func _process(delta: float) -> void:
	_time += delta
	_stage.modulate.a = smoothstep(0.0,0.55,_time)
	if _waiting and _time >= 0.55 and not Input.is_action_pressed("ui_accept"):
		_waiting = false
		_continue.disabled = false
		_continue.grab_focus()
	_stage.queue_redraw()

func _dismiss() -> void:
	if not _waiting: hide()

func _handle(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_accept"):
		set_input_as_handled()
		_dismiss()

func _ink(words: String, point: Vector2, font_size: int, color: Color) -> void:
	_stage.draw_string(_stage.get_theme_default_font(),point,words,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,color)

func _paint() -> void:
	_stage.draw_rect(Rect2(-4096,-4096,9472,8912),INK)
	_painter.paint(_stage,_time,_petals)
	var gold := Color("e9ba76")
	_stage.draw_line(Vector2(98,116),Vector2(151,116),gold,2.0)
	_ink("终  章      云  开",Vector2(169,124),20,gold)
	_ink("山河重逢",Vector2(91,225),68,LIGHT)
	_ink("“娘，我来接你回家了。”",Vector2(89,308),26,Color("fff6df"))
	_ink("“灯还亮着呢，沉香。”",Vector2(96,362),23,Color("dbe9df"))
	var line := "十七盏莲灯，一路亮到家门前。" if _petals == 17 else "他把灯举高，照亮母亲脚下的路。"
	_ink(line,Vector2(96,399),23,Color("dbe9df"))
	_ink("母亲已获救     ·     莲种  %d / 17" % _petals,Vector2(97,471),21,TEAL)
	_ink(dialog_text,Vector2(97,508),19,TEAL if _saved else Color("ffad84"))
