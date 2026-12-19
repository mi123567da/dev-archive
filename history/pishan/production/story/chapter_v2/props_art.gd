extends RefCounted

const HEARTH := preload("res://story/chapter_v2/hearth.gd")
const ChapterState = preload("res://story/chapter_v2/chapter_state.gd")
const Rhythm = preload("res://story/chapter_v2/forge_rhythm.gd")
const Yard = preload("res://assets/map/west-forge/forge_yard.gd")
const STONE: Texture2D = preload("res://assets/map/huashan/rock-material.png")

const INK: Color = Color("101e27")
const IRON: Color = Color("344753")
const PEWTER: Color = Color("82989a")
const MOON: Color = Color("dfede3")
const JADE: Color = Color("73c6bb")
const BRONZE: Color = Color("936a42")
const GOLD: Color = Color("f3c67d")
const FLAME: Color = Color("ff8b39")
const TIMBER: Color = Color("543829")
const HEMP: Color = Color("c8a071")
const SHADE: Color = Color("09181ed9")

var _wash: GradientTexture2D = _make_wash()
var _cleft: PackedVector2Array = PackedVector2Array([
	Vector2(-4, -150), Vector2(1, -127), Vector2(-5, -119), Vector2(0, -108),
	Vector2(5, -87), Vector2(-1, -81), Vector2(1, -49), Vector2(7, -32),
	Vector2(4, -21), Vector2(9, -2)
])
var _rill: PackedVector2Array = PackedVector2Array([
	Vector2(0, -108), Vector2(18, -103), Vector2(24, -89), Vector2(39, -79),
	Vector2(41, -63), Vector2(37, -53), Vector2(44, -35), Vector2(46, -18), Vector2(54, -1)
])
var _socket: PackedVector2Array = PackedVector2Array([
	Vector2(-32, -16), Vector2(32, -16), Vector2(30, -6), Vector2(8, 23),
	Vector2(-6, 23), Vector2(-30, -6)
])
var _key: PackedVector2Array = PackedVector2Array([
	Vector2(-26, -12), Vector2(26, -12), Vector2(24, -6), Vector2(4, 19),
	Vector2(-3, 19), Vector2(-24, -6)
])
var _rock: PackedVector2Array = PackedVector2Array([
	Vector2(-76, 0), Vector2(-69, -30), Vector2(-62, -37), Vector2(-55, -76),
	Vector2(-37, -91), Vector2(-32, -105), Vector2(7, -115), Vector2(28, -114),
	Vector2(53, -85), Vector2(54, -68), Vector2(64, -58), Vector2(78, -5), Vector2(64, 0)
])
var _cap: PackedVector2Array = PackedVector2Array([
	Vector2(-55, -76), Vector2(-37, -91), Vector2(-32, -105), Vector2(7, -115),
	Vector2(28, -114), Vector2(12, -95), Vector2(-27, -90)
])
var _facet: PackedVector2Array = PackedVector2Array([
	Vector2(28, -114), Vector2(53, -85), Vector2(54, -68), Vector2(64, -58),
	Vector2(78, -5), Vector2(64, 0), Vector2(33, -2), Vector2(44, -30), Vector2(37, -84)
])
var _engraving: PackedVector2Array = PackedVector2Array([
	Vector2(-4, -83), Vector2(10, -79), Vector2(24, -86), Vector2(29, -74),
	Vector2(27, -61), Vector2(19, -50), Vector2(10, -60), Vector2(-10, -65)
])
var _shard: PackedVector2Array = PackedVector2Array([
	Vector2(0, 0), Vector2(5, -19), Vector2(26, -44), Vector2(39, -39),
	Vector2(47, -25), Vector2(61, -19), Vector2(68, -2), Vector2(55, 0)
])
var _surge: PackedVector2Array = PackedVector2Array([
	Vector2(-28, 0), Vector2(-13, -22), Vector2(-9, -38), Vector2(-16, -58),
	Vector2(-26, -62), Vector2(-15, -67), Vector2(-4, -55), Vector2(4, -76),
	Vector2(18, -83), Vector2(28, -79), Vector2(17, -75), Vector2(10, -57),
	Vector2(13, -34), Vector2(19, -18), Vector2(31, 0)
])
var _rock_uv: PackedVector2Array = _stone_uv(_rock, Vector2(450, 335))
var _shard_uv: PackedVector2Array = _stone_uv(_shard, Vector2(333, 253))


