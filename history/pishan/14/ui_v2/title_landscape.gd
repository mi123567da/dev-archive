extends Control

const ART_SIZE: Vector2 = Vector2(1280, 720)
const CLOUDS := preload("res://maps/sky_depth/silver_banks.jpg")
const SKY: Texture2D = preload("res://assets/map/huashan-hd/mountain-sky.png")
const RANGE: Texture2D = preload("res://assets/map/huashan-hd/mountain-far-bg.png")
const SUMMIT: Texture2D = preload("res://assets/map/districts_v2/west-forge-far.png")
const CLIFF: Texture2D = preload("res://assets/map/huashan-hd/path-strip.png")
const CHENXIANG: Texture2D = preload("res://assets/hero_actions_v2/ink12/rest_0.png")
const LEAVES: Texture2D = preload("res://assets/map/foothill-courtyard/botanical/litter.png")

const PAINTING: String = """
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D silver_banks : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D mountain_range : source_color, filter_linear, repeat_disable;
uniform sampler2D summit : source_color, filter_linear, repeat_disable;
uniform sampler2D cliff : source_color, filter_linear, repeat_disable;
uniform sampler2D chenxiang : source_color, filter_linear_mipmap, repeat_disable;
uniform float width_ratio = 1.0;

varying vec4 canvas_tint;
varying float cloud_time;
varying float radiance;

void vertex() {
	canvas_tint = COLOR;
	cloud_time = TIME;
	radiance = 0.985;
}

float bank(vec2 uv, vec2 center, vec2 extent, vec2 rows) {
    vec2 s = vec2(fract(uv.x - center.x + 0.5) - 0.5, uv.y - center.y) / extent + 0.5;
    if (s.x < 0. || s.x > 1. || s.y < 0. || s.y > 1.) return 0.;
    vec3 cloud = texture(silver_banks, vec2(s.x, mix(rows.x, rows.y, s.y))).rgb;
    float l = dot(cloud,vec3(.24,.59,.17));
    float fade = smoothstep(0.,.095,min(s.y,1.-s.y));
    return max(0.,l-.035)*fade;
}
float wisps(vec2 uv, float t) {
    float a = bank(uv, vec2(.287+t*.0037, .237), vec2(.47,.14), vec2(.04,.294));
    float b = bank(uv, vec2(.837+t*.0053, .335), vec2(.36,.132), vec2(.309,.644));
    float c = bank(uv, vec2(.557+t*.0024, .137), vec2(.265,.093), vec2(.65,.965));
    return max(a,max(b,c));
}

float luma(vec3 paint) {
	return dot(paint, vec3(0.28, 0.56, 0.16));
}

float glow(vec2 offset) {
	return exp(-dot(offset, offset));
}

vec3 moonlight(vec3 sky, float radius, float height) {
	float value = luma(sky);
	vec3 night = sky * vec3(0.34, 0.37, 0.28) + value * vec3(0.64, 0.79, 0.82);
	night += vec3(0.008, 0.041, 0.052) + vec3(0.074, 0.101, 0.129) * (1.0 - smoothstep(45.0, 320.0, radius));
	vec3 ivory = vec3(0.36, 0.35, 0.245) + value * vec3(0.68, 0.72, 0.78);
	return mix(ivory, night, smoothstep(65.0, 68.0, radius)) + vec3(0.2, 0.31, 0.32) * smoothstep(180.0, 455.0, height);
}

vec3 mountains(vec3 background, vec2 point) {
	vec3 sky = background;
	vec2 crest = point - vec2(784.0, 253.0);
	float gap = abs(crest.x);
	if (point.y > 307.0) {
		vec2 far_pixel = vec2(120.0 + point.x * 1.045, 312.0 + (point.y - 307.0) / 0.8);
		vec4 distant = texture(mountain_range, far_pixel / vec2(1536.0, 1024.0));
		vec3 layers = vec3(0.136, 0.258, 0.333) + luma(distant.rgb) * vec3(0.77, 0.76, 0.64);
		sky = mix(sky, layers, distant.a * smoothstep(36.0, 81.0, gap));
	}
	vec4 rock = texture(summit, (vec2(1146.0, 347.0) + crest / 1.33) / vec2(1536.0, 1024.0));
	float value = luma(rock.rgb);
	vec3 ink = vec3(0.005, 0.034, 0.07) + value * (vec3(0.64, 0.94, 1.14) + value * vec3(0.15, 0.14, 0.11));
	float gold = smoothstep(0.075, 0.51, rock.r - rock.b);
	gold *= (1.0 - smoothstep(60.0, 175.0, gap)) * (1.0 - smoothstep(405.0, 582.0, point.y));
	vec3 rim = vec3(0.44, 0.20, -0.05) + value * vec3(0.87, 0.90, 0.84);
	vec3 paint = mix(sky, mix(ink, rim, gold), rock.a);
	float valley = glow((point - vec2(781.0, 486.0)) / vec2(82.0, 85.0));
	float core = glow((point - vec2(784.0, 420.0)) / vec2(33.0, 116.0)) * smoothstep(212.0, 300.0, point.y);
	float beam = (1.0 - smoothstep(0.08, 1.7, gap * width_ratio)) * smoothstep(212.0, 420.0, point.y);
	beam *= 1.0 - smoothstep(472.0, 540.0, point.y);
	return paint + radiance * (valley * vec3(0.35, 0.148, 0.027) + core * vec3(0.34, 0.147, 0.009) + beam * vec3(0.42, 0.29, 0.115));
}

vec3 cloud_sea(vec3 background, vec2 point) {
	vec3 paint = background;
	if (point.y > 448.0) {
		vec2 bank = vec2(80.0 + point.x * 1.02, 733.0 + (point.y - 437.0) * 0.89);
		float light = luma(texture(mountain_range, bank / vec2(1536.0, 1024.0)).rgb);
		vec3 silver = vec3(0.007, 0.072, 0.135) + light * vec3(1.0, 1.0, 0.96);
		float veil = smoothstep(448.0, 668.0, point.y) * (0.87 + 0.13 * smoothstep(0.3, 0.84, light));
		paint = mix(paint, silver, veil);
	}
	paint += vec3(0.13, 0.155, 0.124) * glow((point - vec2(1080.0, 505.0)) / vec2(220.0, 110.0));
	paint += vec3(0.094, 0.145, 0.18) * smoothstep(400.0, 680.0, point.y);
	return paint * (1.0 - 0.4 * smoothstep(600.0, 735.0, point.y));
}

vec3 ledge(vec3 paint, vec2 foot) {
	float rise = clamp(foot.x - 20.0, 0.0, 290.0);
	float surface = foot.y + 0.00064 * rise * rise + 0.038 * foot.x + 3.3 * sin(foot.x * 0.026);
	vec2 pixel = vec2(220.0, 36.0) + vec2(foot.x / 1.17, surface / 1.14);
	vec4 stone = texture(cliff, pixel / vec2(1536.0, 354.0));
	float value = luma(stone.rgb);
	float edge = foot.x + 94.0 - max(0.0, foot.y) * 0.42 + value * 13.85;
	edge += 5.5 * sin((foot.y + 601.0) * 0.103) + 1.2 * sin((foot.y + 601.0) * 0.39);
	vec3 granite = stone.rgb * vec3(0.39, 0.52, 0.58) + vec3(0.0, 0.012, 0.022);
	granite += value * value * value * vec3(0.33, 0.29, 0.21);
	granite *= 1.0 - 0.66 * smoothstep(3.0, 90.0, foot.y);
	granite *= 1.0 - 0.89 * glow((foot - vec2(10.0, -1.0)) / vec2(28.0, 3.8));
	return mix(paint, granite, stone.a * smoothstep(-1.0, 1.0, edge));
}

vec3 pilgrim(vec3 paint, vec2 foot) {
	vec2 pixel = foot / (0.465 * min(1.0, width_ratio / 0.75)) + vec2(258.0, 481.0);
	float tilt = 0.29 * (1.0 - smoothstep(140.0, 180.0, pixel.y));
	mat2 gaze = mat2(vec2(cos(tilt), -sin(tilt)), vec2(sin(tilt), cos(tilt)));
	vec2 neck = vec2(264.0, 159.0);
	pixel = neck + gaze * (pixel - neck);
	vec4 figure = texture(chenxiang, pixel / 512.0, -0.6);
	float rim = 1.0 - texture(chenxiang, (pixel - vec2(2.6, 3.0)) / 512.0, -0.32).a;
	vec3 cloth = figure.rgb * vec3(0.58, 0.61, 0.665) + vec3(0.016, 0.04, 0.06);
	cloth *= 0.4 + 0.6 * clamp((280.0 - pixel.x) / 60.0, 0.0, 1.0);
	cloth += vec3(0.25, 0.027, 0.006) * smoothstep(0.11, 0.32, figure.r - figure.g);
	return mix(paint, mix(cloth, vec3(1.0, 0.9, 0.68), 0.75 * rim), figure.a);
}

void fragment() {
	vec2 point = UV * vec2(1280.0, 720.0);
	float zoom = max(1.05 * width_ratio, 1.28 * clamp(width_ratio / 0.75, 0.64, 1.0));
	vec2 offset = (point - vec2(864.0, 140.0)) * vec2(width_ratio, 1.0) / zoom;
	vec3 sky = texture(TEXTURE, (vec2(1095.5, 189.7) + offset) / vec2(1536.0, 1024.0)).rgb;
	vec3 paint = moonlight(sky, length(offset), point.y);
    float cloud = wisps(UV,cloud_time);
    float rimlight = smoothstep(53.,108.,length(offset));
    paint = mix(paint,vec3(.74,.875,.92),cloud*(.22+.31*rimlight));
	if (point.y > 212.0) {
		paint = cloud_sea(mountains(paint, point), point);
        float haze = glow(vec2(0.0, (point.y - 435.0) / 52.0));
        paint = mix(paint, vec3(0.68,0.83,0.84), haze * 0.054);
	}
	float reveal = 0.08 + 0.065 * smoothstep(0.0, 480.0, point.x) + 0.855 * smoothstep(480.0, 771.0, point.x);
	paint = mix(vec3(0.012, 0.056, 0.084), min(paint, vec3(1.0)), reveal);
	vec2 foot = point - vec2(1060.0, 601.0);
	vec2 rock_offset = foot * vec2(clamp(width_ratio, 0.75, 1.5), 1.0);
	if (rock_offset.x > -120.0 && foot.y > -118.0) {
		paint = ledge(paint, rock_offset);
	}
	foot.x *= width_ratio;
	if (abs(foot.x) < 54.0 && foot.y > -210.0 && foot.y < 3.0) {
		paint = pilgrim(paint, foot);
	}
	COLOR = vec4(paint, 1.0) * canvas_tint;
}
"""

