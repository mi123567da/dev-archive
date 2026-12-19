extends RefCounted
const GATE_WIDTH_GAIN := 1.10
const SIGILS := preload("res://maps/lotus/sigils.gd")
const WISPS := preload("res://maps/lotus/wisps.gd")
const GRAPH := preload("res://maps/lotus/veins.gd")
const INK := Color("071a24")
const PEARL := Color("fff4da")
const GOLD := Color("ffda8e")
const CYAN := Color("99ffea")
const SHADE := Color("061822df")
const VERSE_CORE: float = 0.76
const LABELS := {"spawn":"华山山脚", "bow":"东峰弓台", "forge":"西峰炉庭", "underworld_portal":"幽冥归途", "soul":"幽冥魂台", "summit":"华山之巅"}
const TASKS := {"sun":"取弓", "fire":"铸斧", "soul":"寻魂", "summit":"劈山"}
const COLORS := {"jade":Color("8affd4"), "dawn":Color("ffe09b"), "kiln":Color("ffa976"), "abyss":Color("b9bfff"), "heaven":Color("fbffe2")}
var sigils := SIGILS.new()
var wisps := WISPS.new()
var ui: Font
var title: Font
var halo := GradientTexture2D.new()
var keys := {}
var default_dash := false
var _region := ""
var _shade := StyleBoxFlat.new()
var _focus := StyleBoxFlat.new()
var _room_tag := StyleBoxFlat.new()
var _tiny := StyleBoxFlat.new()
var _hint_plate: StyleBoxFlat = StyleBoxFlat.new()
var _verse_wash: GradientTexture2D = GradientTexture2D.new()
var _task_hidden := false

func setup(theme: Theme) -> void:
	ui = theme.default_font
	title = theme.get_font("font","JourneyHeading")
	for style: StyleBoxFlat in [_shade,_focus,_room_tag,_tiny]:
		style.bg_color = SHADE
		style.border_color = Color("76a5a665")
		style.set_border_width_all(1)
		style.set_corner_radius_all(8)
	_tiny.set_corner_radius_all(17)
	_focus.border_color = GOLD
	_focus.bg_color = Color("285054eb")
	_room_tag.bg_color = Color("091e2aea")
	_room_tag.border_color = Color("aa956c")
	_room_tag.border_width_left = 4
	_hint_plate.bg_color = Color("061822ca")
	_hint_plate.border_color = Color("92b6b633")
	_hint_plate.set_border_width_all(1)
	_hint_plate.set_corner_radius_all(8)
	var wash: Gradient = Gradient.new()
	wash.offsets = PackedFloat32Array([0.0,VERSE_CORE,0.90,1.0])
	wash.colors = PackedColorArray([Color.WHITE,Color.WHITE,Color(1,1,1,0.36),Color(1,1,1,0)])
	_verse_wash.gradient = wash
	_verse_wash.fill = GradientTexture2D.FILL_SQUARE
	_verse_wash.fill_from = Vector2(0.5,0.5)
	_verse_wash.fill_to = Vector2(1.0,0.5)
	_verse_wash.width = 256
	_verse_wash.height = 48
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0,0.1,0.32,0.60,1.0])
	gradient.colors = PackedColorArray([Color.WHITE,Color(1,1,1,0.68),Color(1,1,1,0.27),Color(1,1,1,0.08),Color(1,1,1,0.0)])
	halo.gradient = gradient
	halo.fill = GradientTexture2D.FILL_RADIAL
	halo.fill_from = Vector2(0.5,0.5)
	halo.fill_to = Vector2(1.0,0.5)
	halo.width = 160
	halo.height = 160

