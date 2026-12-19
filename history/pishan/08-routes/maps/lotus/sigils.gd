extends RefCounted

const GOLD: Color = Color("ffcf71")
const MOON: Color = Color("fff8dc")
const JADE: Color = Color("83ffdf")
const QUIET: Color = Color("72969caf")
const DENSITY: float = 2.0

const GATE: Rect2 = Rect2(2, 2, 132, 152)
const ROCK: Rect2 = Rect2(138, 2, 60, 96)
const CRACKS: Rect2 = Rect2(202, 2, 60, 96)
const SEED: Rect2 = Rect2(266, 2, 34, 34)
const RING: Rect2 = Rect2(304, 2, 48, 48)
const FOCUS: Rect2 = Rect2(304, 54, 48, 48)
const SPRING: Rect2 = Rect2(138, 102, 80, 18)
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
  <linearGradient id="tile" x2=".18" y2="1">
    <stop stop-color="#9ad5c4"/><stop offset=".25" stop-color="#478084"/>
    <stop offset=".74" stop-color="#193845"/><stop offset="1" stop-color="#102632"/>
  </linearGradient>
  <linearGradient id="pillar">
    <stop stop-color="#102330"/><stop offset=".25" stop-color="#38646a"/>
    <stop offset=".72" stop-color="#254450"/><stop offset="1" stop-color="#10222c"/>
  </linearGradient>
  <linearGradient id="lamplight" x2="0" y2="1">
    <stop stop-color="#ffbf68" stop-opacity=".71"/><stop offset="1" stop-color="#e88835" stop-opacity="0"/>
  </linearGradient>
  <linearGradient id="leaf" x2=".12" y2="1">
    <stop stop-color="#edffed"/><stop offset=".36" stop-color="#6fe8cf"/>
    <stop offset=".79" stop-color="#258986"/><stop offset="1" stop-color="#143b51"/>
  </linearGradient>
  <linearGradient id="vapor" x2="0" y2="1">
    <stop stop-color="#c7fff3" stop-opacity="0"/><stop offset=".24" stop-color="#8be5e1" stop-opacity=".38"/>
    <stop offset=".74" stop-color="#a0fff3" stop-opacity=".76"/><stop offset="1" stop-color="#74ffdf" stop-opacity="0"/>
  </linearGradient>
  <radialGradient id="lamp" cx=".45" cy=".4" r=".61">
    <stop stop-color="#fffde9"/><stop offset=".38" stop-color="#ffea91"/>
    <stop offset=".8" stop-color="#ed8b33"/><stop offset="1" stop-color="#a94229"/>
  </radialGradient>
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

