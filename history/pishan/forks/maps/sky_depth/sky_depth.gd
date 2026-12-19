extends Node2D
## Animated pseudo-3D atmosphere layered behind the painted HD backgrounds.
##
## The module owns only visuals: full-viewport shader quads at negative z
## indices, driven by the camera parallax already used by PaintedHDArt. It
## never touches collision, player, or UI nodes. Time is advanced here (not by
## the shader's TIME built-in) so set_paused(true) can freeze the wallpaper
## exactly, including while a menu keeps redrawing the same camera.
##
## Depth order follows the painted plates: the high veil and moon sit behind
## the far peaks, the cloud sea and valley mist sit between far and mid peaks,
## and the gold motes / flowing light sit just in front of the mid plate. All
## of them remain far behind the gameplay layer (z < 0), so the player, props
## and CanvasLayer HUD are never covered.

const VEIL_SHADER := preload("res://maps/sky_depth/sky_veil.gdshader")
const SEA_SHADER := preload("res://maps/sky_depth/sky_sea.gdshader")
const MIST_SHADER := preload("res://maps/sky_depth/sky_mist.gdshader")
const EMBERS_SHADER := preload("res://maps/sky_depth/sky_embers.gdshader")
const FLOW_SHADER := preload("res://maps/sky_depth/sky_flow.gdshader")
const GLOW_SHADER := preload("res://maps/sky_depth/sky_glow.gdshader")

const SOURCE_TEXTURES := {
	"mountain": "res://assets/map/huashan-hd/mountain-sky.png",
	"underworld": "res://assets/map/huashan-hd/underworld-far-bg.png",
	"east": "res://assets/map/districts_v2/east-golden-far.png",
	"west": "res://assets/map/districts_v2/west-forge-far.png"
}
const FALLBACK_SKY_SIZE := Vector2(1350.982, 900.655)
const MOON_UV := Vector2(0.72, 0.20)
const MAX_SAFE_Z := -8

