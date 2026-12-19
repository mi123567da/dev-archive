extends Node2D

const PAPER = Color("f5f2df")
const GOLD = Color("ffdb95")
const JADE = Color("9cefe2")
const DIM = Color("b1c9d6")
const INK = Color("071726")
const CORAL = Color("ff9986")
const SAVE_PATH = "user://journey.cfg"
const FONT_SHADOW = Color(0.015, 0.04, 0.11, 0.83)
const SEC = 0.24
const NUMERALS = ["壹","贰","叁","肆","伍","陆","柒","捌"]
var stages: Array = preload("res://levels.gd").all()
var run = preload("res://run.gd").new()
var board = preload("res://board.gd").new()
var sound = preload("res://music.gd").new()
var brush := SystemFont.new()
var sans := SystemFont.new()
var save := ConfigFile.new()
var best := PackedInt32Array()
var page := "title"
var chosen := 0
var unlocked := 0
var stage := 0
var t := 0.0
var pointer := Vector2(640,360)
var shot: Dictionary = {}
var age := 10.0
var aiming := false
var muted := false
var message := ""
var note_time := 0.0
var result_time := 0.0
var show_guide := false
var pressed := ""
var actions: Dictionary = {}
var revealed := 0
var guide_point := Vector2(-1,-1)
var _saved := true

func _ready() -> void:
	brush.font_names = PackedStringArray(["KaiTi", "STKaiti", "SimSun", "Microsoft YaHei"])
	sans.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "SimHei"])
	best.resize(stages.size())
	if save.load(SAVE_PATH) == OK:
		for i in stages.size():
			best[i] = maxi(0, int(save.get_value("best",str(i),0)))
			if best[i] > 0:
				unlocked = mini(i+1,stages.size()-1)
		muted = save.get_value("audio","off",false) == true
	chosen = unlocked
	sound.set_muted(muted)
	add_child(sound)
	pointer = get_viewport().get_mouse_position()

func _store() -> void:
	save.set_value("audio","off",muted)
	for i in stages.size():
		save.set_value("best",str(i),best[i])
	_saved = save.save(SAVE_PATH) == OK

func _change(next: String) -> void:
	page = next
	actions.clear()
	pressed = ""
	aiming = false
	result_time = 0.0
	note_time = 0.0
	queue_redraw()

func _start(i: int) -> void:
	stage = i
	chosen = i
	run.reset(stages[i])
	shot = {}
	age = 10.0
	show_guide = false
	revealed = 0
	_change("play")
	sound.play("tap")

func _note(text: String) -> void:
	message = text
	note_time = 1.7

func _aim_point(target: Vector2) -> Vector2:
	if show_guide and guide_point.x >= 0 and target.distance_squared_to(guide_point) <= 20.0 * 20.0:
		return guide_point
	return target

func _send(target: Vector2) -> void:
	var origin: Vector2 = run.pos
	var step: Dictionary = run.commit(_aim_point(target))
	if not step.valid:
		_note("朱印挡路，换个落点" if step.blocked else "再瞄远一些")
		sound.play("deny")
		return
	shot = step
	shot["from"] = origin
	age = 0.0
	show_guide = false
	note_time = 0.0
	revealed = 0
	sound.play("dash")

func _finish_step() -> void:
	if run.won:
		if best[stage] == 0 or run.used < best[stage]:
			best[stage] = run.used
		unlocked = maxi(unlocked,mini(stages.size()-1,stage+1))
		_store()
		sound.play("end" if stage == stages.size()-1 else "win")
		_change("ending" if stage == stages.size()-1 else "clear")
	elif run.failed:
		sound.play("fail")
		_change("lost")
	elif run.gold.is_empty():
		_note("月门已开，落入光圈")
	elif not shot.lights.is_empty():
		_note("借得灯火  ·  返还 %d 刀" % shot.lights.size())
	elif shot.hits.size() > 1:
		_note("一刀破 %d 印" % shot.hits.size())

func _undo() -> void:
	if age < SEC or not run.undo():
		return
	shot = {}
	age = 10.0
	show_guide = false
	_change("play")
	sound.play("undo")

