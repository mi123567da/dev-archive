extends Node2D
## One-shot world-space cue. Add to the map before calling reveal on the main thread.

const Ribbon = preload("res://maps/east_lantern/fx/warm_ribbon.gd")
const DURATION := 1.15

var _ribbon: Node2D
var _elapsed := 0.0
var _paused := false

func _init() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE

func _ready() -> void:
	set_process(false)

func reveal(from_world: Vector2, to_world: Vector2) -> void:
	if not is_inside_tree() or _ribbon != null or is_queued_for_deletion():
		return
	if not from_world.is_finite() or not to_world.is_finite():
		queue_free()
		return

	_ribbon = Ribbon.new()
	_ribbon.top_level = true
	_ribbon.z_as_relative = false
	_ribbon.z_index = 6
	_ribbon.visibility_layer = visibility_layer
	add_child(_ribbon)
	_ribbon.global_transform = Transform2D(0.0, from_world)
	_ribbon.configure(to_world - from_world, DURATION)
	set_process(not _paused)

func set_paused(value: bool) -> void:
	_paused = value
	set_process(_ribbon != null and not _paused)

func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= DURATION:
		queue_free()
		return
	_ribbon.advance(_elapsed)
