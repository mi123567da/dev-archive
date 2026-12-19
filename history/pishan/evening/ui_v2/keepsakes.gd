extends Node2D
## The satchel only reads the current campaign. Browsing never writes to the save.
signal closed
const GRAPH := preload("res://maps/lotus/veins.gd")
const GOLD := Color("f7d185")
const IVORY := Color("fff2db")
const JADE := Color("9ee6d4")
const MIST := Color("c5d8d9")
const ORIGIN := Vector2(340,298)
const BACK := Rect2(1064,40,142,52)
const NEXT := Rect2(967,380,220,40)
const NAMES := ["后羿弓", "开山斧", "母亲残魂", "双峰玉印", "东峰风灯", "金莲子"]
const WHERE := ["东峰  ·  栖日台", "西峰  ·  烛龙炉", "幽冥  ·  归魂台", "山顶  ·  月桂峰", "东峰  ·  弓台", "山河  ·  莲灯古道"]
const ART := [
	preload("res://assets/keepsakes/bow.png"), preload("res://assets/keepsakes/axe.png"),
	preload("res://assets/keepsakes/soul.png"), preload("res://assets/keepsakes/summit.png"),
	preload("res://assets/keepsakes/lantern.png"), preload("res://assets/keepsakes/seed.png")]
const MEMORY := ["第一支箭离弦，群山答了一声。", "铁心里，留着炉前众人的掌纹。", "这点微光，还认得回家的路。", "山裂开时，我听见娘喊我的名字。", "一盏孤灯亮起，照出云里的旧路。", "山路走过一回，就留一盏灯。"]
const CLUES := {
	"fern":"从中央石台向右二段跳，落到右侧的短石台。",
	"brook":"右侧有山灵的石台上，借青莲弹上右上方。",
	"falls":"借右边的青莲起跳，落到最高台左下方的短台。",
	"sun":"从灯龛向左上跳，落在左侧高台中间。",
	"arch":"牵住右上的星环，荡到最高的窄石台。",
	"axis":"看最右侧的圆环，莲子在它右上方的高台。",
	"root":"避开左下的荆刺，落在最右侧圆环下的高台。",
	"coal":"越过中层的山灵，落到右上高台的圆环下。",
	"fire":"借中层青莲起跳，落到正上方、圆环稍左。",
	"bell":"从左下青莲向右上跳，落在左边星环下的高台。",
	"pool":"莲子在右上圆环下方。右沿外的低处有荆刺。",
	"lotus":"借下层青莲跳到最高石台，落在中间圆环左下。",
	"soul":"看最左侧的星环，莲子就在环下的石台上。",
	"pearl":"避开中下层荆刺，去最右侧圆环右边的高台。",
	"wind":"从左下石台右端起跳，稍向左移，落到圆环下。",
	"bridge":"避开两侧低台的山灵，跳到正中最高的石台。",
	"summit":"对准最左侧星环，落到左上最高的小石台。"}

var selected := 0
var found: Array[bool] = []
var missing: Array[String] = []
var _seed := 0
var _total := 0
var _verses: Array[String] = []
var _tips: Array[String] = []
var _font: Font
var _serif: Font
var _hover := -1
var _axis_held := false
var _gamepad := false
var _scenery := preload("res://maps/lotus/living_land.gd").new()
var _front := Node2D.new()
var _icon := Sprite2D.new()
var _elapsed := 0.0

func configure(world: Node2D) -> void:
	var skills := {"bow":world.has_bow, "axe":world.has_axe, "soul":world.has_soul}
	var lantern: Variant = world.world_state.get("east_lantern_lit", false)
	var cave: Variant = world.world_state.get("lotus_v1")
	var seeds: Variant = cave.get("seeds") if cave is Dictionary else null
	var seen: Variant = cave.get("seen") if cave is Dictionary else null
	var unvisited: Array[String] = []
	for key: String in GRAPH.ROOMS:
		if seeds is Array and key in seeds:
			_total += 1
		elif not GRAPH.next_hop("fern", key, skills).is_empty():
			if seen is Array and key in seen: missing.append(key)
			else: unvisited.append(key)
	missing.append_array(unvisited)
	found = [world.has_bow,world.has_axe,world.has_soul,world.central_split.opened,lantern is bool and lantern,_total > 0]
	while selected < 5 and found[selected]: selected += 1
	_gamepad = world.controls.active_device == "gamepad"
	_verses = [
		"弓弦牵着星环，也牵着山腹深处的路。" if found[0] else "跟着金萤向东，走上折返石阶。",
		"朱纹石门后，藏着通向忘川的近路。" if found[1] else "先取弓，射开西峰的大门，救下工人。",
		"带着母亲的残魂，古道里的风会托住你。" if found[2] else "铸成开山斧后，从山脚入幽冥。",
		"两半玉印之间，山河已经连成一片。" if found[3] else "带上弓、斧和母魂，沿中央古道登顶。",
		"风灯仍在山巅。灯火为后来的人引路。" if found[4] else "取弓后站在东峰弓台，向右望。",
		"古道中每处山水，都藏着一枚金莲子。"]
	_tips = [
		"靠近星环按交互键牵星。射箭键按住蓄力，松开射出。" if found[0] else "也可在山脚从旅程进入莲灯古道，往栖日台。",
		"靠近朱纹石，按斧重击。连通的近路会保留。" if found[1] else "支起两侧木梁再取铁楔，等白针进入金带再落锤。",
		"空中按住跳跃可滑翔，从千灯井向上去扶摇关。" if found[2] else "到归魂台，从灯龛离开古道，在魂台前互动。",
		"旅程菜单可重温团圆，也可继续探访山河。" if found[3] else "在山顶岩台上站稳，按斧重击。互动只会提示。",
		"这盏灯属于支线，不影响救母。" if found[4] else "瞄准风灯，蓄力一秒后松开射箭键。",
		"六枚可在古道多跳一次，十二枚可冲刺穿过荆刺。"]