## Palette intent: indigo/slate distance, warm gold light. Each district keeps
## the same family but shifts the balance: foothill is teal-indigo, summit is
## moonlit blue, east is gold over indigo peaks, west is forge orange, and the
## underworld swaps gold for violet soul-light with a warm ember accent.
const PROFILES := {
	"mountain": {
		"veil": {"low": [0.16, 0.29, 0.53], "high": [0.62, 0.81, 1.0], "alpha": 0.24, "coverage": 0.63, "softness": 0.26, "scale": 0.0014, "speed": 0.012, "stretch": 1.75},
		"sea": {"source": "mountain", "tint": [0.68, 0.84, 1.0], "alpha": 0.34, "band_top": 0.38, "band_bottom": 0.71, "source_top": 0.68, "source_bottom": 0.99, "speed": 0.013},
		"mist": {"low": [0.26, 0.43, 0.68], "high": [0.78, 0.90, 1.0], "alpha": 0.18, "band_center": 0.62, "band_height": 0.20, "scale": 0.0020, "speed": 0.018, "stretch": 2.35},
		"embers": {"a": [1.0, 0.70, 0.28], "b": [1.0, 0.91, 0.62], "alpha": 0.66, "band_center": 0.62, "band_height": 0.30, "cell": 124.0, "rise": 0.022},
		"flow": {"a": [1.0, 0.61, 0.23], "b": [1.0, 0.87, 0.55], "alpha": 0.13, "band_center": 0.57, "band_height": 0.16, "scale": 0.0015, "speed": 0.030},
		"moon": {"color": [1.0, 0.89, 0.66], "alpha": 0.20}
	},
	"summit": {
		"veil": {"low": [0.14, 0.28, 0.55], "high": [0.60, 0.80, 1.0], "alpha": 0.21, "coverage": 0.67, "softness": 0.24, "scale": 0.0013, "speed": 0.011, "stretch": 1.95},
		"sea": {"source": "mountain", "tint": [0.72, 0.85, 1.0], "alpha": 0.40, "band_top": 0.40, "band_bottom": 0.74, "source_top": 0.66, "source_bottom": 0.97, "speed": 0.011},
		"mist": {"low": [0.28, 0.46, 0.73], "high": [0.83, 0.93, 1.0], "alpha": 0.24, "band_center": 0.64, "band_height": 0.22, "scale": 0.0019, "speed": 0.015, "stretch": 2.45},
		"embers": {"a": [1.0, 0.72, 0.31], "b": [1.0, 0.93, 0.68], "alpha": 0.70, "band_center": 0.60, "band_height": 0.32, "cell": 128.0, "rise": 0.020},
		"flow": {"a": [1.0, 0.63, 0.25], "b": [1.0, 0.88, 0.58], "alpha": 0.14, "band_center": 0.55, "band_height": 0.17, "scale": 0.0014, "speed": 0.028},
		"moon": {"color": [1.0, 0.91, 0.70], "alpha": 0.24}
	},
	"east": {
		"veil": {"low": [0.28, 0.26, 0.34], "high": [0.99, 0.80, 0.58], "alpha": 0.16, "coverage": 0.61, "softness": 0.28, "scale": 0.0014, "speed": 0.011, "stretch": 1.85},
		"sea": {"source": "east", "tint": [1.0, 0.88, 0.64], "alpha": 0.38, "band_top": 0.38, "band_bottom": 0.70, "source_top": 0.52, "source_bottom": 0.98, "speed": 0.014},
		"mist": {"low": [0.40, 0.32, 0.28], "high": [1.0, 0.85, 0.62], "alpha": 0.16, "band_center": 0.62, "band_height": 0.22, "scale": 0.0020, "speed": 0.016, "stretch": 2.30},
		"embers": {"a": [1.0, 0.62, 0.20], "b": [1.0, 0.92, 0.60], "alpha": 0.78, "band_center": 0.60, "band_height": 0.32, "cell": 112.0, "rise": 0.024},
		"flow": {"a": [1.0, 0.56, 0.16], "b": [1.0, 0.86, 0.47], "alpha": 0.14, "band_center": 0.55, "band_height": 0.17, "scale": 0.0014, "speed": 0.032},
		"moon": {"color": [1.0, 0.86, 0.62], "alpha": 0.16}
	},
	"west": {
		"veil": {"low": [0.22, 0.21, 0.29], "high": [0.90, 0.66, 0.48], "alpha": 0.15, "coverage": 0.60, "softness": 0.28, "scale": 0.0015, "speed": 0.012, "stretch": 1.80},
		"sea": {"source": "west", "tint": [1.0, 0.73, 0.45], "alpha": 0.36, "band_top": 0.40, "band_bottom": 0.73, "source_top": 0.56, "source_bottom": 0.99, "speed": 0.013},
		"mist": {"low": [0.32, 0.24, 0.24], "high": [1.0, 0.72, 0.48], "alpha": 0.16, "band_center": 0.64, "band_height": 0.20, "scale": 0.0021, "speed": 0.017, "stretch": 2.25},
		"embers": {"a": [1.0, 0.52, 0.16], "b": [1.0, 0.84, 0.48], "alpha": 0.82, "band_center": 0.62, "band_height": 0.30, "cell": 104.0, "rise": 0.026},
		"flow": {"a": [1.0, 0.48, 0.13], "b": [1.0, 0.78, 0.40], "alpha": 0.15, "band_center": 0.58, "band_height": 0.15, "scale": 0.0015, "speed": 0.034},
		"moon": {"color": [1.0, 0.82, 0.56], "alpha": 0.12}
	},
	"foothill": {
		"veil": {"low": [0.13, 0.30, 0.44], "high": [0.62, 0.86, 0.94], "alpha": 0.22, "coverage": 0.62, "softness": 0.26, "scale": 0.0014, "speed": 0.012, "stretch": 1.80},
		"sea": {"source": "mountain", "tint": [0.70, 0.90, 0.96], "alpha": 0.36, "band_top": 0.38, "band_bottom": 0.71, "source_top": 0.69, "source_bottom": 0.99, "speed": 0.014},
		"mist": {"low": [0.24, 0.44, 0.55], "high": [0.78, 0.93, 0.95], "alpha": 0.21, "band_center": 0.63, "band_height": 0.20, "scale": 0.0020, "speed": 0.017, "stretch": 2.35},
		"embers": {"a": [0.96, 0.73, 0.32], "b": [1.0, 0.93, 0.66], "alpha": 0.64, "band_center": 0.62, "band_height": 0.28, "cell": 132.0, "rise": 0.021},
		"flow": {"a": [0.88, 0.76, 0.30], "b": [1.0, 0.94, 0.58], "alpha": 0.12, "band_center": 0.59, "band_height": 0.15, "scale": 0.0014, "speed": 0.028},
		"moon": {"color": [1.0, 0.90, 0.68], "alpha": 0.18}
	},
	"underworld": {
		"veil": {"low": [0.20, 0.12, 0.38], "high": [0.62, 0.43, 0.96], "alpha": 0.25, "coverage": 0.52, "softness": 0.26, "scale": 0.0014, "speed": 0.011, "stretch": 1.85},
		"sea": {"source": "underworld", "tint": [0.84, 0.66, 1.0], "alpha": 0.34, "band_top": 0.42, "band_bottom": 0.80, "source_top": 0.55, "source_bottom": 0.96, "speed": 0.012},
		"mist": {"low": [0.26, 0.14, 0.44], "high": [0.78, 0.58, 1.0], "alpha": 0.24, "band_center": 0.68, "band_height": 0.23, "scale": 0.0019, "speed": 0.016, "stretch": 2.20},
		"embers": {"a": [1.0, 0.62, 0.26], "b": [0.90, 0.74, 1.0], "alpha": 0.72, "band_center": 0.64, "band_height": 0.30, "cell": 118.0, "rise": 0.023},
		"flow": {"a": [0.64, 0.40, 1.0], "b": [1.0, 0.76, 0.44], "alpha": 0.15, "band_center": 0.62, "band_height": 0.18, "scale": 0.0014, "speed": 0.030}
	}
}