func controls(source: Node) -> void:
	for key in ["map","move_up","move_down","move_left","move_right","jump","sword","sprint","interact","axe_attack","shoot"]:
		keys[key] = String(source.prompt(key)).get_slice(" / ",0).get_slice("、",0).left(10)
	default_dash = source._joy_events.sprint.is_empty()
	if default_dash:
		for events: Array in source._joy_events.values():
			for event in events:
				if event is InputEventJoypadButton and event.button_index == JOY_BUTTON_RIGHT_SHOULDER:
					default_dash = false
	if source.active_device == "gamepad" and default_dash: keys.sprint = "RB"
	keys.pause = "Start" if source.active_device == "gamepad" else "Esc"

func load_region(art: String) -> void:
	if art == _region: return
	_region = art

func _light(c: CanvasItem, p: Vector2, sx: float, sy: float, tint: Color) -> void:
	var extent := Vector2(sx,sy)
	c.draw_texture_rect(halo,Rect2(p-extent,extent*2),false,tint)

func background(c: Node2D, h: Node2D) -> void:
	wisps.ambience(c,h.paint_clock,h.room,h.motor.velocity.x/840.0*h.scenery_rate)
	var anchor: String = GRAPH.ROOMS[h.room].anchor
	if not anchor.is_empty():
		var at: Vector2 = h.point("gate")
		_light(c,at-Vector2(0,79),146,171,Color(0.30,1.0,0.88,0.38))
		if h.room == "fern":
			c.draw_set_transform(at,0.0,Vector2(GATE_WIDTH_GAIN,0.89))
			sigils.draw_gate(c,Vector2.ZERO,anchor,h.paint_clock)
			c.draw_set_transform(Vector2.ZERO,0)
		else:
			sigils.draw_gate(c,at,anchor,h.paint_clock)
	for dir: Vector2i in h.portals:
		var edge: Dictionary = h.portals[dir]
		var foot: Vector2 = h.exit_at(dir)
		var alive: bool = not h.locked(edge) and not h.sealed(edge)
		if dir.y:
			sigils.draw_well(c,foot,dir.y < 0,alive,h.paint_clock)
		elif alive:
			_light(c,foot+Vector2(dir.x*45,-65),93,165,Color(0.47,0.93,1.0,0.47))
		if h.sealed(edge):
			# Leave the marker at its real location. When the player steps
			# across it, separate the silhouette from the bright sigil.
			sigils.draw_lotus(c,foot,"stone",not h.locked(edge),h.paint_clock)
			if absf(h.motor.pos.x-foot.x) < 63.0 and absf(h.motor.pos.y-foot.y) < 98.0:
				_light(c, h.motor.pos-Vector2(0,42), 74, 104, Color(INK,0.96))
		elif h.locked(edge):
			for j in 3:
				var rise := foot - Vector2(15*(j-1), 4)
				c.draw_line(rise,rise-Vector2(0,106-abs(j-1)*25),Color("83bdce87"),2.4,true)
				c.draw_circle(rise-Vector2(0,106-abs(j-1)*25),3.7,Color("bdeafb"),true,-1,true)

