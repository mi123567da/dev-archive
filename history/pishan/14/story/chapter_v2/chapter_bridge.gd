extends Node
## Opt-in bridge. Shared-file wiring is shipped as a separate patch only.
const SCENE := preload("res://story/chapter_v2/forge_rescue.tscn")
const STATE := preload("res://story/chapter_v2/chapter_state.gd")
const KEY := "chapter_v2_west_forge"
var map: Node2D
var chapter: Node2D
var active := false

func bind_map(host: Node2D) -> void:
	map = host

func enter() -> void:
	if active or map.session_paused or map.map_open or map.controls.settings_open or map.trial_active:
		return
	if not map.has_bow:
		map._say("先到东峰取弓，再来西峰救出工人。")
		return
	var saved: Variant = map.world_state.get(KEY, {})
	if map.has_axe and (not saved is Dictionary or saved.is_empty()):
		map._say("已有开山斧。" + _next_stop())
		return
	if not saved is Dictionary or not saved.is_empty() and not STATE.valid(saved):
		map._say("本章进度格式无效，未覆盖现有旅程记录。")
		return
	active = true
	map.set_session_paused(true)
	map.hide()
	map.get_node("PaintedMapHUD").hide()
	var session := map.get_parent()
	if session.get("_layer") != null: session._layer.hide()
	chapter = SCENE.instantiate()
	chapter.embedded_mode = true
	chapter.initial_snapshot = saved.duplicate(true)
	chapter.external_controls = map.controls
	chapter.progress_changed.connect(_on_progress)
	chapter.returned.connect(leave)
	map.get_parent().add_child(chapter)
	# Campaign persistence uses its existing world_state field and safe forge anchor.
	map.checkpoint_keys.mountain = "forge"
	map.checkpoint_positions.mountain = map.landmark_position("forge") - Vector2(0, 2)
	_on_progress(chapter.state.snapshot())

func _on_progress(snapshot: Dictionary) -> void:
	map.world_state[KEY] = snapshot.duplicate(true)
	if snapshot.stage == "completed":
		map.has_axe = true
		map.player.can_axe = true
		map._refresh_prompts()
	map.campaign_changed.emit()

func leave() -> void:
	if not active:
		return
	_on_progress(chapter.state.snapshot())
	chapter.queue_free()
	active = false
	map.show()
	map.get_node("PaintedMapHUD").show()
	var session := map.get_parent()
	if session.get("_layer") != null: session._layer.show()
	map.camera.make_current()
	map.player.global_position = map.landmark_position("forge") - Vector2(0, 2)
	map.player.reset_air_jumps()
	map.player.suppress_gameplay_actions_once()
	map.camera.reset_smoothing()
	map.set_session_paused(false)
	map._say("开山斧已铸成。" + _next_stop() if map.has_axe else "已返回炉庭，可继续本章。")

func _next_stop() -> String:
	if map.won: return "工坊的灯还为你亮着。"
	return "沿中央古道去山顶。" if map.has_soul else "回山脚，入幽冥寻母。"

func _exit_tree() -> void:
	if is_instance_valid(chapter):
		chapter.queue_free()