func paint(c: Node2D, t: float) -> void:
	var state: ChapterState = c.get(&"state") as ChapterState
	var stage: String = state.stage
	var flash: float = clampf(float(c.get(&"flash")) / 0.3, 0.0, 1.0)
	var view: Rect2 = c.get_global_transform_with_canvas().affine_inverse() * c.get_viewport_rect()
	if view.end.x > 510.0 and view.position.x < 705.0:
		var gate: Node2D = c.get(&"gate") as Node2D
		var sigil: Vector2 = c.call(&"anchor", "sigil") as Vector2
		_prison(c, gate.position, sigil, stage, flash, t)
	if view.end.x > 895.0 and view.position.x < 1280.0:
		_forge(c, state, float(c.get(&"forge_phase")), float(c.get(&"hammer_cooldown")), t)
	var well: Vector2 = (c.call(&"anchor", "aliang") as Vector2) + Vector2(110, 0)
	if view.grow(158.0).has_point(well):
		_well(c, well, stage == "rescued", t, HEARTH.intensity(stage))
	var wood: Vector2 = c.call(&"anchor", "wood") as Vector2
	if view.grow(115.0).has_point(wood):
		_stock(c, wood, state, t)
	var wedge: Vector2 = c.call(&"anchor", "wedge") as Vector2
	if view.grow(210.0).has_point(wedge):
		_sluice(c, wedge, state, t)
		var left: Vector2 = c.call(&"anchor", "left") as Vector2
		var right: Vector2 = c.call(&"anchor", "right") as Vector2
		_brace(c, left, wedge + Vector2(-50, -130), "left" in state.supports, state, t)
		_brace(c, right, wedge + Vector2(60, -130), "right" in state.supports, state, t)
	var rock: Vector2 = c.call(&"anchor", "rock") as Vector2
	if view.grow(180.0).has_point(rock):
		_trial_stone(c, rock, stage, flash, t)
	c.draw_set_transform(Vector2.ZERO, 0.0)


func _make_wash() -> GradientTexture2D:
	var fade: Gradient = Gradient.new()
	fade.set_color(0, Color.WHITE)
	fade.set_color(1, Color(1, 1, 1, 0))
	fade.add_point(0.46, Color(1, 1, 1, 0.28))
	var wash: GradientTexture2D = GradientTexture2D.new()
	wash.gradient = fade
	wash.fill = GradientTexture2D.FILL_RADIAL
	wash.fill_from = Vector2(0.5, 0.5)
	wash.fill_to = Vector2(1.0, 0.5)
	return wash


func _pool(canvas: Node2D, center: Vector2, radii: Vector2, tint: Color) -> void:
	canvas.draw_texture_rect(_wash, Rect2(center - radii, radii * 2.0), false, tint)


func _pin(canvas: Node2D, center: Vector2, tint: Color) -> void:
	canvas.draw_circle(center, 3.6, INK, true, -1.0, true)
	canvas.draw_circle(center, 2.4, tint, true, -1.0, true)
	canvas.draw_circle(center - Vector2(0.7, 0.9), 0.9, MOON)


func _prison(canvas: Node2D, gate: Vector2, eye: Vector2, stage: String, flash: float, seconds: float) -> void:
	var sealed: bool = stage == "sealed"
	var lifted: float = 0.0 if sealed else 1.0
	if stage == "opened":
		lifted = smoothstep(0.0, 1.0, 1.0 - flash)
	var bottom: float = 170.0 - 264.0 * lifted
	canvas.draw_set_transform(gate, 0.0)
	_pool(canvas, Vector2(0, 170), Vector2(45, 7), SHADE)
	for index in 4:
		var column: float = -15.0 + index * 10.0
		canvas.draw_line(Vector2(column, -161), Vector2(column, bottom), INK, 7.0)
		canvas.draw_line(Vector2(column - 1, -161), Vector2(column - 1, bottom), IRON, 4.0)
		canvas.draw_line(Vector2(column - 2, -147), Vector2(column - 2, bottom - 2), PEWTER, 1.3)
	for index in 3:
		var band: float = bottom - 13.0 - 124.0 * index
		if band < -144.0:
			break
		canvas.draw_rect(Rect2(-23, band - 6, 46, 14), INK)
		canvas.draw_texture_rect(Yard.METAL, Rect2(-22, band - 5, 44, 10), false)
		_pin(canvas, Vector2(-15, band), BRONZE)
		_pin(canvas, Vector2(15, band), BRONZE)
	canvas.draw_texture_rect(Yard.BEAM, Rect2(-40, -170, 80, 22), false)
	canvas.draw_line(Vector2(-41, -170), Vector2(41, -170), PEWTER, 3.0)
	canvas.draw_circle(Vector2(0, -157), 10.0, INK)
	canvas.draw_circle(Vector2(0, -157), 7.0, BRONZE, false, 2.5, true)
	var latch: Vector2 = Vector2(0, bottom - 36)
	canvas.draw_circle(latch, 12.0, INK)
	canvas.draw_circle(latch, 9.0, BRONZE, false, 3.0, true)
	_pin(canvas, latch, GOLD if sealed else PEWTER)
	if not sealed:
		canvas.draw_set_transform(eye + Vector2(0, 28), 0.0)
		canvas.draw_arc(Vector2(-11, -7), 11, 0.7, 3.15, 12, IRON, 5.0, true)
		canvas.draw_arc(Vector2(13, -3), 8, 0.1, 2.5, 10, BRONZE, 3.0, true)
		if stage == "opened" and flash > 0.0:
			var burst: float = 30.0 + (1.0 - flash) * 21.0
			canvas.draw_arc(Vector2(0, -28), burst, PI, TAU, 28, Color(JADE, flash), 2.5, true)
		return
	canvas.draw_set_transform(eye, 0.0)
	var link: Vector2 = gate + latch - eye
	canvas.draw_line(Vector2.ZERO, link, INK, 6.0)
	canvas.draw_line(Vector2.ZERO, link, JADE, 1.8, true)
	var pulse: float = 0.5 + 0.5 * sin(seconds * 3.3)
	_pool(canvas, link * (0.32 + 0.53 * fposmod(seconds * 0.78, 1.0)), Vector2(13, 6), MOON)
	_pool(canvas, Vector2.ZERO, Vector2(48, 44), Color(JADE, 0.53 + pulse * 0.28))
	canvas.draw_circle(Vector2.ZERO, 26.0, INK, true, -1.0, true)
	canvas.draw_circle(Vector2.ZERO, 24.0, GOLD, false, 2.6, true)
	canvas.draw_circle(Vector2.ZERO, 16.0, Color("245e63"), true, -1.0, true)
	for index in 4:
		var angle: float = seconds * 0.42 + index * PI * 0.5
		canvas.draw_arc(Vector2.ZERO, 19, angle, angle + 1.04, 10, JADE, 2.8, true)
		canvas.draw_circle(Vector2.from_angle(angle + 1.29) * 19.0, 1.7, GOLD)
	canvas.draw_circle(Vector2.ZERO, 10.0, INK, true, -1.0, true)
	canvas.draw_circle(Vector2.ZERO, 6.0 + pulse, GOLD, true, -1.0, true)
	canvas.draw_circle(Vector2.ZERO, 3.2, MOON)