const FALLING_LEAVES: String = """
shader_type canvas_item;
render_mode unshaded;

void vertex() {
	vec2 origin = round(VERTEX - UV * vec2(32.0, 12.0));
	float depth = fract(origin.x * 0.013);
	float period = 20.0 - 4.0 * floor(depth * 3.0);
	float age = fract(origin.y / 720.0 + TIME / period);
	float swing = age * TAU * 3.0 + origin.x;
	float turn = 0.55 * sin(swing) + 0.36 * cos(1.7 * swing);
	vec2 drift = vec2(origin.x - age * (290.0 + 230.0 * depth), 74.0 + age * 674.0);
	drift += vec2(43.0 * sin(swing * 0.5), 10.0 * cos(swing));
	vec2 leaf = (UV - 0.5) * vec2(32.0, 11.0) * (0.32 + 0.65 * depth);
	leaf.y *= cos(1.23 * swing);
	VERTEX = drift + mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * leaf;
	UV = (vec2(96.0, 143.0) + UV * vec2(96.0, 27.0)) * TEXTURE_PIXEL_SIZE;
	float fade = smoothstep(0.0, 0.11, age) * (1.0 - smoothstep(0.89, 1.0, age));
	COLOR *= vec4(1.18, 1.09, 0.94, fade * (0.62 + 0.36 * depth));
}
"""