func _trail(c: Node2D, host: Node2D) -> void:
	var m: RefCounted = host.motor
	var p: Vector2 = m.pos - Vector2(0,42)
	if host.scenery_mode==0 and m.trail.size() >= 2:
		c.draw_polyline(m.trail,Color("83ffe144"),19.0,true)
		c.draw_polyline(m.trail,Color("cefff5b2"),3.4,true)
	if m.tether >= 0:
		var anchor: Vector2 = host._pin(host.stage.rings[m.tether])
		var palm := c.to_local(host.hero.hand_socket_global())
		c.draw_line(palm,anchor,Color("ffde8188"),7.0,true)
		c.draw_line(palm,anchor,Color("fff6cf"),1.8,true)
		_light(c,palm,17,17,Color(1.0,0.83,0.43,0.84))
	if m.plunge and m.floor_id < 0 and m.tether < 0:
		for side in [-1,1]:
			var arc := PackedVector2Array()
			for j in 13:
				arc.append(p+Vector2(side*(j*5.5),-13-2*j+sin(j*0.44+host.paint_clock*4.0)*5.0))
			c.draw_polyline(arc,Color("a2fdfcc6"),3.3,true)
	if m.swing > 0 or m.heavy > 0:
		var heavy: bool = m.heavy > 0
		var progress: float = 1.0 - (m.heavy / 0.52 if heavy else m.swing / 0.36)
		var alpha := sin(progress * PI)
		var arc_color := GOLD if heavy else CYAN
		var radius := 83.0 if heavy else 70.0
		var angle := lerpf(-2.7,1.23,smoothstep(0,0.7,progress))
		var start := angle if m.facing > 0 else PI-angle
		var length: float = 1.6 * m.facing
		c.draw_arc(p,radius,start-length,start,21,Color(arc_color,alpha*0.21),18,true)
		c.draw_arc(p,radius+6,start-length,start,21,Color(arc_color,alpha*0.82),3,true)
		# A tether can interrupt the pose before the hit arc finishes. Keep
		# the hit feedback, but never project a second handle from its rope.
		if m.tether < 0 and not host.hero.ink.carry_arc and host.hero.ink.painting not in ["sword","axe","line","hurt"]:
			var end := p+Vector2.from_angle(start)*radius
			var grip := c.to_local(host.hero.hand_socket_global())
			c.draw_line(grip,end,Color("533d36"),5.7,true)
			c.draw_line(grip,end,Color(PEARL,0.93),2.4,true)
			if heavy:
				var normal := Vector2.from_angle(start+PI*0.5)
				c.draw_colored_polygon(PackedVector2Array([end-13*normal,end+normal*18,end+Vector2.from_angle(start)*18+normal*14,end+Vector2.from_angle(start)*9-normal*7]),GOLD)
	if m.floor_id >= 0: _light(c,m.pos,41,6,Color(0.0,0.05,0.08,0.86))
	_light(c,p,76,91,Color(0.92,0.97,0.95,0.44))
	_light(c,p,49,72,Color(0.018,0.048,0.079,0.94))

func foreground(c: Node2D, h: Node2D) -> void:
	for thorn in h.stage.get("thorns",[]): sigils.draw_thorns(c,thorn[0],thorn[1],thorn[2])
	for spring in h.stage.get("springs",[]): sigils.draw_lotus(c,h._pin(spring),"spring",true,h.paint_clock)
	var gem:Vector2=h.point("seed")
	var set_in_ring:=false
	var sway:=4.0*sin(2.4*h.paint_clock)
	if h.flags.bow:
		var rings: Array = h.stage.get("rings",[])
		for i in rings.size():
			var pin:Vector2=h._pin(rings[i])
			sigils.draw_lotus(c,pin,"ring",h.motor.ready_hook==i,h.paint_clock)
			# Keep the rope anchor exact. A very close seed is inset in the
			# open center; at a tangent, clear both painted silhouettes.
			var gap:=pin.distance_to(gem)
			if gap<20.0:
				set_in_ring=true
				gem=pin
				sway=0.0
			elif gap<47.0:
				gem=pin+pin.direction_to(gem)*47.0
				sway*=.36
	if h.room not in h.seeds:
		gem.y+=sway
		_light(c,gem,49,49,Color(1.0,0.78,0.35,0.42 if set_in_ring else 0.58))
		sigils.draw_lotus(c,gem,"inset_seed" if set_in_ring else "seed",true,h.paint_clock)
	for foe: Dictionary in h.foes:
		if foe.gone and foe.hurt <= 0.0: continue
		var gap: float = h.motor.pos.distance_to(foe.pos+Vector2(0,39))
		wisps.spirit(c,foe.pos,h.paint_clock,_region,1.0-smoothstep(45,180,gap),foe.hurt)
	for burst: Dictionary in h.bursts:
		if h.scenery_mode==2: break
		var ratio: float = 1.0 - burst.age / 0.58
		c.draw_line(burst.p,burst.p-burst.v*0.048,Color(burst.color,ratio),2.6*ratio,true)
	if h.gate_time > 0.0 and h.scenery_mode<2:
		var pct: float = h.gate_time/0.65
		c.draw_arc(h.gate_flash,110*(1.0-pct),0,TAU,55,Color(GOLD,pct),3.5*pct,true)
	_trail(c,h)
	_footing(c, h)