func _forge(canvas: Node2D, state: ChapterState, phase: float, cooldown: float, seconds: float) -> void:
	canvas.draw_set_transform(Vector2.ZERO, 0.0)
	var forging: bool = state.stage == "forging"
	var hot: bool = forging and phase >= Rhythm.OPEN and phase <= Rhythm.CLOSE
	var glow: float = 0.32 + 0.06 * sin(seconds * 8.7) + 0.035 * sin(seconds * 17.0)
	if forging:
		glow += 0.28 if hot else 0.12
	var fire_level := HEARTH.intensity(state.stage)
	glow *= fire_level
	_pool(canvas,HEARTH.SOURCE-Vector2(0,28),Vector2(188,128),Color(FLAME,0.27*glow))
	_pool(canvas,HEARTH.SOURCE,Vector2(88,49),Color(FLAME,glow))
	_pool(canvas,canvas.player.position-Vector2(0,34),Vector2(53,70),Color("071822",0.60*(1.0-smoothstep(70.0,198.0,absf(canvas.player.position.x-987)))))
	_pool(canvas, Vector2(987, 520), Vector2(92, 10), Color(FLAME, glow * 0.75))
	for index in 7:
		var age: float = fposmod(seconds * (0.71 + 0.065 * index) + index * 0.43, 1.0)
		var tip: Vector2 = Vector2(959 + index * 9 + 4 * sin(age * 6.0 + index), 470 - age * (37 + 5 * (index % 4)))
		canvas.draw_line(tip, tip + Vector2(-1.1, 3.5), Color(GOLD, sin(age * PI) * 0.86 * fire_level), 1.6, true)
	var glint: float = 966.0 + 33.0 * fposmod(seconds * 0.38, 1.0)
	_pool(canvas, Vector2(glint, 375), Vector2(11, 3), Color(GOLD, glow))
	canvas.draw_set_transform(Vector2(1071, 455), 0.0)
	canvas.draw_line(Vector2(-23, 0), Vector2(22, 0), Color(GOLD, glow), 1.8, true)
	if state.stage == "core_taken" or forging:
		var half_width: float = 10.0 + state.hammer_hits * 4.0
		var heat: Color = GOLD if hot else FLAME
		if not forging:
			heat = PEWTER
		_pool(canvas, Vector2(0, -6), Vector2(49, 33), Color(GOLD if not forging else heat, 0.65))
		canvas.draw_rect(Rect2(-half_width, -12, half_width * 2, 12), INK)
		canvas.draw_rect(Rect2(1 - half_width, -11, half_width * 2 - 2, 9), heat)
		canvas.draw_line(Vector2(2 - half_width, -10), Vector2(half_width - 2, -10), MOON, 2.0)
		if not forging:
			canvas.draw_circle(Vector2(0, -6), 3.0, IRON)
	if forging or state.hammer_hits == 3:
		for index in 3:
			_pin(canvas, Vector2(-10 + index * 10, 9), GOLD if index < state.hammer_hits else IRON)
	if cooldown > 0.0:
		var strike: float = clampf(1.0 - cooldown / 0.45, 0.0, 1.0)
		_pool(canvas, Vector2(0, -8), Vector2(54, 45), Color(GOLD, 0.85 * (1.0 - strike)))
		for index in 7:
			var speed: Vector2 = Vector2(-59 + index * 19, -48 - (index % 3) * 14)
			var spark: Vector2 = Vector2(0, -10) + speed * strike + Vector2.DOWN * 61.0 * strike * strike
			canvas.draw_line(spark - speed * 0.08, spark, Color(GOLD, 1.0 - strike), 2.0, true)
	_tools(canvas)


