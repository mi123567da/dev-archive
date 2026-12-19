extends Node
## One pause controller per gameplay camera, shared by the cached district skies.

var _camera: Camera2D
var _held := false
var _idle_was_enabled := false
var _physics_was_enabled := false

func _ready() -> void:
	_camera = get_parent() as Camera2D
	# The map samples the camera at priority 0. Update the pause gate, then
	# let Camera2D finish its scroll update before the map samples the center.
	_camera.process_priority = -1
	process_priority = -2
	process_physics_priority = _camera.process_physics_priority - 1
	_sync_pause()

func _process(_delta: float) -> void:
	_sync_pause()

func _physics_process(_delta: float) -> void:
	_sync_pause()

func is_world_paused() -> bool:
	return bool(_camera.get_parent().get("controls_frozen"))

func _sync_pause() -> void:
	var should_hold := is_world_paused()
	if _held == should_hold:
		return
	_held = should_hold
	# Preserve Camera2D's smoothed position and the configured process callback.
	if _held:
		_idle_was_enabled = _camera.is_processing_internal()
		_physics_was_enabled = _camera.is_physics_processing_internal()
		_camera.set_process_internal(false)
		_camera.set_physics_process_internal(false)
	else:
		_camera.set_process_internal(_idle_was_enabled)
		_camera.set_physics_process_internal(_physics_was_enabled)