func _ready() -> void:
	name = "Keepsakes"
	var theme: Theme = get_parent().theme
	_font = theme.default_font
	_serif = theme.get_font("font", "JourneyHeading")
	add_child(_scenery)
	_scenery.paint_land("jade")
	add_child(_front)
	_front.draw.connect(_page)
	add_child(_icon)
	_icon.scale = Vector2.ONE * 0.64
	get_viewport().size_changed.connect(_fit)
	_fit()
	_refresh()

func _fit() -> void:
	var area := get_viewport_rect().size
	scale = Vector2.ONE * minf(area.x/1280.0,area.y/720.0)
	position = ((area-Vector2(1280,720)*scale)*0.5).round()

func _draw() -> void:
	draw_rect(Rect2(-4096,-4096,10000,10000),Color("061920"))

func _refresh() -> void:
	_icon.texture = ART[selected]
	_icon.modulate = Color.WHITE if found[selected] else Color("95b6b8d5")
	_front.queue_redraw()

func _process(dt: float) -> void:
	_elapsed += dt
	_scenery.show_moment(_elapsed)
	_icon.position = ORIGIN + Vector2(0,3*sin(_elapsed*1.5))

func _line(at: Vector2, text: String, size: int, ink: Color, heading := false, width := -1.0) -> void:
	var font := _serif if heading else _font
	var alignment := HORIZONTAL_ALIGNMENT_CENTER if width > 0 else HORIZONTAL_ALIGNMENT_LEFT
	_front.draw_string(font,at,text,alignment,width,size,ink)

func _border(box: Rect2, strong: bool) -> void:
	_front.draw_rect(box,Color("214548f4") if strong else Color("091e29e8"))
	_front.draw_rect(box,GOLD if strong else Color("5d827e"),false,1.5,true)

func _slot(i: int) -> Rect2:
	return Rect2(70 + i*192,532,178,102)