func _tools(canvas: Node2D) -> void:
	canvas.draw_set_transform(Vector2(1155, 327), -0.13)
	canvas.draw_line(Vector2(0, -10), Vector2(0, 60), TIMBER, 7.0, true)
	canvas.draw_line(Vector2(-2, -9), Vector2(-2, 59), HEMP, 1.5, true)
	canvas.draw_rect(Rect2(-16, 43, 32, 15), INK)
	canvas.draw_texture_rect(Yard.METAL, Rect2(-15, 44, 30, 12), false)
	_pin(canvas, Vector2(0, -10), BRONZE)
	canvas.draw_set_transform(Vector2(1190, 358), 0.1)
	for index in 2:
		var side: float = -1.0 if index == 0 else 1.0
		canvas.draw_line(Vector2(8 * side, -41), Vector2(-8 * side, 17), INK, 5.0, true)
		canvas.draw_line(Vector2(8 * side, -41), Vector2(-8 * side, 17), PEWTER, 2.4, true)
		canvas.draw_line(Vector2(-8 * side, 17), Vector2(-3 * side, 26), PEWTER, 3.5, true)
	_pin(canvas, Vector2(0, -12), GOLD)
	for index in 3:
		canvas.draw_set_transform(Vector2(1236 + index * 13, 472), -0.17)
		canvas.draw_line(Vector2(0, -27), Vector2.ZERO, INK, 6.5, true)
		canvas.draw_line(Vector2(-1, -27), Vector2(-1, -2), PEWTER, 2.4, true)
		canvas.draw_line(Vector2(-5, -27), Vector2(5, -27), GOLD, 3.4, true)


func _slab(canvas: Node2D, area: Rect2, tint: Color) -> void:
	var source: Rect2 = Rect2(Vector2(238, 122) + area.position.abs(), area.size * 1.65)
	canvas.draw_rect(area.grow(1.5), INK)
	canvas.draw_texture_rect_region(STONE, area, source)
	canvas.draw_rect(area, tint)
	canvas.draw_line(area.position, Vector2(area.end.x, area.position.y), PEWTER, 2.0)
	canvas.draw_line(Vector2(area.position.x, area.end.y), area.end, INK, 3.0)


