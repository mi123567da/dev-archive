extends RefCounted

const GOLD: Color = Color("ffcf71")
const MOON: Color = Color("fff8dc")
const JADE: Color = Color("83ffdf")
const QUIET: Color = Color("72969caf")
const DENSITY: float = 2.0

# All six paintings retain their original registration. Bounds inside the
# cells were measured after alpha extraction, so a floor means the bottom
# of the visible rock/footing, not the bottom of a transparent texture.
const GATE := preload("res://maps/lotus/relic_0.png")
const ROCK := preload("res://maps/lotus/relic_1.png")
const RING := preload("res://maps/lotus/relic_2.png")
const THORNS := preload("res://maps/lotus/relic_3.png")
const SEED := preload("res://maps/lotus/relic_4.png")
const SPRING := preload("res://maps/lotus/relic_5.png")
const FOCUS: Rect2 = Rect2(304, 54, 48, 48)
const BASIN: Rect2 = Rect2(138, 124, 105, 18)
const MIST: Rect2 = Rect2(248, 106, 104, 80)
const RISE: Rect2 = Rect2(266, 40, 26, 14)
const FALL: Rect2 = Rect2(266, 58, 26, 14)
const HALO: Rect2 = Rect2(2, 158, 56, 56)
const GLINT: Rect2 = Rect2(62, 158, 16, 24)
const CREST: Rect2 = Rect2(84, 158, 22, 22)

const PIGMENTS: String = """
<defs>
  <linearGradient id="bronze" x2="0" y2="1">
    <stop stop-color="#fff9ce"/><stop offset=".34" stop-color="#ffd77e"/>
    <stop offset=".74" stop-color="#bd6b33"/><stop offset="1" stop-color="#ffe8a2"/>
  </linearGradient>
  <linearGradient id="leaf" x2=".12" y2="1">
    <stop stop-color="#edffed"/><stop offset=".36" stop-color="#6fe8cf"/>
    <stop offset=".79" stop-color="#258986"/><stop offset="1" stop-color="#143b51"/>
  </linearGradient>
  <linearGradient id="vapor" x2="0" y2="1">
    <stop stop-color="#c7fff3" stop-opacity="0"/><stop offset=".24" stop-color="#8be5e1" stop-opacity=".38"/>
    <stop offset=".74" stop-color="#a0fff3" stop-opacity=".76"/><stop offset="1" stop-color="#74ffdf" stop-opacity="0"/>
  </linearGradient>
  <radialGradient id="bloom">
    <stop stop-color="#ffffff"/><stop offset=".28" stop-color="#ffffff" stop-opacity=".56"/>
    <stop offset=".63" stop-color="#ffffff" stop-opacity=".15"/><stop offset="1" stop-color="#ffffff" stop-opacity="0"/>
  </radialGradient>
  <radialGradient id="aureole">
    <stop stop-color="#ffcd52" stop-opacity="0"/><stop offset=".66" stop-color="#ffcd52" stop-opacity="0"/>
    <stop offset=".84" stop-color="#ffcf51" stop-opacity=".86"/><stop offset="1" stop-color="#fff7bc" stop-opacity="0"/>
  </radialGradient>
</defs>
"""

const CREST_ART: String = """
<g fill="#ffffff">
  <g transform="translate(95 169)">
    <path d="M0-10Q7-3 0 4-7-3 0-10ZM-10-5Q-3-4-1 6-9 4-10-5ZM10-5Q3-4 1 6 9 4 10-5ZM-10 3Q0 11 10 3 1 15-10 3Z"/>
  </g>
  <g transform="translate(121 169)">
    <path d="M-10 7Q-7-7 8-9L5-6Q-4-4-7 5Z M-5 5L4-6 2-7 10-10 7-2 6-4-4 7-9 9Z"/>
    <path stroke="#ffffff" stroke-width="1.3" fill="none" d="M-9 6L5 5 7-8"/>
  </g>
  <path transform="translate(147 169)" d="M-3 9Q-12 5-6-5L-4-1Q2-6-1-11 7-8 5 0L8-4Q12 6 3 9 6 4 0-2 1 2-3 4Z"/>
  <path transform="translate(173 169)" d="M4-10Q-7-8-3-1 0 4 9-4 6 5-3 3-14-3-3-9ZM-10 6Q-5 2 1 6L10 5Q5 10-1 8-6 5-10 8Z"/>
  <path transform="translate(199 169)" d="M0-10Q6-2 0 3-6-2 0-10ZM-8-8Q-9 1-1 4L4 6Q-12 10-8-8ZM8-5Q13 8-2 10 7 6 3 2Z"/>
  <path transform="translate(225 169)" d="M-11 7L-6-4-4 0 0-8 5 1 7-3 11 7 6 4 5 7 0-2-5 7-6 3ZM0 2L3 7 0 10-3 7Z"/>
</g>
"""