func _label(c: CanvasItem, text: String, box: Rect2, size: int, color: Color, header := false, align := HORIZONTAL_ALIGNMENT_CENTER, outline: Color = Color("061319ca")) -> void:
	var font: Font = title if header else ui
	var pt := size
	var width := font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,pt).x
	if width > box.size.x: pt = maxi(13,floori(pt*box.size.x/width))
	var base := Vector2(box.position.x,box.get_center().y+(font.get_ascent(pt)-font.get_descent(pt))*0.5).round()
	c.draw_string_outline(font,base,text,align,box.size.x,pt,4,outline)
	c.draw_string(font,base,text,align,box.size.x,pt,color)

func _door_name(h: Node2D, entry: Dictionary) -> String:
	var name: String = GRAPH.ROOMS[entry.key].name
	if not h.show_route: return name
	if h.sealed(entry): return "劈石·" + name
	if h.target == entry.key: return "主线·" + name
	if GRAPH.ROOMS[entry.key].anchor == h.home: return "入口·" + name
	if entry.key not in h.seen: return "岔路·" + name
	if entry.key not in h.seeds: return "采莲·" + name
	return name

func _direction(c: CanvasItem, h: Node2D, dir: Vector2i) -> void:
	var entry: Dictionary = h.portals[dir]
	var near: bool = h.near(dir)
	var main: bool = h.target == entry.key
	if h.locked(entry): return
	var border := GOLD if main else CYAN
	var p: Vector2 = h.exit_at(dir)
	var side: bool = dir.x != 0
	var center := Vector2(84 if dir.x < 0 else 1196,p.y-137) if side else Vector2(p.x,maxf(101.0,p.y-108.0))
	if not side and dir.y > 0: center = Vector2(p.x,minf(623,p.y+37))
	if dir.y <= 0 or h.motor.pos.y > p.y:
		center = _clear_nameplate(center, h.motor.pos, side)
	var alpha := 1.0 if main or near else 0.76
	var radius := 11.0 if main else 8.0
	var toward := Vector2(dir)
	var orth := Vector2(-dir.y,dir.x)
	var mark := center + toward * (70.0 if side else 24.0)
	if main: mark += toward * (2.5*sin(4*h.paint_clock))
	var box := Rect2(center-Vector2(59,16),Vector2(118,32))
	c.draw_style_box(_tiny,box)
	_label(c,_door_name(h,entry),box,17,Color(border,alpha))
	c.draw_polyline(PackedVector2Array([mark-orth*radius*0.63,mark+toward*radius*0.63,mark+orth*radius*0.63]),Color(border,alpha),2.8,true)

func return_hint(h: Node2D) -> String:
	return "%s 暂停可回%s" % [keys.pause,LABELS[h.home]]