const GATE_WING: String = """
<path fill="#0a1a25" d="M29-104H51L49-87 48-28 54-21 55-13 61-6H27L30-18 34-22 35-76 25-94Z"/>
<path fill="url(#pillar)" d="M36-94H48L47-24H35Z"/>
<path fill="#8dc8b4" d="M37-86L38-32 35-23 36-84Z"/>
<path fill="#152836" d="M41-80L44-75 43-40 40-33 39-70Z"/>
<path stroke="#ce9c58" stroke-width="1.2" fill="none" d="M40-81L42-75 45-82M40-52V-38L42-34 44-39V-56"/>
<path fill="url(#lamplight)" d="M39-87L49-88 48-49 45-63Z"/>
<path fill="#8bbbab" d="M42-70L44-65 42-61 40-65ZM38-48L37-38 40-43ZM43-46L45-50 45-43Z"/>
<path fill="url(#tile)" d="M33-25L49-26 53-19 49-17 54-10H28L33-17 30-19Z"/>
<path fill="url(#bronze)" d="M33-29H49L50-25 34-26ZM31-20H52L50-18 33-17ZM34-89H49L48-85H36Z"/>
<path fill="none" stroke="#91bdad" stroke-width="1.5" d="M38-15L41-11 45-15M32-23L34-24H45"/>
<path fill="url(#tile)" stroke="#132632" stroke-width="1.2" d="M47-16Q59-22 55-31 51-26 50-30 60-39 61-29 68-29 63-23L56-23 51-15Z"/>
<path fill="none" stroke="#e6c981" stroke-width="1.2" d="M49-17Q62-25 55-30M53-31Q59-36 61-28L64-27"/>
<path fill="#0b212b" d="M8-103Q34-100 36-69L39-86 51-92 52-104Z"/>
<path fill="url(#tile)" d="M13-102Q30-98 35-81L35-92 46-95 48-101Z"/>
<path fill="none" stroke="#e4b76c" stroke-width="1.6" d="M11-101Q30-96 34-76M28-99Q33-91 47-94"/>
<path stroke="#a16842" stroke-width="1.6" fill="none" d="M55-107V-72Q55-68 58-63"/>
<path fill="#b54e32" d="M55-77Q53-70 59-62L54-65 53-61 53-73Z"/>
<path fill="url(#lamp)" stroke="#482f29" stroke-width="1.6" d="M55-99Q67-89 60-81L55-78 50-81Q44-89 55-99Z"/>
<path fill="none" stroke="#fff2ad" stroke-width="1.2" d="M53-95Q49-88 53-83M57-95Q60-89 57-83"/>
<path fill="url(#bronze)" d="M49-95L55-100 62-95ZM50-82H60L56-77H54ZM53-73L55-76 57-73 55-70Z"/>
"""

const GATE_ART: String = """
<g transform="translate(68 154)">
  <path fill="#0b1d28" d="M-62 0L-59-7-50-10-49-13H-28L-24-9H24L28-13H49L50-10 59-7 62 0Z"/>
  <path fill="url(#tile)" d="M-59-6L-46-11H46L59-6 46-4H-46Z"/>
  <path fill="#ffdc89" d="M-57-7Q0-10 57-7L51-6 0-7-51-5Z"/>
  <path fill="#61978a" d="M-50-2L-27-4 38-3 54-1Z"/>
  <path fill="url(#bronze)" d="M-16-6Q-5-6 0-10 6-6 16-6L0-2Z"/>
""" + GATE_WING + """<g transform="scale(-1 1)">""" + GATE_WING + """</g>
  <path fill="#0a1b28" d="M-65-123Q-56-115-34-122L0-142 34-122Q56-115 65-123L62-109 51-100H-51L-62-109Z"/>
  <path fill="#a26835" d="M-56-110H56L48-101-48-102Z"/>
  <path fill="#132e39" d="M-54-108H54L44-103H-44Z"/>
  <path fill="url(#tile)" stroke="#0c202b" stroke-width="2" d="M-64-124Q-41-110-9-137H9Q41-110 64-124Q55-99 0-109-55-99-64-124Z"/>
  <path fill="none" stroke="#80b4a4" stroke-width="1.4" d="M-44-118L-53-113M-32-122L-43-111M-21-126L-31-111M-11-132L-20-111M11-132L20-111M21-126L31-111M32-122L43-111M44-118L53-113"/>
  <path fill="#ffe5a3" d="M-66-128Q-43-109-8-139H8Q43-109 66-128L61-120Q41-111 9-135H-9Q-41-111-61-120Z"/>
  <path fill="url(#bronze)" d="M-65-124Q-58-100 0-112 58-100 65-124Q61-98 0-109-61-98-65-124Z"/>
  <path fill="none" stroke="#7aaf9e" stroke-width="1.5" d="M-50-108Q-46-102-42-107-38-103-34-107-30-103-26-108M50-108Q46-102 42-107 38-103 34-107 30-103 26-108"/>
  <path fill="#18343a" stroke="#f4c575" stroke-width="1.4" d="M-6-133L-16-145Q-6-143 0-135 6-143 16-145L6-133Z"/>
  <path fill="url(#bronze)" d="M0-152Q11-141 0-131-11-141 0-152Z"/>
  <path fill="#3b6767" d="M0-148L3-141 0-136-3-141Z"/>
  <path fill="none" stroke="#d19a57" stroke-width="1.5" d="M-38-103Q-18-109 0-92 18-109 38-103"/>
  <path fill="#0c202a" stroke="url(#bronze)" stroke-width="2" d="M0-136L11-129 18-115 11-102 0-95-11-102-18-115-11-129Z"/>
  <circle cy="-115" r="13.5" fill="#102a33" stroke="#9f925c" stroke-width="1.2"/>
</g>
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

const LOTUS_ART: String = """
<g transform="translate(283 19)">
  <path fill="#462712" stroke="#342719" stroke-width="1.8" stroke-linejoin="round" d="M0-16Q12-6 10 3L16-2Q16 10 0 16-16 10-16-2L-10 3Q-12-6 0-16Z"/>
  <path fill="url(#lamp)" stroke="#ffe993" stroke-width="1.6" d="M0-15C-7-8-16 2 0 11 15 2 8-9 0-15Z"/>
  <path fill="#fffdc9" d="M0-11Q8-2 0 6-6 0 0-11Z"/>
  <path fill="#b66326" d="M0 7Q-6 0-4-3L0 2Q1-3 5-5 5 1 0 7Z"/>
  <path fill="url(#bronze)" d="M-15-1Q-6 2-2 12-13 10-15-1ZM15-1Q6 2 2 12 13 10 15-1ZM-10 9Q0 16 10 9L0 16Z"/>
  <path fill="#fffad9" d="M-15-1Q-8 0-4 8L-12 3ZM15-1Q8 0 4 8L12 3ZM0 7L4 11 0 15-4 11Z"/>