var profile := ""
var paused := false
var last_error := ""

const CAMERA_PAUSE := preload("res://maps/sky_depth/sky_camera_pause.gd")

var _camera_pause: CAMERA_PAUSE
var _time := 0.0
var _intensity := 1.0
var _blend_weight := 1.0
var _configured := false
var _layers: Array[Dictionary] = []
var _specs: Array = []
var _viewport := Vector2.ZERO
var _center := Vector2.ZERO
var _sky_display_size := FALLBACK_SKY_SIZE
var _moon_offset := Vector2.ZERO
var _z_slots: Dictionary = {}
var _parallax_slots: Dictionary = {}

func _ready() -> void:
	set_process(true)

## layer_specs are PaintedHDArt config dictionaries; only id/image/z/parallax/
## display_size are read. sky_display_size is the authored sky plate size in
## world units, used to place the moon halo at the painted moon position.
func configure(profile_name: String, layer_specs: Array, sky_display_size: Vector2, intensity: float = 1.0) -> void:
	var carried_time := _time
	_clear()
	_time = carried_time
	if not PROFILES.has(profile_name):
		profile_name = "mountain"
	profile = profile_name
	_intensity = clampf(intensity, 0.0, 4.0)
	_specs = layer_specs.duplicate(true)
	if sky_display_size.x > 0.0 and sky_display_size.y > 0.0:
		_sky_display_size = sky_display_size
	else:
		_sky_display_size = FALLBACK_SKY_SIZE
	_moon_offset = (MOON_UV - Vector2(0.5, 0.5)) * _sky_display_size
	_compute_slots()
	_build_layers()
	_blend_weight = 1.0
	for entry: Dictionary in _layers:
		var material := entry.material as ShaderMaterial
		var parameter: StringName = &"strength" if entry.kind == "water" else &"alpha_scale"
		entry["opacity_parameter"] = parameter
		entry["opacity"] = float(material.get_shader_parameter(parameter))
	_configured = true
	_sync_phase()

