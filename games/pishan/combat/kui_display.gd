extends RefCounted

const ARENA := preload("res://combat/kui_arena.gd")
const BEAST := preload("res://combat/kui_spirit.gd")
const INK := Color("081923")
const NIGHT := Color("071522e8")
const PAPER := Color("fff8df")
const GOLD := Color("ffd685")
const GLOW := Color("ffecac")
const MINT := Color("79eee0")
const FAINT := Color("b5d3d8")
const RED := Color("ff8163")
const CINNABAR: Color = Color("ff6542")
const SEAL_INK: Color = Color("321321")
const SEAL_HEIGHT: float = 384.0
var _arena := ARENA.new()
var _beast := BEAST.new()
var _body: Font
var _head: Font
var _pad := false
var _instructions: String
var _shoot: String
var _jump: String
var _sword: String

var _seal_border: PackedVector2Array = PackedVector2Array([
	Vector2.ZERO, Vector2(0, 10 - SEAL_HEIGHT), Vector2(10, -SEAL_HEIGHT),
	Vector2(36, -SEAL_HEIGHT), Vector2(36, 14 - SEAL_HEIGHT),
	Vector2(16, 14 - SEAL_HEIGHT), Vector2(16, 7 - SEAL_HEIGHT), Vector2(28, 7 - SEAL_HEIGHT)
])
var _bolt_spine: PackedVector2Array = PackedVector2Array([
	Vector2(-34, -466), Vector2(-9, -405), Vector2(-17, -373), Vector2(14, -339),
	Vector2(4, -331), Vector2(24, -277), Vector2(-13, -219), Vector2(3, -214),
	Vector2(-23, -152), Vector2(-10, -134), Vector2(-14, -110), Vector2(12, -58),
	Vector2(4, -47), Vector2.ZERO
])
var _bolt_forks: Array[PackedVector2Array] = [
	PackedVector2Array([_bolt_spine[2], Vector2(-44, -354), Vector2(-39, -338),
			Vector2(-55, -328), Vector2(-67, -293)]),
	PackedVector2Array([_bolt_spine[5], Vector2(51, -254), Vector2(45, -241),
			Vector2(60, -221), Vector2(57, -197), Vector2(70, -177)]),
	PackedVector2Array([_bolt_spine[8], Vector2(-46, -136), Vector2(-43, -119),
			Vector2(-63, -94)]),
	PackedVector2Array([_bolt_spine[11], Vector2(35, -38), Vector2(31, -28),
			Vector2(55, -15), Vector2(62, 0)])
]

func setup(menu_theme: Theme) -> void:
	_body = menu_theme.default_font
	_head = menu_theme.get_font("font", "JourneyHeading")

func bind(bindings: Node) -> void:
	_pad = bindings.active_device == "gamepad"
	_shoot = bindings.prompt("shoot").get_slice(" / ", 0)
	_jump = bindings.prompt("jump").get_slice(" / ", 0)
	_sword = bindings.prompt("sword").get_slice(" / ", 0)
	var step := "左摇杆" if _pad else "%s  %s" % [bindings.prompt("move_left").get_slice(" / ", 0), bindings.prompt("move_right").get_slice(" / ", 0)]
	_instructions = "%s   移动　　　 %s   跳跃　　　 %s   反雷　　　 %s / 右键   蓄力" % [step, _jump, _sword, _shoot]