const BARK: Color = Color("071319")
const CROWNS: Array[Vector3] = [
	Vector3(1210, 27, 1.52), Vector3(1170, 19, 1.25), Vector3(1097, 44, 1.43),
	Vector3(1060, 42, 1.06), Vector3(1034, 89, 1.05), Vector3(1077, 89, 1.21),
	Vector3(1042, 130, 0.9), Vector3(1109, 73, 0.88), Vector3(1152, 49, 0.86),
	Vector3(1143, 132, 0.83), Vector3(1173, 143, 0.74), Vector3(1128, 180, 1.05),
	Vector3(1129, 205, 0.73), Vector3(1260, 126, 1.22), Vector3(1293, 153, 0.92),
	Vector3(1275, 76, 1.4)
]
const LEAF_ORIGINS: Array[Vector2] = [
	Vector2(1181, 58), Vector2(1103, 169), Vector2(1184, 252), Vector2(1064, 358),
	Vector2(1226, 392), Vector2(1157, 518), Vector2(1037, 641)
]

var _painting: ShaderMaterial
var _pine: Node2D
var _branch: Sprite2D
var _leaves: Node2D


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_painting = _make_material(PAINTING)
	_painting.set_shader_parameter(&"silver_banks", CLOUDS)
	_painting.set_shader_parameter(&"mountain_range", RANGE)
	_painting.set_shader_parameter(&"summit", SUMMIT)
	_painting.set_shader_parameter(&"cliff", CLIFF)
	_painting.set_shader_parameter(&"chenxiang", CHENXIANG)
	material = _painting
	_pine = Node2D.new()
	_pine.draw.connect(_draw_pine)
	# Rasterize only the static pine at 2×. Keep the rest of the title at display resolution.
	var ink := SubViewport.new()
	ink.size = Vector2i(640, 448)
	ink.disable_3d = true
	ink.transparent_bg = true
	ink.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(ink)
	_pine.scale = Vector2(2, 2)
	_pine.position = Vector2(-1920, 0)
	ink.add_child(_pine)
	_branch = Sprite2D.new()
	_branch.centered = false
	_branch.texture = ink.get_texture()
	var wash := CanvasItemMaterial.new()
	wash.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	_branch.material = wash
	add_child(_branch)
	_leaves = Node2D.new()
	_leaves.material = _make_material(FALLING_LEAVES)
	_leaves.draw.connect(_draw_leaves)
	add_child(_leaves)
	resized.connect(queue_redraw)