func _well(canvas: Node2D, base: Vector2, calling: bool, seconds: float, heat: float) -> void:
	canvas.draw_set_transform(base, 0.0)
	_pool(canvas, Vector2.ZERO, Vector2(76, 9), SHADE)
	for index in 2:
		var post: float = -42.0 if index == 0 else 42.0
		canvas.draw_texture_rect(Yard.POST, Rect2(post - 6, -136, 12, 112), false)
		canvas.draw_line(Vector2(post - 5, -130), Vector2(post - 5, -58), BRONZE, 1.4)
	canvas.draw_texture_rect(Yard.BEAM, Rect2(-61, -137, 122, 15), false)
	canvas.draw_line(Vector2(-62, -137), Vector2(62, -137), HEMP, 2.2)
	canvas.draw_line(Vector2(-48, -102), Vector2(56, -102), INK, 9.0)
	canvas.draw_line(Vector2(-46, -104), Vector2(56, -104), BRONZE, 3.0)
	canvas.draw_line(Vector2(55, -102), Vector2(55, -84), PEWTER, 4.0)
	canvas.draw_line(Vector2(53, -84), Vector2(66, -84), HEMP, 5.0)
	_pin(canvas, Vector2(55, -102), GOLD)
	canvas.draw_rect(Rect2(-16, -113, 32, 22), TIMBER)
	for index in 7:
		var coil: float = -11.0 + index * 4.0
		canvas.draw_line(Vector2(coil, -111), Vector2(coil - 2, -93), HEMP, 2.5, true)
	_slab(canvas, Rect2(-48, -44, 96, 43), Color("57747870"))
	canvas.draw_line(Vector2(-48, -21), Vector2(48, -21), INK, 2.0)
	for index in 3:
		var seam: float = -37.0 + index * 33.0
		canvas.draw_line(Vector2(seam, -37), Vector2(seam, -21), INK, 1.8)
		canvas.draw_line(Vector2(seam + 13, -20), Vector2(seam + 13, -1), INK, 1.8)
	canvas.draw_set_transform(base + Vector2(0, -46), 0.0, Vector2(1, 0.24))
	canvas.draw_circle(Vector2(0, 26), 55, IRON, true, -1.0, true)
	canvas.draw_circle(Vector2.ZERO, 55, PEWTER, true, -1.0, true)
	canvas.draw_circle(Vector2.ZERO, 42, INK, true, -1.0, true)
	canvas.draw_arc(Vector2.ZERO, 52, PI + 0.1, TAU - 0.4, 26, MOON, 3.0, true)
	canvas.draw_arc(Vector2.ZERO, 24 + sin(seconds * 2.0) * 3, 0.4, 2.8, 16, JADE, 4.0, true)
	canvas.draw_arc(Vector2.ZERO,50,2.34,4.38,20,Color("eda564",0.13+0.75*heat),4,true)
	canvas.draw_arc(Vector2.ZERO,32,2.28,3.64,20,Color("ffe5a9",0.51*heat),2,true)
	canvas.draw_set_transform(base, 0.0)
	canvas.draw_line(Vector2(9, -95), Vector2(9, -44), HEMP, 2.4, true)
	canvas.draw_line(Vector2(-55, -124), Vector2(-55, -99), INK, 2.6)
	var lantern: Vector2 = Vector2(-55, -91)
	canvas.draw_circle(lantern, 10, TIMBER, true, -1.0, true)
	canvas.draw_circle(lantern, 8, GOLD if calling else BRONZE, true, -1.0, true)
	if calling:
		_pool(canvas, lantern, Vector2(44, 53), Color(GOLD, 0.65 + 0.15 * sin(seconds * 3.0)))
		canvas.draw_line(lantern - Vector2(0, 6), lantern + Vector2(0, 6), MOON, 5.0, true)
	canvas.draw_line(Vector2(-62, -82), Vector2(-48, -82), INK, 4.0)
	canvas.draw_line(Vector2(-55, -81), Vector2(-55, -68), BRONZE, 3.0)


func _timber(canvas: Node2D, span: float, lit: bool) -> void:
	canvas.draw_rect(Rect2(0, -11, span, 22), TIMBER)
	canvas.draw_texture_rect_region(Yard.BEAM, Rect2(0, -9, span, 17), Rect2(8, 0, span * 1.8, 28), Color(1.5, 1.31, 1.14))
	canvas.draw_line(Vector2(0, -9), Vector2(span, -9), GOLD if lit else HEMP, 2.6, true)
	canvas.draw_line(Vector2(26, -4), Vector2(span * 0.51, -3), BRONZE, 1.6, true)
	canvas.draw_line(Vector2(span * 0.63, 5), Vector2(span - 9, 4), TIMBER, 2.0, true)
	canvas.draw_rect(Rect2(span - 7, -8, 7, 16), BRONZE)
	for index in 2:
		var band: float = 15.0 if index == 0 else span - 23.0
		canvas.draw_rect(Rect2(band - 3, -11, 12, 22), TIMBER)
		for turn in 3:
			var strand: float = band + turn * 3.5
			canvas.draw_line(Vector2(strand, -11), Vector2(strand - 2, 11), HEMP, 2.2, true)


func _stock(canvas: Node2D, base: Vector2, state: ChapterState, seconds: float) -> void:
	var count: int = 2 - state.supports.size() - int(state.carrying)
	var ready: bool = state.stage == "surveyed" and not state.carrying
	canvas.draw_set_transform(base, 0.0)
	_pool(canvas, Vector2.ZERO, Vector2(110, 9), SHADE)
	for index in 2:
		var rest: float = -53.0 if index == 0 else 53.0
		canvas.draw_texture_rect(Yard.BEAM, Rect2(rest - 15, -10, 30, 10), false)
		_pin(canvas, Vector2(rest, -5), BRONZE)
	for index in count:
		var top: bool = ready and index == count - 1
		canvas.draw_set_transform(base + Vector2(-84 + 10 * index, -20 - 20 * index), -0.02 - index * 0.026)
		_timber(canvas, 166 - index * 10, top)
		if top:
			_pool(canvas, Vector2(81, -9), Vector2(102, 33), Color(GOLD, 0.46 + 0.11 * sin(seconds * 3.0)))
			var shine: float = 26.0 + 100.0 * fposmod(seconds * 0.43, 1.0)
			_pool(canvas, Vector2(shine, -9), Vector2(18, 5), MOON)