func set_paused(value: bool) -> void:
	paused = value

func set_district_frame(phase: float, weight: float) -> void:
	if is_processing():
		set_process(false)
	if _time != phase:
		_time = phase
		_sync_phase()
	if _blend_weight == weight:
		return
	_blend_weight = weight
	for entry: Dictionary in _layers:
		var material := entry.material as ShaderMaterial
		material.set_shader_parameter(entry.opacity_parameter, float(entry.opacity) * weight)

func is_paused() -> bool:
	return paused or (is_instance_valid(_camera_pause) and _camera_pause.is_world_paused())

func bind_map_art(plates: Node2D) -> void:
	if is_instance_valid(_camera_pause):
		return
	# The map uses either the plates directly or a district adapter around them.
	var art_root: Node = plates
	var host := art_root.get_parent()
	if host != null and host.get("hd_art") != art_root:
		art_root = host
		host = art_root.get_parent()
	if host == null or host.get("hd_art") != art_root:
		return
	var camera := host.get("camera") as Camera2D
	if not is_instance_valid(camera) or camera.get_parent() != host.get("player"):
		return
	_camera_pause = camera.get_node_or_null("SkyCameraPause") as CAMERA_PAUSE
	if _camera_pause == null:
		_camera_pause = CAMERA_PAUSE.new()
		_camera_pause.name = "SkyCameraPause"
		camera.add_child(_camera_pause)

func update_camera(local_center: Vector2, viewport_world_size: Vector2, sky_size: Vector2 = Vector2.ZERO) -> void:
	if not _configured:
		return
	if viewport_world_size.x <= 0.0 or viewport_world_size.y <= 0.0:
		return
	var size_changed := _viewport != viewport_world_size
	var center_changed := _center != local_center
	if sky_size.x > 0.0 and sky_size.y > 0.0 and sky_size != _sky_display_size:
		_sky_display_size = sky_size
		_moon_offset = (MOON_UV - Vector2(0.5, 0.5)) * sky_size
		size_changed = true
	if not size_changed and not center_changed:
		return
	_center = local_center
	_viewport = viewport_world_size
	for entry in _layers:
		var quad := entry.node as ColorRect
		var material := entry.material as ShaderMaterial
		var center := local_center
		if entry.kind == "water":
			# Foothill gap between the shrine and the swordwood marker.
			center = Vector2(6008, 3835)
			quad.size = Vector2(420, 236)
		elif entry.kind == "moon":
			center += _moon_offset
			if size_changed:
				quad.size = Vector2.ONE * maxf(viewport_world_size.y * 0.58, 200.0)
		else:
			if size_changed:
				quad.size = viewport_world_size * float(entry.size_factor)
				material.set_shader_parameter("size_world", quad.size)
				if entry.id == "sea":
					material.set_shader_parameter("source_world_width", _sky_display_size.x)
			# Keep the clouds anchored to the painted plates during camera travel.
			if center_changed:
				var parallax: Vector2 = entry.parallax
				material.set_shader_parameter("scroll", local_center * parallax)
		quad.position = center - quad.size * 0.5

func get_metrics() -> Dictionary:
	var view_rect := Rect2(_center - _viewport * 0.5, _viewport)
	var coverage_ok := _layers.size() > 0
	var entries: Array[Dictionary] = []
	for entry in _layers:
		var quad := entry.node as ColorRect
		if quad == null:
			continue
		var kind := String(entry.kind)
		var covers := true
		if kind != "moon" and kind != "water":
			covers = Rect2(quad.position, quad.size).encloses(view_rect)
			coverage_ok = coverage_ok and covers
		entries.append({
			"id": String(entry.id),
			"kind": kind,
			"z": quad.z_index,
			"position": quad.position,
			"size": quad.size,
			"parallax": entry.parallax,
			"covers_viewport": covers,
			"visible": quad.is_visible_in_tree()
		})
	return {
		"profile": profile,
		"paused": is_paused(),
		"time": _time,
		"weight": _blend_weight,
		"intensity": _intensity,
		"layer_count": _layers.size(),
		"layers": entries,
		"covers_viewport": coverage_ok,
		"viewport": _viewport,
		"center": _center,
		"moon_offset": _moon_offset
	}