func _hint(h: Node2D) -> String:
	if h.needs_landing(Vector2i.UP) and (h.near(Vector2i.UP) or h.motor.pos.y < h.point("up").y):
		return "先落到上层风井台"
	if h.show_route and h.room == "sun" and h.goal == "sun" and h.motor.floor_id == 3:
		var back: String = "    %s 回鸣泉崖" % keys.interact if h.near(Vector2i.DOWN) else ""
		return "向左跳，快到最高处再跳一次" + back
	if h.near_gate():
		if h.room == "fern" and h.room not in h.seeds and absf(h.motor.pos.x-170.0)<52.0:
			return "向右高跳采莲    %s 出古道回山脚" % keys.interact
		if h.room == "fern" and not h.flags.bow:
			return "向右过沟按两次 %s    %s 出古道回山脚" % [keys.jump,keys.interact]
		return "%s  ·  出古道，前往%s" % [keys.interact,LABELS[GRAPH.ROOMS[h.room].anchor]]
	for dir: Vector2i in h.portals:
		if not h.near(dir): continue
		var door: Dictionary = h.portals[dir]
		var side: String = {Vector2i.DOWN:"下方",Vector2i.UP:"上方",Vector2i.LEFT:"左侧",Vector2i.RIGHT:"右侧"}.get(dir,"")
		if h.locked(door):
			return "%s去%s  ·  需%s" % [side,GRAPH.ROOMS[door.key].name,GRAPH.GATE_TITLES[door.need]]
		if h.sealed(door):
			return "%s  ·  站稳按 %s 劈石" % ["面向"+side if dir.x else side+"封石",keys.axe_attack]
		var move: String = keys.move_up if dir.y < 0 else keys.move_down
		if dir.x: move = "向左走" if dir.x < 0 else "向右走"
		return "%s    %s / %s 通行" % [_door_name(h,door),move,keys.interact]
	if h.room=="falls" and h.target=="sun" and h.motor.floor_id==2:
		var offset: float = h.stage.springs[0][0] - h.motor.pos.x
		if absf(offset) >= 53.0: return "向%s走到青莲上" % ("右" if offset > 0 else "左")
		return "向左高跳    松左按 %s 收力    上台后按 %s" % [keys.move_down,keys.move_up]
	if h.show_route and h.room == "bridge" and not h.foes[1].gone and h.motor.pos.x <= h.ground[1][0]+h.ground[1][2]:
		return "面向山灵按 %s 挥剑，也可连跳越过" % keys.sword
	if h.fade > 0.0: return h.note
	if h.motor.ready_hook >= 0: return "%s 牵星飞渡     %s 蓄力松手射箭     %s 空中冲刺" % [keys.interact,keys.shoot,keys.sprint]
	if h.room == "fern" or h.room == "brook":
		return "%s / %s 移动      %s 连按两次二段跳      %s 冲刺      %s 挥剑" % [keys.move_left,keys.move_right,keys.jump,keys.sprint,keys.sword]
	if h.flags.soul: return "按住 %s 滑翔       %s 冲刺       %s 查看莲灯图" % [keys.jump,keys.sprint,keys.map]
	return "站上青莲按 %s 高跳     %s + %s 下穿     %s 挥剑" % [keys.jump,keys.move_down,keys.jump,keys.sword]

func _draw_verse(canvas: CanvasItem, text: String, alpha: float, h: Node2D) -> void:
	var box: Rect2 = Rect2(245,601,790,39)
	if h.show_route and h.room == "brook" and not h.locked(h.portals[Vector2i.DOWN]):
		box = Rect2(169,601,361,39)
	var width: float = minf(box.size.x,title.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,20).x)
	var half_width: float = ceilf((width*0.5+8.0)/VERSE_CORE)
	var extent: Vector2 = Vector2(half_width,21.5)
	canvas.draw_texture_rect(_verse_wash,Rect2(box.get_center()-extent,extent*2.0),false,Color(INK,0.80*alpha))
	_label(canvas,text,box,20,Color(GOLD,alpha),true,HORIZONTAL_ALIGNMENT_CENTER,Color(INK,0.78*alpha))