const WIND_MARK: String = """
<path fill="#123642" stroke="#123642" stroke-width="1.9" stroke-linejoin="round" d="M-12 3Q-4-1 0-6 4-1 12 3L5 3 0 0-5 3Z"/>
<path fill="#dcfff1" d="M-12 3Q-4-1 0-6 4-1 12 3Q6 3 0-1-6 3-12 3Z"/>
<path fill="#ffe69c" d="M0 0L3 3 0 7-3 3Z"/>
"""

const WELL_ART: String = """
<g transform="translate(190.5 142)">
  <path fill="#0f2733" stroke="#12313b" stroke-width="1.6" stroke-linejoin="round" d="M-51-12Q0-22 51-12L43-4Q0 2-43-4Z"/>
  <ellipse cy="-11" rx="48" ry="5.6" stroke="#9fffe1" stroke-width="1.8" fill="#11505a"/>
  <ellipse cy="-11" rx="39" ry="3.3" fill="#071d2e"/>
  <path fill="url(#leaf)" d="M-52-17Q-38-14-30-5L-33-12-14-5Q-3-4 0-8 3-4 14-5L33-12 30-5Q38-14 52-17L44-5Q0 4-44-5Z"/>
  <path fill="url(#bronze)" d="M-50-13L-41-5-23-3-42-3ZM50-13L41-5 23-3 42-3ZM0-10L9-6 0 0-9-6Z"/>
</g>
<g transform="translate(300 146)" fill="url(#vapor)">
  <path d="M-26 40C-66 15-5-8-37-40-23-17-61 4-37 32ZM31 40C10 26 48 14 35-12L23-40C58-12 23 24 39 40Z"/>
  <path opacity=".62" d="M-43 36C-73 6-7 2-25-38-21-3-58-7-43 36ZM17 40C51 20 1-7 39-39 13-9 63 16 17 40Z"/>
  <path fill="none" stroke="url(#vapor)" stroke-width="1.6" d="M-33 39C-68 18-13-9-34-39M42 36C14 22 49-4 31-37"/>
  <path d="M-49 5C-45 19-10 17 49-4-8 22-47 20-49 5ZM-32 28Q16 23 42 6 25 23-32 28Z"/>
  <path fill="#dbfff3" opacity=".83" d="M-43-8L-42-1-45 2ZM-24 8L-23 13-25 17ZM42-11L44-5 42-2ZM25 19L27 23 25 28Z"/>
</g>
<g transform="translate(279 47)">""" + WIND_MARK + """</g>
<g transform="translate(279 65) scale(1 -1)">""" + WIND_MARK + """</g>
"""

const FOCUS_ART: String = """
<g transform="translate(328 78)">
  <circle r="23" fill="url(#aureole)"/>
  <circle r="21.1" stroke="#ffef9a" stroke-width="2.2" fill="none"/>
  <path fill="#fffeda" d="M-5-22L0-23 5-22 0-13ZM-22-5L-23 0-22 5-13 0ZM22-5L23 0 22 5 13 0ZM-5 22L0 23 5 22 0 13Z"/>
</g>
"""

const LIGHT_ART: String = """
<circle cx="30" cy="186" r="28" fill="url(#bloom)"/>
<path transform="translate(70 170)" fill="#ffffff" d="M0-12Q1-1 8 0 1 1 0 12-1 1-8 0-1-1 0-12Z"/>
"""