func _brace(canvas: Node2D, foot: Vector2, head: Vector2, installed: bool, state: ChapterState, seconds: float) -> void:
	var active: bool = state.stage == "surveyed" and state.carrying and not installed
	var direction: Vector2 = head - foot
	var span: float = direction.length()
	canvas.draw_set_transform(foot, 0.0)
	_pool(canvas, Vector2.ZERO, Vector2(42, 8), SHADE)
	_slab(canvas, Rect2(-23, -10, 46, 12), Color("41566387"))
	canvas.draw_set_transform(foot, direction.angle())
	canvas.draw_rect(Rect2(span - 10, -16, 22, 32), IRON)
	canvas.draw_rect(Rect2(span - 10, -11, 18, 22), INK)
	if installed:
		_timber(canvas, span, false)
		_pin(canvas, Vector2(span - 5, 0), GOLD)
		_pin(canvas, Vector2(6, 0), GOLD)
		return
	var rim: Color = GOLD if active else PEWTER
	canvas.draw_rect(Rect2(span - 11, -13, 21, 26), rim, false, 2.2, true)
	if active:
		for index in 7:
			var start: float = 23.0 + (span - 51.0) * index / 7.0
			canvas.draw_line(Vector2(start, 0), Vector2(start + 7, 0), Color(GOLD, 0.62), 2.3, true)
		_pool(canvas, Vector2(span, 0), Vector2(28, 26), Color(GOLD, 0.56))
	canvas.draw_set_transform(foot - Vector2(0, 9), 0.0)
	canvas.draw_rect(Rect2(-12, -5, 24, 9), INK)
	canvas.draw_line(Vector2(-15, -11), Vector2(-15, 4), rim, 4.0)
	canvas.draw_line(Vector2(15, -11), Vector2(15, 4), rim, 4.0)
	if active:
		_pool(canvas, Vector2(0, -5), Vector2(42, 43), Color(GOLD, 0.59 + 0.15 * sin(seconds * 3.0)))
		canvas.draw_arc(Vector2.ZERO, 24, PI + 0.2, TAU - 0.2, 20, GOLD, 2.5, true)


func _sluice(canvas: Node2D, center: Vector2, state: ChapterState, seconds: float) -> void:
	canvas.draw_set_transform(center, 0.0)
	_pool(canvas, Vector2.ZERO, Vector2(130, 12), SHADE)
	_slab(canvas, Rect2(-76, -151, 152, 149), Color("50676661"))
	for index in 2:
		var side: float = -1.0 if index == 0 else 1.0
		var pillar: float = 74.0 * side
		_slab(canvas, Rect2(pillar - 12, -158, 24, 151), Color("30485291"))
		_slab(canvas, Rect2(pillar - 17, -22, 34, 20), Color("253c49ab"))
		_slab(canvas, Rect2(pillar - 16, -157, 32, 19), Color("59696587"))
		canvas.draw_line(Vector2(pillar, -128), Vector2(pillar, -31), INK, 4.0)
		canvas.draw_line(Vector2(pillar - 1, -128), Vector2(pillar - 1, -31), PEWTER, 1.5)
		_pin(canvas, Vector2(pillar, -147), BRONZE)
		var inset: Rect2 = Rect2(33 * side - 24, -132, 48, 112)
		canvas.draw_rect(inset, Color("152d3966"))
		canvas.draw_rect(inset, Color(PEWTER, 0.45), false, 2.0)
		canvas.draw_arc(Vector2(side * 35, -104), 14, PI, TAU, 16, IRON, 6.0, true)
		canvas.draw_arc(Vector2(side * 35, -105), 14, PI, TAU, 16, PEWTER, 1.7, true)
		canvas.draw_arc(Vector2(side * 35, -105), 8, 0, PI, 12, PEWTER, 1.7, true)
	canvas.draw_polyline(_cleft, INK, 8.0, true)
	canvas.draw_polyline(_cleft, Color("47777d"), 2.1, true)
	_slab(canvas, Rect2(-96, -173, 192, 22), Color("394d54a6"))
	_slab(canvas, Rect2(-102, -183, 204, 11), Color("75858585"))
	canvas.draw_line(Vector2(-88, -157), Vector2(88, -157), BRONZE, 2.4)
	for index in 5:
		var wave: Vector2 = Vector2((index - 2) * 20, -162)
		var angle: float = PI if index % 2 == 0 else 0.0
		canvas.draw_arc(wave, 10, angle, angle + PI, 12, HEMP, 2.1, true)
	_pool(canvas, Vector2(6, 1), Vector2(100, 8), Color("214750db"))
	_leak(canvas, center, -1.0, "left" in state.supports, seconds)
	_leak(canvas, center, 1.0, "right" in state.supports, seconds)
	canvas.draw_set_transform(center - Vector2(0, 48), 0.0)
	canvas.draw_colored_polygon(_socket, INK)
	canvas.draw_line(Vector2(-32, -16), Vector2(32, -16), PEWTER, 2.0)
	if ChapterState.STAGES.find(state.stage) <= ChapterState.STAGES.find("braced"):
		_wedge(canvas, state.stage, seconds)
	else:
		canvas.draw_line(Vector2(-22, -9), Vector2(21, -9), IRON, 3.0)
		canvas.draw_line(Vector2(3, 19), Vector2(23, -5), PEWTER, 1.5, true)