func overlay(c: CanvasItem, h: Node2D) -> void:
	var theme: Color = COLORS[_region]
	if h.show_route:
		for dir: Vector2i in h.portals: _direction(c,h,dir)
	var info: String = "F9 " + str(["常景","弱动效","静景"][h.scenery_mode])
	if h.allow_guide: info+="  G "+("隐" if h.show_route else "显")
	var strip:=Rect2(846,22,142,36)
	c.draw_style_box(_tiny,strip)
	_label(c,info,strip.grow(-2),15,PEARL)
	var tag := Rect2(21,18,305,63)
	c.draw_style_box(_room_tag,tag)
	_label(c,GRAPH.ROOMS[h.room].name,Rect2(34,25,110,46),26,theme,true)
	c.draw_line(Vector2(154,31),Vector2(154,68),Color("daab639a"),1,true)
	_label(c,"足迹  %d / 17" % h.seen.size(),Rect2(166,23,141,24),16,PEARL)
	_label(c,"莲种  %d / 17" % h.seeds.size(),Rect2(166,48,141,24),16,GOLD)
	var task := Rect2(442,20,396,40)
	var body := Rect2(h.motor.pos - Vector2(42,90),Vector2(84,90))
	var keep_clear: bool = _task_hidden and h.motor.floor_id < 0
	_task_hidden = body.intersects(task.grow(20.0) if keep_clear else task)
	if h.show_route and not _task_hidden:
		var hint: String
		if h.goal.is_empty():
			var side_task: String = "本室莲种未拾" if h.room not in h.seeds else keys.map+" 查莲种"
			if h.seeds.size() == GRAPH.ROOMS.size(): side_task = "莲种已集齐"
			hint = side_task + "  ·  " + return_hint(h)
		elif h.target.is_empty():
			hint = "此路未通  ·  " + return_hint(h)
		elif h.room == h.goal:
			var delta_x: float = h.point("gate").x - h.motor.pos.x
			var where := "" if h.near_gate() or absf(delta_x) < 75 else ("左侧" if delta_x < 0 else "右侧")
			hint = where + "灯龛出古道  ·  " + LABELS[GRAPH.ROOMS[h.room].anchor] + TASKS[h.goal]
		else:
			for direction: Vector2i in h.portals:
				var edge: Dictionary = h.portals[direction]
				if edge.key != h.target: continue
				var where: String = {Vector2i.LEFT:"向左",Vector2i.RIGHT:"向右",Vector2i.UP:"向上",Vector2i.DOWN:"向下"}.get(direction,"")
				var to_room: String = GRAPH.ROOMS[h.target].name
				var via: String = "劈石至" if h.sealed(edge) else "至"
				hint = TASKS[h.goal] + "  ·  " + where + via + to_room
				if h.target != h.goal:
					hint += "  ·  终点 " + GRAPH.ROOMS[h.goal].name
				break
		c.draw_style_box(_tiny,task)
		_label(c,hint,task,19,GOLD)
	c.draw_style_box(_shade,h.MAP_RECT)
	c.draw_style_box(_shade,h.BACK_RECT)
	_label(c,keys.map+"  莲灯图",h.MAP_RECT.grow(-6),17,PEARL)
	_label(c,keys.pause+"  暂停",h.BACK_RECT.grow(-4),17,PEARL)
	var line: String = _hint(h)
	var verse_alpha: float = 0.0
	if h.fade > 0.0 and h.note != line and h.intro < 3.2 and not h.note.is_empty():
		verse_alpha = clampf(h.fade*2.5,0.0,1.0)
		_draw_verse(c,h.note,verse_alpha,h)
	var half: float = minf(550.0,ceilf(ui.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,19).x*0.5)+20.0)
	var band: Rect2 = Rect2(640-half,654,half*2,39)
	c.draw_style_box(_hint_plate,band)
	var hint_color: Color = Color("e1e8df").lerp(Color("c2d3ce"),verse_alpha)
	_label(c,line,band.grow(-7),19,hint_color)
	if h.mode == "pause": _pause(c,h)
	if h.warp > 0:
		c.draw_rect(Rect2(0,0,1280,720),Color(INK,1.0-smoothstep(0.015,0.20,absf(h.warp-0.2))))

