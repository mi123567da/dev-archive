extends "res://player.gd"
## Optional replacement script for an integration WORK COPY's Player node.
## The original player.gd is inherited, never edited by this additive package.

const BOW_PRESENTATION_SCRIPT := preload("res://bow/bow_presentation.gd")
const SWORD_PRESENTATION_SCRIPT := preload("res://sword/sword_presentation.gd")
@export var enable_sword_presentation := true
@export var body_frame_paths: PackedStringArray = [
	"res://assets/hero/sword_body/frame_00.png", "res://assets/hero/sword_body/frame_01.png",
	# Hold the chest-level recovery pose across both recovery samples.
	"res://assets/hero/sword_body/frame_02.png", "res://assets/hero/sword_body/frame_04.png",
	"res://assets/hero/sword_body/frame_04.png", "res://assets/hero/sword_body/frame_05.png"]
var bow_presentation: Node2D
var _bow_body_active := false
var sword_presentation: Node2D
var _sword_body: Sprite2D
var _body_textures: Array[Texture2D] = []
var _body_active := false
var _body_facing := -1
var _previous_hero_visible := true


func _ready() -> void:
	super._ready()
	sword_presentation = SWORD_PRESENTATION_SCRIPT.new()
	sword_presentation.name = "SwordPresentation"
	add_child(sword_presentation)
	_sword_body = Sprite2D.new()
	_sword_body.name = "SwordBodyExternalArt"
	_sword_body.centered = false
	_sword_body.offset = -Vector2(256, 480)
	_sword_body.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_sword_body.hide()
	add_child(_sword_body)
	_load_body_frames()
	sword_presentation.pose_sampled.connect(_on_body_pose_sampled)
	sword_presentation.presentation_completed.connect(_end_body_pose)
	# Let this adapter select one body for each accepted event.
	var legacy_sword := Callable(hero_rig, "_on_sword_swung")
	if sword_swung.is_connected(legacy_sword): sword_swung.disconnect(legacy_sword)
	sword_swung.connect(_on_accepted_sword_swing)
	bow_presentation = BOW_PRESENTATION_SCRIPT.new()
	bow_presentation.name = "BowPresentation"
	add_child(bow_presentation)
	if bow_presentation.is_available():
		# Replace only the old shoot artwork; keep all locomotion and other actions.
		var legacy_shoot := Callable(hero_rig, "_on_bullet_fired")
		if bullet_fired.is_connected(legacy_shoot): bullet_fired.disconnect(legacy_shoot)
		bullet_fired.connect(_on_accepted_bow_shot)
	weapons_v2.attack_started.connect(_on_bow_competing_weapon)


func _physics_process(delta: float) -> void:
	# Advance previous visuals first. A newly accepted swing below remains at t=0
	# for its first render instead of skipping its initial frame in this same tick.
	if is_instance_valid(sword_presentation):
		if controls_frozen or not enable_sword_presentation:
			sword_presentation.reset_transient()
			_end_body_pose()
		else:
			sword_presentation.advance_unpaused(delta)
	if is_instance_valid(bow_presentation):
		if _body_active or weapons_v2.phase != "idle":
			reset_bow_presentation()
		elif not controls_frozen:
			bow_presentation.advance_bow(delta, facing, can_shoot and Input.is_action_pressed("shoot"))
			_sync_bow_body_visibility()
	super._physics_process(delta)
	if _body_active and is_stealth_active():
		reset_sword_presentation()
	if is_instance_valid(bow_presentation): bow_presentation.sync_direction(facing)


func _on_accepted_sword_swing(hits: int) -> void:
	if controls_frozen or weapons_v2.phase != "idle":
		return
	if not _can_use_presentation():
		hero_rig.play_action(&"sword")
		return
	reset_bow_presentation()
	_body_facing = facing
	if not _body_active:
		_previous_hero_visible = hero_rig.visible
	_body_active = true
	hero_rig.hide()
	_sword_body.show()
	sword_presentation.play_accepted_swing(facing, hits, sword_combo_step)
	weapons_v2.hide()


func reset_air_jumps() -> void:
	super.reset_air_jumps()
	reset_sword_presentation()
	reset_bow_presentation()


func reset_sword_presentation() -> void:
	## Integration hook for hurt/revive/scene transitions without changing combat.
	if is_instance_valid(sword_presentation):
		sword_presentation.reset_transient()
	_end_body_pose()


func _draw() -> void:
	# Avoid doubling the old 86-unit line sword with the new art. Missing art falls
	# back to the inherited original drawing; no placeholder artwork is generated.
	if not _can_use_presentation():
		super._draw()


func _notification(what: int) -> void:
	# Trial pause disables Player's parent before setting controls_frozen. Physics
	# polling alone cannot clear visuals in that state; notifications run immediately.
	if what == NOTIFICATION_DISABLED or what == NOTIFICATION_PAUSED:
		if is_instance_valid(sword_presentation):
			sword_presentation.reset_transient()
		_end_body_pose()


func _load_body_frames() -> void:
	_body_textures.clear()
	if body_frame_paths.size() != 6:
		return
	for path: String in body_frame_paths:
		if not ResourceLoader.exists(path):
			_body_textures.clear()
			return
		var texture: Texture2D = load(path) as Texture2D
		if texture == null or texture.get_size() != Vector2(512, 512):
			_body_textures.clear()
			return
		_body_textures.append(texture)


func _can_use_presentation() -> bool:
	return enable_sword_presentation and is_instance_valid(sword_presentation) and sword_presentation.has_held_art() and _body_textures.size() == 6 and str(sword_presentation.debug_state()["clip_id"]) == "body_wave1_6"


func _on_body_pose_sampled(frame_index: int, _phase: String) -> void:
	if not _body_active or frame_index < 0 or frame_index >= _body_textures.size():
		return
	_sword_body.texture = _body_textures[frame_index]
	_sword_body.scale = Vector2(-float(_body_facing), 1.0) * (72.0 / 410.0)


func _end_body_pose() -> void:
	if is_instance_valid(_sword_body):
		_sword_body.hide()
	if _body_active and is_instance_valid(hero_rig):
		hero_rig.visible = _previous_hero_visible
	_body_active = false
	if is_instance_valid(weapons_v2): weapons_v2.visible = not _bow_body_active


func _on_accepted_bow_shot(_bullet: Node) -> void:
	if controls_frozen or weapons_v2.phase != "idle" or not is_instance_valid(bow_presentation): return
	reset_sword_presentation()
	bow_presentation.on_actual_shot(facing)
	_sync_bow_body_visibility()


func _on_bow_competing_weapon(weapon: String) -> void:
	if weapon == "axe":
		reset_bow_presentation()
		reset_sword_presentation()


func reset_bow_presentation() -> void:
	if is_instance_valid(bow_presentation): bow_presentation.clear_bow()
	_sync_bow_body_visibility()


func _sync_bow_body_visibility() -> void:
	var active: bool = is_instance_valid(bow_presentation) and bow_presentation.visible
	if active and is_instance_valid(hero_rig): hero_rig.hide()
	elif _bow_body_active and not _body_active and is_instance_valid(hero_rig): hero_rig.show()
	_bow_body_active = active
	if is_instance_valid(weapons_v2): weapons_v2.visible = not active and not _body_active