func _page() -> void:
	_front.draw_rect(Rect2(-110, -15,1500,752), Color("051821d4"))
	_front.draw_line(Vector2(70,110),Vector2(1210,110),Color("89b1a37a"),1.5)
	_front.draw_line(Vector2(70,492),Vector2(1210,492),Color("89b1a37a"),1.5)
	_line(Vector2(70,80),"行 囊",40,IVORY,true)
	_line(Vector2(204,77),"山中信物    ·    已得  %d / 6" % found.count(true),21,JADE)
	_border(BACK,_hover == 6)
	_line(BACK.position + Vector2(0,34),"返回旅程",20,IVORY,false,BACK.size.x)
	_front.draw_circle(ORIGIN,175,Color("174b504f"),true,-1,true)
	for radius: int in [162,178]:
		_front.draw_arc(ORIGIN,radius,0,TAU,160,Color("92c2ab7a"),1.1,true)
	for j in 24:
		var p := Vector2.from_angle(j*TAU/24.0)
		_front.draw_line(ORIGIN+171*p,ORIGIN+178*p,Color(GOLD,0.66),1.6,true)
		if j%6 == 0: _front.draw_circle(ORIGIN+178*p,4.1,GOLD,true,-1,true)
	_line(Vector2(586,164),WHERE[selected],21,JADE)
	_line(Vector2(582,230),NAMES[selected],48,IVORY,true)
	var state: String = "已取得" if found[selected] else "待寻访"
	if selected == 5: state = "%d / 17" % _total
	elif selected == 4 and found[selected]: state = "已点亮"
	elif selected == 3 and found[selected]: state = "已开山"
	_line(Vector2(1082,219),state,22,GOLD)
	_line(Vector2(586,279),MEMORY[selected],24,GOLD,true)
	_line(Vector2(586,332),_verses[selected],21,IVORY)
	_line(Vector2(586,367),_tips[selected],21,MIST)
	if selected == 5:
		if missing.is_empty():
			var done := "十七盏灯，照亮了整座华山。" if _total == GRAPH.ROOMS.size() else "可达的莲子已收齐。找到下一件信物，再来探路。"
			_line(Vector2(586,433),done,21,JADE)
		else:
			var key := missing[_seed]
			_line(Vector2(586,411),"寻莲  ·  "+String(GRAPH.ROOMS[key].name),20,JADE)
			_line(Vector2(586,445),CLUES[key],20,IVORY)
			if missing.size()>1:
				_border(NEXT,_hover == 7)
				_line(NEXT.position+Vector2(0,29),"下一处     "+("A" if _gamepad else "回车"),18,IVORY,false,NEXT.size.x)
	else:
		_line(Vector2(586,436),"已入行囊" if found[selected] else "循迹而行，取得后将记在这里。",19,JADE)
	for i in NAMES.size():
		var box := _slot(i)
		_border(box,i == selected or _hover == i)
		var tone := Color.WHITE if found[i] else Color("97b3b6bb")
		_front.draw_texture_rect(ART[i],Rect2(box.position+Vector2(8,16),Vector2(68,68)),false,tone)
		_line(box.position+Vector2(73,58),NAMES[i],20,IVORY if found[i] else MIST,false,99)
		if selected == i: _front.draw_rect(Rect2(box.position,Vector2(box.size.x,3)),GOLD)
		if found[i]: _front.draw_circle(box.position+Vector2(161,18),4.0,JADE,true,-1,true)
	_line(Vector2(0,680),"方向键 / LB RB 切换     ·     B 返回" if _gamepad else "←  →  或滚轮切换     ·     点击信物查看     ·     Esc 返回",18,MIST,false,1280)

func _hit(point: Vector2) -> int:
	if BACK.has_point(point): return 6
	if selected == 5 and missing.size() > 1 and NEXT.has_point(point): return 7
	for i in NAMES.size():
		if _slot(i).has_point(point): return i
	return -1

func _select(index: int) -> void:
	selected = posmod(index, NAMES.size())
	_refresh()

func _more() -> void:
	if selected == 5 and missing.size() > 1:
		_seed = (_seed + 1) % missing.size()
		_front.queue_redraw()

func _input(event: InputEvent) -> void:
	if not visible: return
	if event is InputEventMouseMotion:
		var target := _hit(to_local(event.position))
		if _hover != target or _gamepad:
			_hover = target
			_gamepad = false
			_front.queue_redraw()
		return
	if event is InputEventJoypadMotion:
		if event.axis != JOY_AXIS_LEFT_X: return
		if absf(event.axis_value) < 0.28:
			_axis_held = false
		elif absf(event.axis_value) > 0.60 and not _axis_held:
			_axis_held = true
			_gamepad = true
			_hover = -1
			_select(selected + (1 if event.axis_value > 0.0 else -1))
		get_viewport().set_input_as_handled()
		return
	if not event.is_pressed() or event.is_echo(): return
	get_viewport().set_input_as_handled()
	_gamepad = event is InputEventJoypadButton
	_hover = -1
	_front.queue_redraw()
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_RIGHT: closed.emit()
			MOUSE_BUTTON_LEFT:
				var hit := _hit(to_local(event.position))
				if hit == 6: closed.emit()
				elif hit == 7: _more()
				elif hit >= 0: _select(hit)
			MOUSE_BUTTON_WHEEL_UP: _select(selected-1)
			MOUSE_BUTTON_WHEEL_DOWN: _select(selected+1)
	elif event is InputEventJoypadButton:
		match event.button_index:
			JOY_BUTTON_B,JOY_BUTTON_START: closed.emit()
			JOY_BUTTON_A: _more()
			JOY_BUTTON_DPAD_LEFT,JOY_BUTTON_LEFT_SHOULDER: _select(selected-1)
			JOY_BUTTON_DPAD_RIGHT,JOY_BUTTON_RIGHT_SHOULDER: _select(selected+1)
	elif event is InputEventKey:
		match event.keycode:
			KEY_ESCAPE,KEY_TAB: closed.emit()
			KEY_ENTER,KEY_KP_ENTER,KEY_SPACE: _more()
			KEY_LEFT,KEY_A: _select(selected-1)
			KEY_RIGHT,KEY_D: _select(selected+1)