</g>
<g transform="translate(328 26)">
  <circle r="20.5" stroke="#302520" stroke-width="6" fill="none"/>
  <circle r="20.5" stroke="url(#bronze)" stroke-width="3.6" fill="none"/>
  <path fill="none" stroke="#fff4b5" stroke-width="1.2" d="M-21-5Q-17-19-4-21M20 7Q15 19 5 21"/>
  <path fill="url(#bronze)" stroke="#573826" stroke-width="1" stroke-linejoin="round" d="M0-23.5L5-20 0-16-5-20ZM-23.5 0L-20-5-16 0-20 5ZM23.5 0L20-5 16 0 20 5ZM-10 15Q0 21 10 15L5 21 0 23.5-5 21Z"/>
  <path fill="#fff8d5" d="M0-22L2-20 0-18-2-20ZM0 14L4 20 0 23-4 20Z"/>
</g>
<g transform="translate(328 78)">
  <circle r="23" fill="url(#aureole)"/>
  <circle r="21.1" stroke="#ffef9a" stroke-width="2.2" fill="none"/>
  <path fill="#fffeda" d="M-5-22L0-23 5-22 0-13ZM-22-5L-23 0-22 5-13 0ZM22-5L23 0 22 5 13 0ZM-5 22L0 23 5 22 0 13Z"/>
</g>
<g transform="translate(178 120)">
  <path fill="#0c2d39" d="M-40-11L-21-9-23-17-5-11 0-18 6-11 23-17 21-9 40-11Q32 0 0 0-32 0-40-11Z"/>
  <path fill="url(#leaf)" stroke="#a0ecd3" stroke-width="1.1" d="M-38-10Q-25-10-13-3-32-3-38-10ZM38-10Q25-10 13-3 32-3 38-10Z"/>
  <path fill="url(#leaf)" d="M-22-16Q-6-14-2-3-18-2-22-16ZM22-16Q6-14 2-3 18-2 22-16ZM0-18Q13-7 0-2-13-7 0-18Z"/>
  <path fill="none" stroke="#d4ffe9" stroke-width="1.3" d="M-22-16Q-10-14-5-6M22-16Q10-14 5-6M-5-8Q-4-13 0-17 4-13 5-8"/>
  <path fill="#459f9b" stroke="#91ffdc" stroke-width="1.2" d="M-25-6Q-10-8 0-2 10-8 25-6 0 4-25-6Z"/>
  <path fill="url(#bronze)" d="M-11-6L-4-7 0-13 4-7 11-6 0-1Z"/>