func _make_material(source: String) -> ShaderMaterial:
	var shader: Shader = Shader.new()
	shader.code = source
	var paint: ShaderMaterial = ShaderMaterial.new()
	paint.shader = shader
	return paint


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var art_scale: Vector2 = size / ART_SIZE
	_painting.set_shader_parameter(&"width_ratio", art_scale.x / art_scale.y)
	_branch.scale = art_scale * 0.5
	_branch.position = Vector2(960.0 * art_scale.x, 0.0)
	_leaves.scale = art_scale
	draw_texture_rect(SKY, Rect2(Vector2.ZERO, size), false)


func _draw_leaves() -> void:
	for origin: Vector2 in LEAF_ORIGINS:
		_leaves.draw_texture_rect(LEAVES, Rect2(origin, Vector2(32, 12)), false)


func _twig(root: Vector2, fork: Vector2, tip: Vector2) -> void:
	_pine.draw_line(root, fork, BARK, 4.8, true)
	_pine.draw_line(fork, tip, BARK, 2.6, true)


func _draw_pine() -> void:
	_pine.draw_colored_polygon(PackedVector2Array([
		Vector2(1300, -54), Vector2(1237, 20), Vector2(1219, 41), Vector2(1188, 52),
		Vector2(1165, 85), Vector2(1143, 96), Vector2(1106, 95), Vector2(1084, 108),
		Vector2(1060, 112), Vector2(1032, 106), Vector2(1058, 119), Vector2(1082, 117),
		Vector2(1113, 106), Vector2(1150, 111), Vector2(1177, 104), Vector2(1202, 72),
		Vector2(1248, 63), Vector2(1294, 36)
	]), BARK)
	_pine.draw_colored_polygon(PackedVector2Array([
		Vector2(1250, 46), Vector2(1232, 66), Vector2(1226, 109), Vector2(1198, 142),
		Vector2(1167, 153), Vector2(1150, 173), Vector2(1125, 179), Vector2(1154, 177),
		Vector2(1173, 160), Vector2(1203, 153), Vector2(1240, 115), Vector2(1250, 87),
		Vector2(1264, 55)
	]), BARK)
	_pine.draw_polyline(PackedVector2Array([
		Vector2(1283, 7), Vector2(1233, 45), Vector2(1197, 59), Vector2(1163, 92)
	]), Color("10282e"), 3.0, true)
	_twig(Vector2(1171, 98), Vector2(1137, 63), Vector2(1060, 42))
	_twig(Vector2(1102, 103), Vector2(1077, 89), Vector2(1034, 89))
	_twig(Vector2(1095, 109), Vector2(1067, 129), Vector2(1040, 132))
	_twig(Vector2(1232, 41), Vector2(1210, 27), Vector2(1170, 19))
	_twig(Vector2(1201, 145), Vector2(1178, 125), Vector2(1143, 132))
	_twig(Vector2(1238, 109), Vector2(1260, 126), Vector2(1293, 153))
	_twig(Vector2(1157, 171), Vector2(1149, 197), Vector2(1129, 204))
	_twig(Vector2(1146, 102), Vector2(1120, 89), Vector2(1109, 69))
	_twig(Vector2(1200, 65), Vector2(1176, 46), Vector2(1150, 46))
	_twig(Vector2(1242, 55), Vector2(1273, 72), Vector2(1296, 70))
	_draw_needles()