func _pause(c: CanvasItem, h: Node2D) -> void:
	c.draw_rect(Rect2(0,0,1280,720),Color("030c16bc"))
	c.draw_style_box(_room_tag,Rect2(292,144,696,427))
	_label(c,"莲 灯 古 道",Rect2(312,173,656,60),38,GOLD,true)
	_label(c,h.stage.verse,Rect2(337,245,606,42),21,CYAN,true)
	_label(c,"青莲可跃高   ·   风井通上下   ·   灯龛回华山",Rect2(315,305,650,36),20,PEARL)
	_label(c,"%s 二段跳      %s 冲刺      %s 射箭      %s 破石      %s 莲灯图" % [keys.jump,keys.sprint,keys.shoot,keys.axe_attack,keys.map],Rect2(322,350,636,31),17,PEARL)
	var reward := "集齐六枚莲种，可在空中多跳一次"
	if h.seeds.size() >= 6: reward = "三段跳已解锁  ·  十二枚莲种可解锁穿刺冲刺"
	if h.seeds.size() >= 12: reward = "三段跳与穿刺冲刺已解锁"
	if h.seeds.size() == 17: reward = "莲灯圆满  ·  一山一水，皆是归途"
	_label(c,reward,Rect2(318,394,644,35),18,GOLD)
	for i in 2:
		var rect: Rect2 = h.PLAY_RECT if i == 0 else h.EXIT_RECT
		c.draw_style_box(_focus if h.picked == i else _shade,rect)
		_label(c,"继续探索" if i == 0 else "回到" + LABELS[h.home],rect,21,PEARL)
	_label(c,"已发现的房间可在莲灯图上直接返回",Rect2(310,522,660,31),16,Color("a8c5ca"))

# 08: side labels stay on the same edge but slide out of the player's silhouette.
static func _clear_nameplate(at: Vector2, feet: Vector2, side: bool) -> Vector2:
	var dx: float = absf(at.x - feet.x)
	# Keep the sign on the exit's side. Sliding it through the player
	# from right to left can obscure both the body and the direction mark.
	if side:
		var proximity := 1.0-smoothstep(106,261,dx)
		# Stop below the exit ledge before the falling player reaches it.
		at.y += maxf(0.0, minf(maxf(at.y+183.0,feet.y+46.0),622.0)-at.y) * proximity
		return at
	if dx > 129.0 or at.y < feet.y - 148.0 or at.y > feet.y + 64.0: return at
	var w: float = (1.0-smoothstep(94,129,dx)) * smoothstep(-64,-23,feet.y-at.y) * (1.0-smoothstep(111,148,feet.y-at.y))
	at.x = clampf(at.x + (149.0 if at.x < 640.0 else -149.0)*w, 96.0,1184.0)
	return at

# The shadow marks the true ledge directly below the soles. It is not a
# jump prediction. Never project on the ledge currently being dropped through.
static func _below(ground: Array, pos: Vector2, skip: int) -> int:
	var found: int = -1
	var closest: float = 900.0
	for i: int in ground.size():
		var slab: Array = ground[i]
		if i == skip or pos.x < slab[0] or pos.x > slab[0] + slab[2]: continue
		var delta: float = float(slab[1]) - pos.y
		if delta < -0.01 or delta >= closest: continue
		closest = delta
		found = i
	return found