</g>
"""

const FISSURES: String = """
<path d="M-7-92L-2-82-6-79 2-68-3-70 0-62M2-68L14-78 17-76 22-81M-25-69L-20-60-16-59-12-53M25-54L17-51 20-47 13-42M-27-20L-18-24-19-30-9-33-11-38M-2-33L4-25 0-23 9-13 6-10 11-2M4-25L14-27 21-19 27-19"/>
"""

const ROCK_ART: String = """
<g transform="translate(168 98)">
  <path fill="#0b1b28" d="M-30 0L-28-26-25-32-28-59-24-67-24-78-13-91 3-96 19-88 26-75 25-62 29-54 25-33 29-21 30 0Z"/>
  <path fill="url(#tile)" d="M-26-25L-23-34-26-57-20-75-10-90 5-92 19-85 23-72 20-34 26-23 20-7-23-4Z"/>
  <path fill="#203444" d="M-15-72L-4-85 14-78 19-57 15-29 21-13 10-10-16-17-21-42Z"/>
  <path fill="#4a626b" d="M-27-57L-23-73-9-88-17-65-20-43ZM-26-23L-20-35-16-17-23-5ZM15-74L22-80 22-63 17-55ZM17-34L24-46 21-29 26-18Z"/>
  <path fill="#91b7b2" d="M-24-71L-22-78-12-90 3-95 18-87 3-90-9-86ZM-26-25L-20-35-22-24-26-17ZM13-80L19-85 22-77 18-81Z"/>
  <path fill="#182836" d="M-28-3L-11-16-5-15 8-20 17-14 26-14 29-2Z"/>
  <path fill="#39525c" d="M-25-4L-11-15-5-13-17-10ZM6-18L18-13 22-7ZM17-9L25-12 26-6Z"/>
  <path fill="none" stroke="#ae7653" stroke-width="1.6" d="M-20-71L-9-78M8-82L17-74 19-67M-17-20L-10-22-14-28M16-31L17-24 11-21"/>
  <g stroke="#0b1926" stroke-width="4.8" stroke-linejoin="bevel" fill="none">""" + FISSURES + """</g>
  <path fill="#3c2024" d="M-20-48L-11-65 1-68 16-60 20-46 7-30-9-31Z"/>
  <path fill="none" stroke="#af4134" stroke-width="3.6" d="M-16-44C-21-62-1-73 12-60M17-54C23-33-2-23-14-39"/>
</g>
<g transform="translate(232 98)">
  <g stroke="#ff8053" stroke-width="2.1" stroke-linejoin="bevel" fill="none">""" + FISSURES + """</g>
  <path fill="#ff623f" d="M-17-42Q-8-26 6-33-9-26-17-42ZM-11-61Q7-73 16-53 4-68-11-61Z"/>
  <g transform="translate(0 -48) rotate(32)">
    <path fill="#ffd18b" d="M-2-14H2V12L0 16-2 13Z"/>
    <path fill="#ff8255" d="M-6-11L2-10Q9-10 11-15 18-8 14 2 8-4 2-4L-6-5Z"/>
    <path fill="#fff3b4" d="M10-13L11-15Q18-8 14 2L11-1Q14-7 10-13ZM-5-10H2V-8H-5Z"/>
  </g>