func _guide() -> void:
	show_guide = not show_guide
	if not show_guide:
		note_time = 0.0
		return
	var route: Array = stages[stage].solution
	var on_route: bool = run.used < route.size()
	for i in run.used:
		if i >= route.size() or run.path[i+1].distance_to(route[i]) > 18:
			on_route = false
			break
	guide_point = route[run.used] if on_route else Vector2(-1,-1)
	if not on_route:
		show_guide = false
		_note("已偏离路线，可按 Z 撤步或 R 重来")
	else:
		_note("将这一刀停在引路环上")

func _process(delta:float) -> void:
	t += delta
	result_time += delta
	note_time -= delta
	var before := age
	age += delta
	if page == "play" and before < SEC and not shot.is_empty():
		var a: Vector2 = shot["from"]
		var travel: float = a.distance_to(shot.end) * minf(1.0,age/0.23)
		var k := 0
		for group in [shot.hits,shot.lights]:
			for p: Vector2 in group:
				if (revealed & (1 << k)) == 0 and travel + 33.0 >= a.distance_to(p):
					sound.play("chime" if group == shot.lights else "crack")
					revealed |= 1 << k
				k += 1
		if age >= SEC:
			_finish_step()
	queue_redraw()

func _notification(what:int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		aiming = false
		pressed = ""

func _hover(p:Vector2) -> String:
	for key in actions:
		if actions[key].has_point(p):
			return key
	return ""

func _act(key: String) -> void:
	match key:
		"advance": _start(stage+1)
		"start": _start(chosen)
		"retry": _start(stage)
		"undo": _undo()
		"map":
			chosen = unlocked
			_change("select")
		"title":
			chosen = unlocked
			_change("title")
		"pause": _change("pause")
		"back": _change("play")
		"hint": _guide()
		"mute":
			muted = not muted
			sound.set_muted(muted)
			_store()
		"exit": get_tree().quit()
		_:
			if key.begins_with("stage-"):
				_start(key.trim_prefix("stage-").to_int())

func _input(e:InputEvent) -> void:
	if e is InputEventMouseMotion:
		pointer = e.position
		return
	if e is InputEventKey and e.pressed and not e.echo:
		var key: int = e.keycode
		if key == KEY_F11:
			var window := get_window()
			window.mode = Window.MODE_WINDOWED if window.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
			return
		if key == KEY_M:
			_act("mute")
			return
		if page == "play" and age < SEC:
			return
		if key == KEY_ESCAPE:
			if aiming: aiming = false
			elif page == "pause": _act("back")
			elif page == "play": _act("pause")
			elif page != "title": _act("title")
		elif key == KEY_R and page in ["lost","play","clear","pause","ending"]: _act("retry")
		elif key == KEY_Z and page in ["lost","play"]: _undo()
		elif key == KEY_H and page == "play": _guide()
		elif key == KEY_TAB and page == "title": _act("map")
		elif page == "select" and key in [KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN]:
			var offset: int = {KEY_LEFT:-1,KEY_RIGHT:1,KEY_UP:-4,KEY_DOWN:4}[key]
			chosen = clampi(chosen+offset,0,unlocked)
		elif key in [KEY_ENTER,KEY_SPACE,KEY_KP_ENTER]:
			match page:
				"title","select": _act("start")
				"clear": _act("advance")
				"ending": _act("map")
				"pause": _act("back")
				"lost": _act("retry")
		return
	if not e is InputEventMouseButton:
		return
	pointer = e.position
	if e.button_index == MOUSE_BUTTON_RIGHT and e.pressed:
		if aiming: aiming = false
		elif page in ["play","lost"]: _undo()
		return
	if e.button_index != MOUSE_BUTTON_LEFT or (page == "play" and age < SEC): return
	if e.pressed:
		pressed = _hover(pointer)
		if pressed.is_empty() and page == "play" and Rect2(0,91,1280,548).has_point(pointer):
			aiming = true
			sound.play("aim")
	elif aiming:
		aiming = false
		if _hover(pointer).is_empty(): _send(pointer)
	else:
		var key := _hover(pointer)
		if key != "" and key == pressed: _act(key)
		pressed = ""

func _label(text:String, x:float, y:float, sz:int, color:Color=PAPER, align:float=0.0, ink:bool=false) -> void:
	var font: Font = brush if ink else sans
	var start := Vector2(roundf(x - align*font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x),y)
	draw_string(font,start+Vector2(1,2),text,HORIZONTAL_ALIGNMENT_LEFT,-1,sz,FONT_SHADOW)
	draw_string(font,start,text,HORIZONTAL_ALIGNMENT_LEFT,-1,sz,color)

func _plate(r:Rect2, bg:Color, edge:Color) -> void:
	var points := PackedVector2Array([r.position+Vector2(8,0),Vector2(r.end.x-8,r.position.y), Vector2(r.end.x,r.position.y+8),r.end-Vector2(0,8),r.end-Vector2(8,0), Vector2(r.position.x+8,r.end.y),Vector2(r.position.x,r.end.y-8),r.position+Vector2(0,8)])
	draw_colored_polygon(points,bg)
	points.append(points[0])
	draw_polyline(points,edge,1.4,true)

func _btn(key:String,text:String,x:float,y:float,w:float,h:float,accent:bool=false,enabled:bool=true) -> void:
	var r := Rect2(x,y,w,h)
	if enabled: actions[key]=r
	var hot := enabled and r.has_point(pointer)
	var fg: Color = PAPER if hot else (GOLD if accent else DIM)
	var bg := Color("154750e8") if hot else (Color("113234e8") if accent else Color("08192bb8"))
	if not enabled: fg = Color("647988")
	_plate(r,bg,JADE if hot else Color(fg,0.82 if accent else 0.33))
	if accent:
		for pos in [x+12,x+w-12]:
			draw_circle(Vector2(pos,y+h/2),2.0,fg)
	var font_size := 22 if h>=52 else 17
	_label(text,x+w/2,y+h/2+font_size*0.36,font_size,fg,0.5,h>=52)

func _title() -> void:
	board.paint_menu(self,t)
	for i in 32:
		draw_rect(Rect2(0,0,780-i*22,720),Color(0.007,0.043,0.103,0.043))
	_label("华 山  ·  八 重 云 阙",115,154,21,GOLD,0,true)
	draw_line(Vector2(117,178),Vector2(499,178),Color(GOLD,0.55),1.0)
	_label("劈 山",104,311,129,PAPER,0,true)
	_plate(Rect2(425,206,59,114),Color("a23226"),GOLD)
	_label("逐",455,254,42,PAPER,0.5,true)
	_label("月",455,298,42,PAPER,0.5,true)
	_label("一刀开山，循灯归家。",117,372,30,PAPER,0,true)
	_btn("start",("继续  ·  " + stages[chosen].name) if best[0] else "踏 月 启 程",116,437,352,62,true)
	_btn("map","选择章节",116,516,168,46)
	_btn("exit","离开",300,516,168,46)
	_label("Enter  启程       F11  全屏       M  声音",119,650,17,DIM)
	_btn("mute","声音  关" if muted else "声音  开",1140,33,105,40)

func _select() -> void:
	draw_rect(Rect2(0,0,1280,720),Color(INK,0.45))
	_label("云 上 八 境",640,115,58,PAPER,0.5,true)
	_label("折返旧路，试试能否少用一刀。",640,164,20,GOLD,0.5)
	for i in stages.size():
		var x:float = 106+272*(i%4)
		var y:float = 213+167*floori(i/4.0)
		var rect := Rect2(x,y,248,146)
		var ok := i<=unlocked
		var active := ok and (i==chosen or rect.has_point(pointer))
		if ok: actions["stage-"+str(i)] = rect
		_plate(rect,Color("15354ced") if active else Color("061529dc"),GOLD if active else Color(DIM,0.38))
		_label("第 "+NUMERALS[i]+" 境",x+124,y+34,17,GOLD if ok else DIM,0.5,true)
		_label(stages[i].name if ok else "云雾未散",x+124,y+83,32,PAPER if ok else Color("718995"),0.5,true)
		var record: String = "最佳 %d 刀    目标 %d"%[best[i],stages[i].par] if best[i] else ("进入" if ok else "尚未解锁")
		_label(record,x+124,y+120,16,JADE if ok else DIM,0.5)
	_btn("title","返回",540,589,200,48)

func _hud() -> void:
	var l: Dictionary=stages[stage]
	draw_rect(Rect2(0,0,1280,85),Color(INK,0.82))
	draw_line(Vector2(32,85),Vector2(1248,85),Color(GOLD,0.32),1)
	_label("第 "+NUMERALS[stage]+" 境",38,36,17,GOLD,0,true)
	_label(l.name,36,68,27,PAPER,0,true)
	_label("余 刀",379,52,19,DIM,0,true)
	for i in run.moves:
		var o := Vector2(450+i*23,43)
		draw_line(o+Vector2(-5,14),o+Vector2(5,-14),GOLD,5,true)
	_label("镇山石   %d / %d"%[l.gold.size()-run.gold.size(),l.gold.size()],667,51,19,JADE,0.5)
	_label("目标  %d 刀"%l.par,847,51,18,DIM,0.5)
	_btn("hint","提示  H",925,22,98,42)
	_btn("undo","撤步  Z",1031,22,101,42,false,run.can_undo())
	_btn("pause","暂停",1140,22,101,42)
	draw_rect(Rect2(0,636,1280,84),Color(INK,0.86))
	_label(message if note_time>0 else l.hint,640,670,21,GOLD if note_time>0 else PAPER,0.5)
	_label("左键按住瞄准，松开出刀     ·     右键取消或撤步     ·     R 重来     ·     Esc 暂停",640,703,16,DIM,0.5)

func _result() -> void:
	var last := page=="ending"
	var victory := page in ["clear","ending"]
	var scale_alpha := smoothstep(0,0.35,result_time) if victory else 1.0
	draw_rect(Rect2(0,0,1280,720),Color(INK,(0.25 if last else 0.40)*scale_alpha))
	var title := "云开月明" if last else ("月门已开" if victory else ("刀意已尽" if page=="lost" else "暂 歇"))
	_plate(Rect2(344,155,592,410),Color("081c30ed"),Color(GOLD,0.75))
	_label("逐 月   ·   "+stages[stage].name,640,211,22,JADE,0.5,true)
	_label(title,640,294,60,GOLD if victory else PAPER,0.5,true)
	if victory:
		_label(stages[stage].verse,640,348,22,PAPER,0.5,true)
		_label("本境 %d 刀     最佳 %d 刀     目标 %d 刀"%[run.used,best[stage],stages[stage].par],640,391,18,DIM,0.5)
		_btn("map" if last else "advance","重游八境" if last else "下一境    Enter",434,435,235,56,true)
		_btn("title" if last else "retry","回到标题" if last else "重试   R",689,435,157,56)
	elif page=="lost":
		_label("停在月门光圈内，才算踏入下一境。" if run.gold.is_empty() else "还剩 %d 枚金石。试着让一刀穿过几枚。"%run.gold.size(),640,355,21,DIM,0.5)
		_btn("undo","回到上一步   Z",428,424,208,58,true)
		_btn("retry","重来    R",651,424,201,58)
	else:
		_label("穿金石，避朱印，借蓝灯，最后停在月门。",640,342,21,DIM,0.5)
		_btn("back","继续",428,383,210,52,true)
		_btn("retry","重来   R",654,383,198,52)
		_btn("mute","开启声音" if muted else "静音",428,453,210,46)
		_btn("title","回到标题",654,453,198,46)
	if not _saved: _label("进度未写入，请检查存档目录权限",640,536,16,CORAL,0.5)

func _draw() -> void:
	actions.clear()
	var finale := smoothstep(0,1.9,result_time) if page=="ending" else 0.0
	board.vista.backdrop(self,t,float(stage)/maxf(1,stages.size()-1) if page not in ["title","select"] else 0.0,pointer,finale)
	if page=="title": _title()
	elif page=="select": _select()
	else:
		if page != "ending": board.paint(self,run,t,_aim_point(pointer),aiming,age,shot,guide_point if show_guide else Vector2(-1,-1))
		if page=="play": _hud()
		else: _result()