func _draw_needles() -> void:
	var brush: RandomNumberGenerator = RandomNumberGenerator.new()
	brush.seed = 239
	var twigs: PackedVector2Array = PackedVector2Array()
	var needles: PackedVector2Array = PackedVector2Array()
	var tips: PackedVector2Array = PackedVector2Array()
	for crown: Vector3 in CROWNS:
		var base: Vector2 = Vector2(crown.x, crown.y)
		for fan: int in range(-5, 6):
			var spread: float = fan / 5.0
			var reach: float = spread * 26.0 + brush.randf_range(-4.0, 4.0)
			var lift: float = -19.0 + 11.0 * absf(spread) + brush.randf_range(-8.0, 4.0)
			var tip: Vector2 = base + Vector2(reach, lift) * crown.z
			var bend: Vector2 = base + (tip - base) * Vector2(0.57, 0.17)
			twigs.append(base)
			twigs.append(bend)
			twigs.append(bend)
			twigs.append(tip)
			var radius: float = 14.5 * crown.z * brush.randf_range(0.64, 1.28)
			for index: int in range(34):
				var angle: float = spread * 1.1 + brush.randf_range(-1.83, 1.83)
				var end: Vector2 = tip + Vector2.UP.rotated(angle) * radius * brush.randf_range(0.48, 1.22)
				if index % 7 == 0:
					tips.append(tip)
					tips.append(end)
				else:
					needles.append(tip)
					needles.append(end)
	_pine.draw_multiline(twigs, Color(BARK, 0.84), 1.5, true)
	_pine.draw_multiline(needles, Color("071b21a6"), 0.82, true)
	_pine.draw_multiline(tips, Color("15303884"), 0.82, true)
