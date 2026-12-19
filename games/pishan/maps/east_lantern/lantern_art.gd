extends Node2D
## Local (0, 0) is the fixed target center. The foot of the post is 69 units below it.

const POST := preload("art/ridge_post.svg")
const CAGE := preload("art/wind_lantern.svg")
const LIT_PANES := preload("art/lit_panes.svg")
const HALO := preload("art/halo.svg")
const RIBBON := preload("art/silk.svg")
const IGNITION_SECONDS := 0.28
const SILK_COOL := Color("a28487")
const SILK_WARM := Color("ffb277")

var _lit := false
var _paused := false
var _light := 0.0
var _wind_time := 0.0
var _cage: Node2D
var _halo: Sprite2D
var _panes: Sprite2D
var _long_silk: Sprite2D
var _short_silk: Sprite2D

func set_lit(value: bool, instant := false) -> void:
	_lit = value
	if instant or not is_node_ready():
		_light = 1.0 if _lit else 0.0
		if is_node_ready():
			_update_art()

## Mirrors the map's menu pause, which leaves the SceneTree running.
func set_paused(value: bool) -> void:
	_paused = value
	set_process(not _paused)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_halo = _add_art(self, HALO, Vector2(-62, -55))
	_add_art(self, POST, Vector2(-51, -45))
	_cage = Node2D.new()
	add_child(_cage)
	_long_silk = _add_art(_cage, RIBBON, Vector2(8, 18), Vector2(-4, -2))
	_short_silk = _add_art(_cage, RIBBON, Vector2(14, 16), Vector2(-4, -2))
	_short_silk.scale *= 0.72
	_add_art(_cage, CAGE, Vector2(-24, -33))
	_panes = _add_art(_cage, LIT_PANES, Vector2(-24, -33))
	set_process(not _paused)
	_update_art()

func _process(delta: float) -> void:
	_wind_time += delta
	_light = move_toward(_light, 1.0 if _lit else 0.0, delta / IGNITION_SECONDS)
	_update_art()

func _update_art() -> void:
	# Rotate around the target so the wick stays aligned with the registered hit.
	_cage.rotation = 0.052 * sin(_wind_time * 1.8) + 0.022 * sin(_wind_time * 3.1)
	_long_silk.rotation = -0.25 + 0.23 * sin(_wind_time * 2.6) + 0.10 * sin(_wind_time * 4.7)
	_short_silk.rotation = -0.69 + 0.22 * sin(_wind_time * 2.6 - 0.7)
	var warmth := smoothstep(0.0, 1.0, _light)
	_panes.visible = _light > 0.0
	_halo.visible = _panes.visible
	_halo.modulate.a = warmth
	_panes.modulate.a = warmth
	_long_silk.modulate = SILK_COOL.lerp(SILK_WARM, warmth * 0.90)
	_short_silk.modulate = SILK_COOL.darkened(0.11).lerp(SILK_WARM, warmth * 0.67)

func _add_art(parent: Node2D, texture: Texture2D, at: Vector2, offset_px := Vector2.ZERO) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = texture
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	sprite.centered = false
	sprite.offset = offset_px * 2.0
	sprite.position = at
	sprite.scale = Vector2(0.5, 0.5)
	parent.add_child(sprite)
	return sprite