</g>
"""

const LIGHT_ART: String = """
<circle cx="30" cy="186" r="28" fill="url(#bloom)"/>
<path transform="translate(70 170)" fill="#ffffff" d="M0-12Q1-1 8 0 1 1 0 12-1 1-8 0-1-1 0-12Z"/>
"""

const ART: String = (
	'<svg xmlns="http://www.w3.org/2000/svg" width="360" height="220" viewBox="0 0 360 220">'
	+ PIGMENTS + GATE_ART + CREST_ART + WELL_ART + LOTUS_ART + ROCK_ART + LIGHT_ART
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

func draw_gate(c: CanvasItem, foot: Vector2, kind: String, t: float) -> void:
	if not GATE_SLOTS.has(kind):
		return
	var slot: int = GATE_SLOTS[kind]
	var light: Color = GATE_LIGHTS[slot]
	var emblem: Rect2 = CREST
	emblem.position.x += 26.0 * slot
	var seal: Vector2 = foot - Vector2(0, 115)
	var pulse: float = 0.5 + 0.5 * sin(t * 2.1)
	_stamp(c, GATE, foot - Vector2(0, 76))
	_stamp(c, HALO, seal, Color(light, 0.22 + pulse * 0.23), Vector2(36, 36))
	_stamp(c, emblem, seal, light.lerp(MOON, 0.15 + pulse * 0.33))
	_stamp(c, HALO, foot - Vector2(0, 6), Color(light, 0.32 + pulse * 0.3), Vector2(62, 12))
	for lane: int in 2:
		var side: float = lane * 2.0 - 1.0
		var lamp: Vector2 = foot + Vector2(side * 55.0, -88)
		var flicker: float = 0.5 + 0.34 * sin(t * 3.8 + side) + 0.16 * sin(t * 7.3)
		_stamp(c, HALO, lamp, Color(GOLD, 0.4 + flicker * 0.44), Vector2(22, 42))
		_stamp(c, GLINT, lamp, MOON, Vector2(6, 8 + flicker * 7))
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
		"seed":
			_stamp(c, SEED, p, Color.WHITE if active else Color(0.69, 0.65, 0.59, 0.8))
			if active:
				_stamp(c, HALO, p, Color(GOLD, 0.12 + 0.25 * pulse), Vector2(28, 32))
				_stamp(c, GLINT, p + Vector2(-4, -6), MOON, Vector2(6 + 5 * pulse, 9 + 9 * pulse))
		"ring":
			_stamp(c, RING, p, Color.WHITE if active else Color(0.91, 0.84, 0.72, 0.88))
			if active:
				_stamp(c, FOCUS, p, Color(Color.WHITE, 0.76 + 0.24 * pulse))
				var orbit: Vector2 = Vector2.from_angle(t * 1.85) * 20.0
				_stamp(c, GLINT, p + orbit, Color.WHITE, Vector2(7, 8))
				_stamp(c, GLINT, p - orbit, MOON, Vector2(6, 7))
		"spring":
			var flower: Vector2 = p - Vector2(0, 9)
			_stamp(c, SPRING, flower, Color.WHITE if active else QUIET)
			if active:
				_stamp(c, HALO, flower, Color(JADE, 0.24 + pulse * 0.28), Vector2(76, 18))
				var spread: float = 12.0 + 12.0 * pulse
				_stamp(c, GLINT, flower + Vector2(spread, 1), MOON, Vector2(7, 10))
				_stamp(c, GLINT, flower + Vector2(-spread, 1), MOON, Vector2(7, 10))
		"stone":
			var face: Vector2 = p - Vector2(0, 48)
			_stamp(c, ROCK, face)
			if active:
				_stamp(c, HALO, face, Color(1.0, 0.23, 0.08, 0.37 + 0.28 * pulse), Vector2(54, 82))
				_stamp(c, CRACKS, face, Color(1.0, 0.78 + 0.22 * pulse, 0.84))
				_stamp(c, GLINT, p + Vector2(2, -68), Color(GOLD, pulse), Vector2(8, 14))
				_stamp(c, GLINT, p + Vector2(4, -25), Color(GOLD, 1.0 - pulse), Vector2(6, 10))
			else:
				_stamp(c, CRACKS, face, Color(0.79, 0.58, 0.52, 0.81))