const ART: String = (
	'<svg xmlns="http://www.w3.org/2000/svg" width="360" height="220" viewBox="0 0 360 220">'
	+ PIGMENTS + CREST_ART + WELL_ART + FOCUS_ART + LIGHT_ART
	+ "</svg>"
)
const GATE_SLOTS: Dictionary[String, int] = {
	"spawn": 0, "bow": 1, "forge": 2, "underworld_portal": 3, "soul": 4, "summit": 5
}
const GATE_LIGHTS: Array[Color] = [
	JADE, GOLD, Color("ff875c"), Color("b8bdff"), Color("96eaff"), MOON
]

static var _atlas: ImageTexture

func _init() -> void:
	if _atlas != null:
		return
	var image: Image = Image.new()
	var result: Error = image.load_svg_from_string(ART, DENSITY)
	if result != OK:
		push_error("Lotus sigils: " + error_string(result))
		return
	image.fix_alpha_edges()
	_atlas = ImageTexture.create_from_image(image)

func _stamp(c: CanvasItem, region: Rect2, center: Vector2, tint: Color = Color.WHITE, size: Vector2 = Vector2.ZERO) -> void:
	if _atlas == null:
		return
	var extent: Vector2 = region.size if size == Vector2.ZERO else size
	var source: Rect2 = Rect2(region.position * DENSITY, region.size * DENSITY)
	c.draw_texture_rect_region(_atlas, Rect2(center - extent * 0.5, extent), source, tint)

func draw_thorns(c: CanvasItem, x: float, floor_y: float, width: float) -> void:
	# The damage check reaches 32 px above the floor, with 7 px tolerance
	# on the sides for the player's feet. Seat the plinth in the ground.
	var count := maxi(1, roundi(width / 72.0))
	var span := width / count
	for i: int in count:
		c.draw_texture_rect_region(THORNS,Rect2(x+i*span,floor_y-31.0,span,36),Rect2(17,154,485,248))

func draw_gate(c: CanvasItem, foot: Vector2, kind: String, t: float) -> void:
	if not GATE_SLOTS.has(kind):
		return
	var slot: int = GATE_SLOTS[kind]
	var light: Color = GATE_LIGHTS[slot]
	var emblem: Rect2 = CREST
	emblem.position.x += 26.0 * slot
	var seal: Vector2 = foot - Vector2(0, 116)
	var pulse: float = 0.5 + 0.5 * sin(t * 2.1)
	c.draw_texture_rect_region(GATE, Rect2(foot-Vector2(74,150),Vector2(148,151)), Rect2(38,14,462,472))
	_stamp(c, HALO, seal, Color(light, 0.22 + pulse * 0.23), Vector2(36, 36))
	_stamp(c, emblem, seal, light.lerp(MOON, 0.15 + pulse * 0.33))
	_stamp(c, HALO, foot - Vector2(0, 6), Color(light, 0.32 + pulse * 0.3), Vector2(62, 12))
	for lane: int in 2:
		var side: float = lane * 2.0 - 1.0
		var lamp: Vector2 = foot + Vector2(side * 60.0, -83)
		var flicker: float = 0.5 + 0.34 * sin(t * 3.8 + side) + 0.16 * sin(t * 7.3)
		_stamp(c, HALO, lamp, Color(GOLD, 0.4 + flicker * 0.44), Vector2(37, 36))
		_stamp(c, GLINT, lamp, MOON, Vector2(5, 6 + flicker * 5))
		var rise: float = fposmod(t * 0.35 + lane * 0.5, 1.0)
		var mote: Vector2 = foot + Vector2(side * (28.0 + 2.0 * sin(rise * TAU)), -14.0 - rise * 60.0)
		_stamp(c, GLINT, mote, Color(light, sin(rise * PI)), Vector2(5, 10))