func _leak(canvas: Node2D, center: Vector2, side: float, secured: bool, seconds: float) -> void:
	canvas.draw_set_transform(center, 0.0, Vector2(side, 1.0))
	canvas.draw_polyline(_rill, Color("142d3ab8"), 8.0, true)
	canvas.draw_polyline(_rill, Color(JADE, 0.28 if secured else 0.78), 1.8 if secured else 3.5, true)
	var speed: float = 0.38 if secured else 0.87
	var streams: int = 1 if secured else 3
	for index in streams:
		var progress: float = fposmod(seconds * speed + index * 0.31 + side * 0.13, 1.0)
		var travel: float = progress * (_rill.size() - 1)
		var segment: int = mini(floori(travel), _rill.size() - 2)
		var drop: Vector2 = _rill[segment].lerp(_rill[segment + 1], travel - segment)
		var flow: Vector2 = _rill[segment].direction_to(_rill[segment + 1])
		canvas.draw_line(drop - flow * 5, drop + flow, Color(MOON, 0.48 if secured else 0.95), 2.0, true)
	if not secured:
		var ripple: float = fposmod(seconds * 1.7 + side * 0.25, 1.0)
		_pool(canvas, Vector2(54, 0), Vector2(34, 6), Color(JADE, 0.55))
		canvas.draw_line(Vector2(51 - 16 * ripple, 1), Vector2(58 + 16 * ripple, 1), Color(MOON, 1.0 - ripple), 1.7, true)


func _wedge(canvas: Node2D, stage: String, seconds: float) -> void:
	var active: bool = stage == "guided" or stage == "braced"
	var edge: Color = GOLD if active else PEWTER
	if active:
		_pool(canvas, Vector2.ZERO, Vector2(59, 48), Color(GOLD, 0.58 + 0.14 * sin(seconds * 3.3)))
	canvas.draw_colored_polygon(_key, IRON)
	canvas.draw_line(Vector2(-24, -6), Vector2(-3, 19), edge, 2.4, true)
	canvas.draw_line(Vector2(4, 19), Vector2(24, -6), BRONZE, 3.4, true)
	canvas.draw_texture_rect(Yard.METAL, Rect2(-27, -13, 54, 7), false)
	canvas.draw_line(Vector2(-28, -13), Vector2(28, -13), edge, 2.6, true)
	canvas.draw_circle(Vector2(0, 1), 12.0, INK, true, -1.0, true)
	canvas.draw_circle(Vector2(0, 1), 11.0, edge, false, 1.7, true)
	var palm: Color = MOON if stage == "braced" else edge
	canvas.draw_circle(Vector2(0, 3), 4.6, palm, true, -1.0, true)
	for index in 4:
		var digit: float = index * 2.6 - 3.9
		canvas.draw_line(Vector2(digit, 1), Vector2(digit, -7 + absf(digit) * 0.6), palm, 1.8, true)
	canvas.draw_line(Vector2(-3, 4), Vector2(-7, 0), palm, 2.4, true)
	if stage == "braced":
		_pool(canvas, Vector2(24 * sin(seconds * 2.7), -13), Vector2(11, 7), MOON)


func _stone_uv(outline: PackedVector2Array, origin: Vector2) -> PackedVector2Array:
	var uv: PackedVector2Array = PackedVector2Array()
	uv.resize(outline.size())
	for index in outline.size():
		uv[index] = (origin + outline[index] * 1.75) / STONE.get_size()
	return uv