func get_layer_metrics(layer_id: String) -> Dictionary:
	var metrics := get_metrics()
	for entry: Dictionary in metrics.get("layers", []):
		if String(entry.id) == layer_id:
			return entry
	return {}

func _process(delta: float) -> void:
	if not _configured or is_paused():
		return
	if not is_visible_in_tree():
		return
	_time += delta
	_sync_phase()

func _compute_slots() -> void:
	var sky := _find_spec(["sky"], "sky")
	var far := _find_spec(["far"], "far")
	var mid := _find_spec(["mid"], "mid")
	if mid.is_empty():
		mid = _find_spec(["near"], "near")
	var first_z := 0
	var have_z := false
	for spec in _specs:
		if spec.has("z"):
			var value := int(spec.z)
			if not have_z or value < first_z:
				first_z = value
			have_z = true
	if not have_z:
		first_z = -140
	var sky_z := int(sky.get("z", first_z)) if not sky.is_empty() else first_z
	var far_z := int(far.get("z", sky_z + 10)) if not far.is_empty() else sky_z + 10
	var mid_z := int(mid.get("z", far_z + 10)) if not mid.is_empty() else far_z + 10
	var gap := mid_z - far_z
	var valley_z := far_z + 1
	if gap >= 3:
		valley_z = floori((far_z + mid_z) * 0.5)
	_z_slots = {
		"veil": mini(sky_z + 2, MAX_SAFE_Z),
		"moon": mini(sky_z + 3, MAX_SAFE_Z),
		"sea": mini(maxi(far_z + 1, valley_z - 1), MAX_SAFE_Z),
		"mist": mini(valley_z, MAX_SAFE_Z),
		"embers": mini(mid_z + 1, MAX_SAFE_Z),
		"flow": mini(mid_z + 2, MAX_SAFE_Z)
	}
	var sky_p := _parallax_of(sky, Vector2.ZERO)
	var far_p := _parallax_of(far, Vector2(0.05, 0.02))
	var mid_p := _parallax_of(mid, Vector2(0.12, 0.05))
	_parallax_slots = {
		"veil": sky_p.lerp(far_p, 0.18),
		"sea": far_p.lerp(mid_p, 0.20),
		"moon": sky_p,
		"mist": far_p.lerp(mid_p, 0.45),
		"embers": mid_p * 1.08,
		"flow": mid_p * 1.22
	}

func _build_layers() -> void:
	var cfg: Dictionary = PROFILES[profile]
	var sky := _find_spec(["sky"], "sky")
	if cfg.has("sea"):
		_build_sea(cfg.sea)
	if cfg.has("veil"):
		_build_veil(cfg.veil)
	if cfg.has("moon") and not sky.is_empty():
		_build_moon(cfg.moon)
	if profile == "foothill":
		var water := _make_quad("water", preload("res://maps/sky_depth/valley_water.gdshader"), int(_z_slots.embers), Vector2.ZERO, 1.0, "water")
		water.material.set_shader_parameter("water_plate", preload("res://maps/sky_depth/valley_water.png"))
		water.material.set_shader_parameter("strength", 0.78 * _intensity)
	if cfg.has("mist"):
		_build_mist(cfg.mist)
	if cfg.has("embers"):
		_build_embers(cfg.embers)
	if cfg.has("flow"):
		_build_flow(cfg.flow)