func _line(c: CanvasItem, value: String, x: float, y: float, width: float, px: int, color: Color, serif := false, align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	var face := _head if serif else _body
	var point := Vector2(x, y)
	var measured := face.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	if measured > width:
		px = maxi(12, floori(px * width / measured))
	c.draw_string_outline(face, point, value, align, width, px, 4, Color("041422b0"))
	c.draw_string(face, point, value, align, width, px, color)

func _diamond(c: CanvasItem, point: Vector2, r: float, color: Color) -> void:
	c.draw_colored_polygon(PackedVector2Array([point + Vector2.UP*r, point + Vector2.RIGHT*r, point + Vector2.DOWN*r, point + Vector2.LEFT*r]), color)

func _ray(c: CanvasItem, a: Vector2, b: Vector2, tint: Color, t: float) -> void:
	var points := PackedVector2Array([a])
	var normal := (b-a).normalized().orthogonal()
	for i in range(1, 15):
		points.append(a.lerp(b, i / 15.0) + normal * (sin(i * 91.31 + floorf(t * 29.0)) * 13.0))
	points.append(b)
	c.draw_polyline(points, Color(tint, 0.22), 22.0, true)
	c.draw_polyline(points, tint, 7.0, true)
	c.draw_polyline(points, PAPER, 2.6, true)

func _strike_seal(canvas: CanvasItem, foot: Vector2, radius: float, charge: float) -> void:
	var top_left: Vector2 = foot - Vector2(radius, SEAL_HEIGHT)
	canvas.draw_rect(Rect2(top_left, Vector2(radius * 2.0, SEAL_HEIGHT)), Color(CINNABAR, 0.09 + charge * 0.07))
	canvas.draw_set_transform(foot, 0.0, Vector2(1.0, 0.25))
	canvas.draw_circle(Vector2.ZERO, radius, Color(SEAL_INK, 0.76))
	canvas.draw_circle(Vector2.ZERO, radius - 4.0, Color(CINNABAR, 0.32 + charge * 0.18))
	canvas.draw_arc(Vector2.ZERO, radius - 4.0, 0.0, TAU, 64, CINNABAR, 8.0, true)
	var sweep: float = lerpf(0.08, PI * 0.5, charge)
	for side: int in 2:
		var angle: float = side * PI
		canvas.draw_arc(Vector2.ZERO, radius - 12.0, angle - sweep, angle + sweep, 32, GLOW, 5.0, true)
	for side: int in 2:
		var inward: float = 1.0 if side == 0 else -1.0
		var edge: Vector2 = foot - Vector2(inward * radius, 0.0)
		canvas.draw_set_transform(edge, 0.0, Vector2(inward, 1.0))
		canvas.draw_polyline(_seal_border, Color(SEAL_INK, 0.90), 7.0, true)
		canvas.draw_polyline(_seal_border, RED, 3.2, true)
		canvas.draw_line(_seal_border[-2], _seal_border[-1], GOLD, 2.5, true)
		canvas.draw_line(Vector2(0, -52), Vector2.ZERO, GLOW, 2.4, true)
		_diamond(canvas, Vector2.ZERO, 9.0, SEAL_INK)
		_diamond(canvas, Vector2.ZERO, 6.0, GOLD)
	canvas.draw_set_transform(Vector2.ZERO)

func _falling_bolt(canvas: CanvasItem, foot: Vector2, direction: float, remaining: float) -> void:
	canvas.draw_set_transform(foot, 0.0, Vector2(direction, 1.0))
	for fork: PackedVector2Array in _bolt_forks:
		canvas.draw_polyline(fork, Color(CINNABAR, 0.45 * remaining), 6.0, true)
		canvas.draw_polyline(fork, Color(GLOW, remaining), 2.0, true)
	canvas.draw_polyline(_bolt_spine, Color(CINNABAR, 0.12 + remaining * 0.16), 29.0, true)
	canvas.draw_polyline(_bolt_spine, CINNABAR, 7.0 + remaining * 7.0, true)
	canvas.draw_polyline(_bolt_spine, GOLD, 4.0 + remaining * 4.0, true)
	canvas.draw_polyline(_bolt_spine, PAPER, 2.0 + remaining * 2.0, true)
	canvas.draw_set_transform(foot, 0.0, Vector2(1.0, 0.24))
	canvas.draw_circle(Vector2.ZERO, 44.0, Color(RED, 0.48 * remaining))
	canvas.draw_circle(Vector2.ZERO, 9.0 + 18.0 * remaining, GLOW)
	canvas.draw_set_transform(Vector2.ZERO)

func stage(d) -> void:
	_arena.paint(d, d.clock, d.phase, d.flash)
	var p: Vector2 = d.hero_pos
	var floor_y: float = d.FLOOR_Y
	var shade := clampf(1.0 - (floor_y - p.y) / 230.0, 0.32, 1.0)
	d.draw_set_transform(Vector2(p.x, floor_y), 0, Vector2(1, 0.19))
	d.draw_circle(Vector2.ZERO, 58.0 * shade, Color(INK, 0.64 * shade))
	d.draw_set_transform(Vector2.ZERO)
	var core: Vector2 = d.core
	var glow := 0.5 + 0.5 * sin(d.clock * 5.0)
	if d.beat in ["tell_bolt", "bolt"]:
		var marks: PackedFloat32Array = d.x_marks
		var radius: float = d.STRIKE_RADIUS
		var striking: bool = d.beat == "bolt"
		var charge: float = 1.0 if striking else clampf(d.charge(), 0.0, 1.0)
		var remaining: float = clampf(d.timer / d.duration, 0.0, 1.0) if striking else 0.0
		for index: int in marks.size():
			var strike: Vector2 = Vector2(marks[index], floor_y)
			_strike_seal(d, strike, radius, charge)
			if striking:
				_falling_bolt(d, strike, 1.0 if index == 0 else -1.0, remaining)
			else:
				var tip: Vector2 = Vector2(strike.x, 210.0 + charge * 170.0)
				_diamond(d, tip, 16.0, SEAL_INK)
				_diamond(d, tip, 13.0, CINNABAR)
				_diamond(d, tip, 7.0, PAPER)
	if d.beat == "tell_wave":
		d.draw_rect(Rect2(50, floor_y - d.WAVE_HIT_HEIGHT, 853, d.WAVE_HIT_HEIGHT), Color(MINT, 0.07 + 0.12 * glow))
		for i in 11:
			var point := Vector2(895.0 - i * 74.0 - fposmod(d.clock * 200.0, 74), floor_y - 22)
			d.draw_polyline(PackedVector2Array([point+Vector2(15,-9),point,point+Vector2(15,9)]), Color(MINT,0.7), 3.0, true)
	if d.beat == "wave" and not d.wave_done:
		var wave := Vector2(d.wave_x, floor_y - 28)
		var reflect: bool = d.wave_in_reach()
		var color := GOLD if reflect else MINT
		for i in range(5, -1, -1):
			var r := 32.0 - 3.0 * i
			d.draw_arc(wave + Vector2(11*i, 0), r, 1.6, 4.68, 28, Color(color, 1.0 - i * 0.16), 6.0, true)
		d.draw_circle(wave, 29, Color(color,0.35))
		_diamond(d, wave, 19, PAPER)
		if reflect:
			_line(d, _sword, wave.x - 60.0, wave.y - 49, 120, 25, GOLD)
	_beast.paint(d, core, d.clock, d.phase, d.charge(), d.stagger, d.defeat)
	if d.mode in ["fight", "paused"]:
		if d.beat == "open":
			var r := 64.0 + 9.0 * glow
			d.draw_circle(core, r, Color(GOLD, 0.15))
			d.draw_arc(core, r, -PI/2, TAU * d.timer/d.duration - PI/2, 50, GLOW, 5.0, true)
			for j in 4:
				_diamond(d, core + Vector2.from_angle(j * PI/2 + d.clock) * (r + 11), 7, GLOW)
		else:
			d.draw_circle(core, 40, Color(INK,0.91))
			d.draw_arc(core, 40, 0, TAU, 36, MINT.lerp(PAPER, d.shield), 2.3 + 5.0*d.shield, true)
			_line(d, "封", core.x-30, core.y+11, 60, 31, MINT, true)
			if d.shield > 0:
				d.draw_arc(core, 52 + (1.0-d.shield)*50, 0, TAU, 44, Color(MINT,d.shield), 3.0, true)

func foreground(c: CanvasItem, d) -> void:
	for projectile in d.bolts:
		if projectile.has("velocity"):
			d.archery.render_arrow(c,projectile.pos,projectile.velocity,1.6)
			continue
		var from: Vector2 = projectile.from
		var to: Vector2 = d.core
		var h: float = projectile.time / 0.235
		var pos := from.lerp(to, h) - Vector2.UP * (4.0 * h * (h - 1.0) * 57.0)
		var tail := pos - (to - from).normalized() * 78.0
		if projectile.power == 4:
			_ray(c, tail, pos, GOLD, d.clock)
		else:
			c.draw_line(tail, pos, Color(GLOW,0.27), 9, true)
			c.draw_line(tail, pos, GLOW, 2.5, true)
		_diamond(c, pos, 6, PAPER)
	if d.swing > 0.24 and not d.archery.drawing and d.archery.release_time <= 0.0:
		var t: float = (0.52 - d.swing) / 0.28
		var a := -2.1 + t * 3.0
		var hand: Vector2 = d.hero_pos + Vector2(16, -69)
		c.draw_arc(hand, 93, a - 1.42, a, 24, Color(GLOW,0.48), 11.0, true)
		c.draw_arc(hand, 96, a - 1.5, a, 24, PAPER, 2.0, true)
		if d.hero.ink.painting!="sword":c.draw_line(hand, hand + Vector2.from_angle(a)*95, GLOW, 4.0, true)
	for burst in d.sparks:
		var t: float = burst.time / 0.54
		var tint := GLOW if burst.gold else RED
		for j in 13:
			var v := Vector2.from_angle(2.4*j) * (70.0 + j * 4.0)
			var p: Vector2 = burst.pos + v*(1.0 - (1.0-t)*(1.0-t)) + Vector2.DOWN*45.0*t*t
			c.draw_line(p, p - v.normalized()*(14 - 10*t), Color(tint,1.0 - t), 3.2, true)
	if d.mode in ["fight", "paused", "finish"]:
		_bars(c, d)
		if d.feedback_time > 0.0:
			var above: Vector2 = d.hero_pos - Vector2(0, 147)
			_line(c, d.feedback, clampf(above.x-88, 10, 1000), above.y, 176, 23, RED if d.invincible > 0 else GOLD, true)
	if d.mode in ["ready", "lost", "paused", "won"]: _menu(c, d)

func _bars(c: CanvasItem, d) -> void:
	c.draw_rect(Rect2(22, 19, 270, 72), NIGHT)
	_line(c, "沉  香", 42, 48, 86, 22, PAPER, true, HORIZONTAL_ALIGNMENT_LEFT)
	_line(c, "反雷  %d" % d.parries, 148, 48, 118, 17, MINT, false, HORIZONTAL_ALIGNMENT_RIGHT)
	for i in d.HEARTS:
		var p := Vector2(63.0 + i*47.0, 70.0)
		_diamond(c,p,11.0, GOLD if i < d.health else FAINT)
		_diamond(c,p,8.0, RED if i < d.health else INK)
	c.draw_rect(Rect2(322, 19, 791, 72), NIGHT)
	_line(c, "镇岳 · 夔牛", 343, 51, 211, 25, GOLD, true, HORIZONTAL_ALIGNMENT_LEFT)
	_line(c, "一重  ·  沉雷" if d.phase == 1 else "二重  ·  怒霆", 595, 50, 203, 18, MINT if d.phase == 1 else RED)
	_line(c, "%02d:%02d" % [floori(d.elapsed / 60.0), floori(d.elapsed) % 60], 931, 49, 159, 21, FAINT, false, HORIZONTAL_ALIGNMENT_RIGHT)
	c.draw_rect(Rect2(344, 66, 744, 9), Color("394553"))
	c.draw_rect(Rect2(344, 66, 744.0 * d.strength / d.TOTAL, 9), GOLD if d.phase == 1 else RED)
	_diamond(c, Vector2(716, 70.5), 7, PAPER)
	_button(c, d.PAUSE_BOX, "暂停  " + ("Start" if _pad else "Esc"), false, 17)
	var notice := ""
	var color := MINT
	match d.beat:
		"tell_wave": notice = "雷浪将至    等它靠近再跳"
		"wave": notice = "跳过雷浪    或按 %s 反击" % _sword if not d.wave_done else "凝神    等待破绽"
		"tell_bolt":
			notice = "落雷    横移离开朱印"
			color = RED
		"bolt": notice = "天雷落地"
		"rage":
			notice = "夔牛震怒    双雷并落"
			color = RED
		"open":
			notice = "金印已开    瞄准金印，松开 %s 射箭" % _shoot
			color = GOLD
	if not notice.is_empty():
		c.draw_rect(Rect2(416, 106, 448, 49), NIGHT)
		_line(c, notice, 428, 139, 424, 23, color, true)
		if d.beat in ["tell_wave", "tell_bolt"]:
			c.draw_rect(Rect2(416, 153, 448.0*d.charge(), 3), color)
	c.draw_rect(Rect2(88, 637, 1104, 55), NIGHT)
	_line(c, _instructions, 117, 673, 1046, 22, PAPER)

func _button(c: CanvasItem, rect: Rect2, text: String, active: bool, px: int) -> void:
	c.draw_rect(rect, Color("26505a") if active else NIGHT)
	c.draw_rect(rect, GOLD if active else Color("6f9199"), false, 2)
	if active: _diamond(c, rect.position + Vector2(0, rect.size.y*0.5), 7.0, GOLD)
	_line(c, text, rect.position.x + 5, rect.get_center().y + px*0.34, rect.size.x-10, px, GOLD if active else PAPER, true)

func _menu(c: CanvasItem, d) -> void:
	var title := "镇岳 · 夔牛"
	var subtitle := "华 山 雷 台    /    首 领 试 炼"
	var prompt := "迎战"
	var note1 := "雷浪靠近时跳起，也可挥剑将雷光反弹。"
	var note2 := "红圈出现就横移。胸口金印亮起时，瞄准金印，松开 %s 射箭。" % _shoot
	match d.mode:
		"paused":
			title = "雷声暂歇"
			subtitle = "试 炼 暂 停"
			prompt = "继续迎战"
		"lost":
			title = "未破雷阵"
			subtitle = "胜 负 未 定"
			note1 = d.defeated_by
			note2 = "已破 %d 层雷甲    ·    主线进度保持不变" % (d.TOTAL-d.strength)
			prompt = "再战一次"
		"won":
			title = "云开雷息"
			subtitle = "夔 牛 已 伏"
			note1 = "用时 %.1f 秒    ·    反雷 %d 次    ·    剩余气血 %d" % [d.elapsed, d.parries, d.health]
			note2 = "山川归于寂静，远处传来了一声铜铃。"
			prompt = "再次挑战"
	c.draw_rect(Rect2(0, 0, 1280, 720), Color("030d1a69"))
	var box := Rect2(272, 125, 736, 467)
	c.draw_rect(box, Color("081b27f3"))
	c.draw_rect(box, Color("927d55"), false, 2)
	for y in [140.0, 577.0]:
		c.draw_line(Vector2(295,y),Vector2(985,y),Color("78684c"),1.4)
		_diamond(c,Vector2(640,y),6.0,GOLD)
	_line(c, subtitle, 298, 183, 684, 18, MINT)
	_line(c, title, 298, 253, 684, 54, GOLD, true)
	_line(c, note1, 304, 306, 672, 22, PAPER)
	_line(c, note2, 304, 343, 672, 22, PAPER)
	_line(c, _instructions, 310, 400, 660, 20, MINT)
	var extra := "独立挑战    ·    不消耗主线道具" if d.record <= 0.0 else ("新纪录" if d.best else "最佳成绩") + "    %.1f 秒" % d.record
	_line(c, extra, 308, 437, 664, 17, FAINT)
	_button(c, d.ACCEPT_BOX, prompt, d.choice == 0, 24)
	_button(c, d.BACK_BOX, "返回", d.choice == 1, 24)
	_line(c, "方向键选择　 A 确认　 B 返回" if _pad else "左右选择　 回车确认　 Esc 返回", 320, 558, 640, 16, FAINT)