func _trial_stone(canvas: Node2D, base: Vector2, stage: String, flash: float, seconds: float) -> void:
	canvas.draw_set_transform(base, 0.0)
	_pool(canvas, Vector2.ZERO, Vector2(112, 12), SHADE)
	if stage == "completed":
		_black_spring(canvas, base, flash, seconds)
		return
	canvas.draw_colored_polygon(_rock, Color(1.16, 1.24, 1.12), _rock_uv, STONE)
	canvas.draw_colored_polygon(_cap, Color("9eb4ab65"))
	canvas.draw_colored_polygon(_facet, Color("0a18269c"))
	canvas.draw_line(Vector2(-32, -105), Vector2(7, -115), MOON, 1.8, true)
	canvas.draw_line(Vector2(-55, -76), Vector2(-27, -90), PEWTER, 2.2, true)
	canvas.draw_line(Vector2(28, -114), Vector2(37, -84), PEWTER, 1.6, true)
	canvas.draw_line(Vector2(-62, -37), Vector2(-38, -57), INK, 3.0, true)
	canvas.draw_line(Vector2(-38, -57), Vector2(-42, -39), INK, 2.0, true)
	canvas.draw_line(Vector2(64, -58), Vector2(38, -45), INK, 3.0, true)
	canvas.draw_line(Vector2(38, -45), Vector2(26, -28), INK, 2.0, true)
	var awake: bool = stage == "axe_forged"
	var inlay: Color = GOLD if awake else Color("938973")
	if awake:
		_pool(canvas, Vector2(3, -62), Vector2(66, 63), Color(GOLD, 0.47 + 0.12 * sin(seconds * 3.1)))
	canvas.draw_line(Vector2(-22, -25), Vector2(1, -89), INK, 10.0, true)
	canvas.draw_colored_polygon(_engraving, INK)
	canvas.draw_line(Vector2(-22, -25), Vector2(1, -88), inlay, 4.4, true)
	canvas.draw_line(Vector2(-4, -78), Vector2(12, -74), inlay, 4.4, true)
	canvas.draw_line(Vector2(-8, -69), Vector2(11, -65), inlay, 4.4, true)
	canvas.draw_arc(Vector2(4, -71), 19, -0.64, 0.92, 18, inlay, 6.0, true)
	if awake:
		var gleam: float = fposmod(seconds * 0.64, 1.0)
		var point: Vector2 = Vector2(-22, -25).lerp(Vector2(0, -86), gleam)
		_pool(canvas, point, Vector2(12, 10), Color(MOON, sin(gleam * PI)))
		canvas.draw_arc(Vector2(4, -71), 22, -0.56, 0.55, 14, MOON, 1.6, true)


func _black_spring(canvas: Node2D, base: Vector2, flash: float, seconds: float) -> void:
	var water: Color = Color("07141d")
	var age: float = 1.0 - flash
	var spread: float = 1.0 - flash * flash
	for index in 2:
		var side: float = -1.0 if index == 0 else 1.0
		var size: float = 1.08 if index == 0 else 0.89
		var offset: Vector2 = Vector2(side * (7 + 24 * spread), -35.0 * flash * age)
		canvas.draw_set_transform(base + offset, 0.0, Vector2(side * size, size))
		canvas.draw_colored_polygon(_shard, Color.WHITE, _shard_uv, STONE)
		canvas.draw_line(Vector2(5, -19), Vector2(26, -44), PEWTER, 3.2, true)
		canvas.draw_line(Vector2(26, -44), Vector2(39, -39), MOON, 1.6, true)
		canvas.draw_line(Vector2(22, -24), Vector2(32, -17), BRONZE, 3.0, true)
		var chip: Vector2 = Vector2(side * (48 + 55 * spread), -166 * age * flash)
		canvas.draw_set_transform(base + chip, 0.0, Vector2(side * 0.36, 0.31))
		canvas.draw_colored_polygon(_shard, PEWTER, _shard_uv, STONE)
	canvas.draw_set_transform(base, 0.0, Vector2(1.0, 0.105))
	canvas.draw_circle(Vector2.ZERO, 68 + spread * 33, water, true, -1.0, true)
	for index in 3:
		var ripple: float = fposmod(seconds * 0.65 + index / 3.0, 1.0)
		canvas.draw_arc(Vector2.ZERO, 22 + ripple * 88, 0.18, 2.86, 30, Color(JADE, 0.8 - 0.71 * ripple), 6.0, true)
	canvas.draw_set_transform(base, 0.0, Vector2(1.0, 1.0 + 0.044 * sin(seconds * 6.0) + flash * 0.38))
	canvas.draw_colored_polygon(_surge, water)
	canvas.draw_arc(Vector2(20, -62), 19, PI, 5.13, 18, PEWTER, 2.2, true)
	canvas.draw_arc(Vector2(-22, -46), 17, 4.51, 6.1, 12, JADE, 1.8, true)
	canvas.draw_line(Vector2(4, -53), Vector2(9, -27), IRON, 3.0, true)
	canvas.draw_set_transform(base, 0.0)
	for index in 7:
		var cycle: float = fposmod(seconds * 1.25 + index * 0.29, 1.0)
		var side: float = -1.0 if index % 2 == 0 else 1.0
		var height: float = 57.0 + (index % 3) * 12.0
		var reach: float = side * (42 + 4 * index)
		var tip: Vector2 = Vector2(reach * cycle, -4.0 * height * cycle * (1.0 - cycle))
		var trail: Vector2 = Vector2(reach, 4.0 * height * (2.0 * cycle - 1.0)).normalized()
		canvas.draw_line(tip - trail * 9, tip, water, 5.4, true)
		canvas.draw_line(tip - trail * 4, tip, PEWTER, 1.8, true)