func _build_veil(cfg: Dictionary) -> void:
	var entry := _make_quad("veil", VEIL_SHADER, int(_z_slots.veil), _parallax_slots.veil, 1.30, "full")
	var material := entry.material as ShaderMaterial
	material.set_shader_parameter("color_low", _color(cfg.get("low"), Color(0.20, 0.34, 0.58)))
	material.set_shader_parameter("color_high", _color(cfg.get("high"), Color(0.68, 0.84, 1.0)))
	material.set_shader_parameter("alpha_scale", float(cfg.get("alpha", 0.2)) * _intensity)
	material.set_shader_parameter("coverage", float(cfg.get("coverage", 0.64)))
	material.set_shader_parameter("softness", float(cfg.get("softness", 0.30)))
	material.set_shader_parameter("scale", float(cfg.get("scale", 0.0016)))
	material.set_shader_parameter("speed", float(cfg.get("speed", 0.008)))
	material.set_shader_parameter("stretch", float(cfg.get("stretch", 1.7)))

func _build_sea(cfg: Dictionary) -> void:
	var texture := _load_source(String(cfg.get("source", "mountain")))
	if texture == null:
		return
	var entry := _make_quad("sea", SEA_SHADER, int(_z_slots.sea), _parallax_slots.sea, 1.22, "full")
	var material := entry.material as ShaderMaterial
	material.set_shader_parameter("source_texture", texture)
	material.set_shader_parameter("source_world_width", _sky_display_size.x)
	material.set_shader_parameter("tint", _color(cfg.get("tint"), Color(0.66, 0.80, 1.0)))
	material.set_shader_parameter("alpha_scale", float(cfg.get("alpha", 0.3)) * _intensity)
	material.set_shader_parameter("band_top", float(cfg.get("band_top", 0.52)))
	material.set_shader_parameter("band_bottom", float(cfg.get("band_bottom", 1.0)))
	material.set_shader_parameter("source_top", float(cfg.get("source_top", 0.68)))
	material.set_shader_parameter("source_bottom", float(cfg.get("source_bottom", 1.0)))
	material.set_shader_parameter("speed", float(cfg.get("speed", 0.0045)))

func _build_moon(cfg: Dictionary) -> void:
	var entry := _make_quad("moon", GLOW_SHADER, int(_z_slots.moon), Vector2.ZERO, 0.58, "moon")
	var material := entry.material as ShaderMaterial
	material.set_shader_parameter("glow_color", _color(cfg.get("color"), Color(1.0, 0.89, 0.66)))
	material.set_shader_parameter("alpha_scale", float(cfg.get("alpha", 0.18)) * _intensity)

func _build_mist(cfg: Dictionary) -> void:
	var entry := _make_quad("mist", MIST_SHADER, int(_z_slots.mist), _parallax_slots.mist, 1.28, "full")
	var material := entry.material as ShaderMaterial
	material.set_shader_parameter("color_low", _color(cfg.get("low"), Color(0.28, 0.45, 0.70)))
	material.set_shader_parameter("color_high", _color(cfg.get("high"), Color(0.76, 0.89, 1.0)))
	material.set_shader_parameter("alpha_scale", float(cfg.get("alpha", 0.18)) * _intensity)
	material.set_shader_parameter("band_center", float(cfg.get("band_center", 0.70)))
	material.set_shader_parameter("band_height", float(cfg.get("band_height", 0.24)))
	material.set_shader_parameter("scale", float(cfg.get("scale", 0.0022)))
	material.set_shader_parameter("speed", float(cfg.get("speed", 0.012)))
	material.set_shader_parameter("stretch", float(cfg.get("stretch", 2.2)))

func _build_embers(cfg: Dictionary) -> void:
	var entry := _make_quad("embers", EMBERS_SHADER, int(_z_slots.embers), _parallax_slots.embers, 1.30, "full")
	var material := entry.material as ShaderMaterial
	material.set_shader_parameter("color_a", _color(cfg.get("a"), Color(1.0, 0.70, 0.30)))
	material.set_shader_parameter("color_b", _color(cfg.get("b"), Color(1.0, 0.90, 0.62)))
	material.set_shader_parameter("alpha_scale", float(cfg.get("alpha", 0.55)) * _intensity)
	material.set_shader_parameter("band_center", float(cfg.get("band_center", 0.60)))
	material.set_shader_parameter("band_height", float(cfg.get("band_height", 0.32)))
	material.set_shader_parameter("cell_size", float(cfg.get("cell", 112.0)))
	material.set_shader_parameter("rise_speed", float(cfg.get("rise", 0.035)))