func draw_well(c: CanvasItem, foot: Vector2, up: bool, active: bool, t: float) -> void:
	var mark: Rect2 = RISE if up else FALL
	var mouth: Vector2 = foot - Vector2(0, 9)
	if not active:
		_stamp(c, MIST, foot - Vector2(0, 46), QUIET, Vector2(92, 72))
		_stamp(c, BASIN, mouth, QUIET)
		_stamp(c, mark, foot + Vector2(-30, -50), QUIET)
		_stamp(c, mark, foot + Vector2(30, -50), QUIET)
		return
	var pulse: float = 0.5 + 0.5 * sin(t * 2.6)
	for band: int in 2:
		var phase: float = fposmod(t * 0.43 + band * 0.5, 1.0)
		var height: float = phase if up else 1.0 - phase
		var fog: Vector2 = foot - Vector2(0, 47.0 + 11.0 * height)
		_stamp(c, MIST, fog, Color(Color.WHITE, sin(phase * PI) * 0.82), Vector2(89 + 15 * phase, 80))
	_stamp(c, BASIN, mouth)
	_stamp(c, HALO, mouth, Color(JADE, 0.36 + 0.34 * pulse), Vector2(104, 18))
	for step: int in 2:
		var phase: float = fposmod(t * 0.61 + step * 0.5, 1.0)
		var travel: float = phase if up else 1.0 - phase
		var strength: float = sin(phase * PI)
		var offset: float = 33.0 + 1.5 * sin(phase * TAU)
		for lane: int in 2:
			var point: Vector2 = foot + Vector2(offset * (lane * 2 - 1), -19.0 - travel * 72.0)
			_stamp(c, HALO, point, Color(JADE, strength * 0.7), Vector2(36, 14))
			_stamp(c, mark, point, Color(Color.WHITE, strength))

func draw_lotus(c: CanvasItem, p: Vector2, key: String, active: bool, t: float) -> void:
	var pulse: float = 0.5 + 0.5 * sin(t * 3.1 + p.x * 0.04)
	match key:
		"inset_seed":
			c.draw_texture_rect_region(SEED,Rect2(p-Vector2(12,12),Vector2(24,24)),Rect2(63,39,381,375))
			_stamp(c, GLINT, p + Vector2(-3,-4), MOON, Vector2(4+4*pulse,6+7*pulse))
		"seed":
			c.draw_texture_rect_region(SEED,Rect2(p-Vector2(17,17),Vector2(34,34)),Rect2(63,39,381,375),Color.WHITE if active else QUIET)
			if active:
				_stamp(c, HALO, p, Color(GOLD, 0.12 + 0.25 * pulse), Vector2(28, 32))
				_stamp(c, GLINT, p + Vector2(-4, -6), MOON, Vector2(6 + 5 * pulse, 9 + 9 * pulse))
		"ring":
			c.draw_texture_rect_region(RING,Rect2(p-Vector2(23,23),Vector2(46,46)),Rect2(29,41,442,432),Color.WHITE if active else Color(0.91, 0.88, 0.82, 0.92))
			if active:
				_stamp(c, FOCUS, p, Color(Color.WHITE, 0.76 + 0.24 * pulse))
				var orbit: Vector2 = Vector2.from_angle(t * 1.85) * 20.0
				_stamp(c, GLINT, p + orbit, Color.WHITE, Vector2(7, 8))
				_stamp(c, GLINT, p - orbit, MOON, Vector2(6, 7))
		"spring":
			var flower: Vector2 = p - Vector2(0, 18)
			c.draw_texture_rect_region(SPRING,Rect2(p-Vector2(39,33),Vector2(78,34)),Rect2(50,79,406,342),Color.WHITE if active else QUIET)
			if active:
				_stamp(c, HALO, flower, Color(JADE, 0.24 + pulse * 0.28), Vector2(76, 18))
				var spread: float = 12.0 + 12.0 * pulse
				_stamp(c, GLINT, flower + Vector2(spread, 1), MOON, Vector2(7, 10))
				_stamp(c, GLINT, flower + Vector2(-spread, 1), MOON, Vector2(7, 10))
		"stone":
			var face := p - Vector2(0,46)
			c.draw_texture_rect_region(ROCK,Rect2(p-Vector2(37,93),Vector2(74,94)),Rect2(60,15,391,478), Color.WHITE if active else Color("8b8a9b"))
			if active:
				_stamp(c,HALO,face,Color(1,.55,.15,.09+.13*pulse),Vector2(53,78))
				_stamp(c,GLINT,p+Vector2(6,-74),Color(GOLD,pulse),Vector2(8,14))
				_stamp(c,GLINT,p+Vector2(-3,-18),Color(GOLD,1.0-pulse),Vector2(6,10))