func _footing(c: Node2D, h: Node2D) -> void:
	var m = h.motor
	var p: Vector2 = m.pos
	var on_land: bool = m.floor_id >= 0
	if not on_land and (m.velocity.y < -110 or m.tether >= 0 or m.dash > 0): return
	var idx: int = m.floor_id if on_land else _below(h.ground, p, m.jump_lock)
	if idx < 0:
		_gap_edges(c,h,p)
		return
	var shelf: Array = h.ground[idx]
	var y: float = float(shelf[1])
	var left: float = maxf(float(shelf[0])+1,1.0)
	var right: float = minf(float(shelf[0]+shelf[2])-1,1279.0)
	if right <= left: return
	var x: float = clampf(p.x, left, right)
	var danger := false
	for thorn: Array in h.stage.get("thorns",[]):
		if absf(thorn[1]-y) < 3 and x >= thorn[0]-12 and x <= thorn[0]+thorn[2]+12:
			danger = true
	var tint: Color = Color("ff997d") if danger else CYAN
	var radius: float = 15.0 if on_land else 30.0
	var a := Vector2(maxf(left,x-radius),y)
	var b := Vector2(minf(right,x+radius),y)
	# A safe highlight must not extend over a neighboring spike.
	if not danger:
		for thorn: Array in h.stage.get("thorns",[]):
			if absf(thorn[1]-y)>3:continue
			if x<thorn[0]:b.x=minf(b.x,thorn[0]-8)
			elif x>thorn[0]+thorn[2]:a.x=maxf(a.x,thorn[0]+thorn[2]+8)
	c.draw_line(a,b,Color(INK,0.88),5,true)
	c.draw_line(a,b,Color(tint,0.98),3.1,true)
	if not on_land:
		_light(c,Vector2(x,y-1),29,8,Color(tint,0.48))
		if danger:
			var cross:=Vector2(x,y-32)
			for sign_x in [-1.0,1.0]:
				var slope:=Vector2(6.0*sign_x,6.0)
				c.draw_line(cross-slope,cross+slope,INK,6,true)
				c.draw_line(cross-slope,cross+slope,Color("ffb393"),3,true)
			return
		var v := Vector2(x,y-7)
		var arrow := PackedVector2Array([v+Vector2(-6,-5),v,v+Vector2(6,-5)])
		c.draw_polyline(arrow, INK, 5, true)
		c.draw_polyline(arrow, tint, 2.5, true)

# No floor below the player. Mark the actual stone lips on either side.
# This never draws a shadow or an arrow at the player's x position.
static func _banks(ground: Array, foot: Vector2, skip: int) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for side in [-1,1]:
		var score := INF
		var best := Vector2.INF
		for i: int in ground.size():
			if i == skip: continue
			var slab: Array = ground[i]
			var edge: float = float(slab[0]+slab[2]) if side < 0 else float(slab[0])
			var dx: float = (edge-foot.x)*side
			var dy: float = slab[1]-foot.y
			if dx < 3 or dx > 180 or dy < -6 or dy > 300 or edge < 0 or edge > 1280: continue
			var w: float = dx + absf(dy) * 0.22
			if w < score:
				score = w
				best = Vector2(edge,slab[1])
		if best.is_finite(): result.append(best)
	return result

func _gap_edges(c: Node2D, h: Node2D, p: Vector2) -> void:
	var lip: Array[Vector2] = _banks(h.ground,p,h.motor.jump_lock)
	for start: Vector2 in lip:
		var side: float = signf(start.x-p.x)
		var end: Vector2 = start + Vector2(34*side,0)
		var blocked := false
		for thorn: Array in h.stage.get("thorns",[]):
			if absf(thorn[1]-start.y) < 5 and maxf(start.x,end.x) >= thorn[0]-8 and minf(start.x,end.x) <= thorn[0]+thorn[2]+8:
				blocked = true
		var tint := Color("ff997d") if blocked else CYAN
		var line := PackedVector2Array([start+Vector2(0,10),start,end])
		c.draw_polyline(line,INK,6,true)
		c.draw_polyline(line,tint,2.7,true)
		_light(c,start,19.0,12.0,Color(tint,0.63))
	var flank: float = 15.0 + 2.0*sin(h.paint_clock*6.0)
	for j in [-1,1]:
		var centre := p+Vector2(flank*j,7)
		c.draw_line(centre-Vector2(3*j,12),centre+Vector2(0,4),Color(INK,0.90),3.5,true)
		c.draw_line(centre-Vector2(3*j,12),centre+Vector2(0,4),Color(PEARL,0.92),1.65,true)