func _build_flow(cfg: Dictionary) -> void:
	var entry := _make_quad("flow", FLOW_SHADER, int(_z_slots.flow), _parallax_slots.flow, 1.26, "full")
	var material := entry.material as ShaderMaterial
	material.set_shader_parameter("color_a", _color(cfg.get("a"), Color(1.0, 0.62, 0.24)))
	material.set_shader_parameter("color_b", _color(cfg.get("b"), Color(1.0, 0.86, 0.52)))
	material.set_shader_parameter("alpha_scale", float(cfg.get("alpha", 0.10)) * _intensity)
	material.set_shader_parameter("band_center", float(cfg.get("band_center", 0.60)))
	material.set_shader_parameter("band_height", float(cfg.get("band_height", 0.17)))
	material.set_shader_parameter("scale", float(cfg.get("scale", 0.0016)))
	material.set_shader_parameter("speed", float(cfg.get("speed", 0.018)))

func _make_quad(id: String, shader: Shader, z: int, parallax: Vector2, size_factor: float, kind: String) -> Dictionary:
	var quad := ColorRect.new()
	quad.name = "SkyDepth_" + id
	quad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	quad.color = Color(1, 1, 1, 1)
	quad.z_index = z
	quad.position = Vector2.ZERO
	quad.size = Vector2(100, 100)
	var material := ShaderMaterial.new()
	material.shader = shader
	quad.material = material
	add_child(quad)
	var entry := {
		"id": id,
		"kind": kind,
		"node": quad,
		"material": material,
		"parallax": parallax,
		"size_factor": size_factor
	}
	_layers.append(entry)
	return entry

func _find_spec(ids: Array, image_hint: String) -> Dictionary:
	for wanted in ids:
		for spec in _specs:
			if String(spec.get("id", "")).to_lower() == String(wanted):
				return spec
	if not image_hint.is_empty():
		for spec in _specs:
			if String(spec.get("image", "")).to_lower().contains(image_hint):
				return spec
	return {}

func _parallax_of(spec: Dictionary, fallback: Vector2) -> Vector2:
	if spec.is_empty() or not spec.has("parallax"):
		return fallback
	var value: Variant = spec.parallax
	if value is Array and value.size() == 2:
		return Vector2(float(value[0]), float(value[1]))
	return fallback

func _load_source(key: String) -> Texture2D:
	var path := String(SOURCE_TEXTURES.get(key, SOURCE_TEXTURES.mountain))
	var texture := load(path) as Texture2D
	if texture == null:
		last_error = "missing sky source: " + path
		push_warning("SkyDepth: " + last_error)
		var fallback := load(SOURCE_TEXTURES.mountain) as Texture2D
		return fallback
	return texture

func _color(value: Variant, fallback: Color) -> Color:
	if value is Color:
		return value
	if value is Array:
		if value.size() >= 4:
			return Color(float(value[0]), float(value[1]), float(value[2]), float(value[3]))
		if value.size() == 3:
			return Color(float(value[0]), float(value[1]), float(value[2]), 1.0)
	return fallback

func _sync_phase() -> void:
	for entry in _layers:
		var material := entry.material as ShaderMaterial
		if material != null:
			material.set_shader_parameter("phase", _time)

func _clear() -> void:
	for entry in _layers:
		var quad := entry.node as ColorRect
		if is_instance_valid(quad):
			remove_child(quad)
			quad.free()
	_layers.clear()
	_specs.clear()
	_configured = false
	_time = 0.0
	_center = Vector2.ZERO
	_viewport = Vector2.ZERO
	_moon_offset = Vector2.ZERO
	_z_slots.clear()
	_parallax_slots.clear()
