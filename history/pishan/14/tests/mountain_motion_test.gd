extends SceneTree

const MAP_SCENE: PackedScene = preload("res://maps/painted_map.tscn")
const PaintedMap = preload("res://maps/painted_map.gd")
const LAYERS: Array[String] = ["far", "mid", "sky"]
const TEST_BINDINGS: String = "res://tests/mountain_motion_defaults.cfg"
const EDGE_PX: float = 0.25
const PIN_ZONE_PX: float = 2.25
const REVERSE_PX: float = 0.45
const STEP_ERROR_PX: float = 1.05
const DRIFT_PX: float = 1.35

class Layer:
	var district: String
	var id: String
	var image: String
	var parallax: Vector2
	var repeated: bool
	var mirrored: bool
	var group: CanvasItem
	var sprites: Array[Sprite2D] = []
	var spans: Array[Vector2] = []
	var last_frame: int = -1
	var screen: Vector2
	var flipped: bool
	var offset_world: Vector2
	var edge_y: int = 0
	var margin_world: float = 0.0
	var residual: Vector2
	var drift_world: Vector2
	var walk_px: float = 0.0

var view: SubViewport
var world: PaintedMap
var player: CharacterBody2D
var camera: Camera2D
var art: Node2D
var graphical: bool
var layers: Array[Layer] = []
var far_images: Dictionary[String, String] = {}
var sprites_changed: bool = true
var district: String = ""
var phase: String = ""
var last_phase: String = ""
var last_process: int = -1
var frames: int = 0
var failures: int = 0
var transitions: int = 0
var swaps: int = 0
var repeat_frames: int = 0
var comparisons: int = 0
var peak_error: float = 0.0
var peak_drift: float = 0.0
var peak_gap: float = 0.0
var center_world: Vector2
var follow_direction: int = 0
var following: bool = false
var live_step_px: float = 0.0
var held_canvas: Transform2D
var held_player: Vector2

var photo_previous:Dictionary={}
var photo_travel:Dictionary={"sky":0.0,"far":0.0,"mid":0.0}
var photo_frames:=0

func _painted_samples(size:Vector2,zoom:Vector2,travel_px:Vector2)->int:
	var plinth=world.get_node_or_null("P09_Valley")
	if plinth==null or not plinth.is_visible_in_tree() or plinth.modulate.a<=0.0:
		photo_previous.clear()
		return 0
	photo_frames+=1
	var active:=0
	var travel:Vector2=center_world-Vector2(6060,3820)
	var ratios:=[Vector2.ZERO,Vector2.ZERO,Vector2(.044,.023),Vector2(.121,.053)]
	var tags:=["sky","moon","far","mid"]
	for index in 4:
		var plate:Sprite2D=plinth.sheets[index]
		if index in [2,3]:
			# The district renderer now owns both ridges. Any visible old
			# overlay revives the second drifting translucent mountain.
			_check(not plate.is_visible_in_tree(),"duplicate valley ridge "+tags[index])
			_check(world.hd_art.is_visible_in_tree(),"district ridge renderer is hidden")
			continue
		if not plate.is_visible_in_tree() or plate.texture==null or plate.modulate.a<=0.0:
			_fail("missing painted sheet "+tags[index])
			continue
		var tr:Transform2D=plate.get_global_transform_with_canvas()
		var rect:Rect2=tr*plate.get_rect()
		var gap:float=maxf(maxf(rect.position.x,rect.position.y),maxf(size.x-rect.end.x,size.y-rect.end.y))
		peak_gap=maxf(peak_gap,gap)
		_check(gap<=EDGE_PX,"painted edge "+tags[index]+" "+str(gap))
		var offset:Vector2=rect.get_center()-size*.5
		var margin:Vector2=(rect.size-size)*.5-Vector2(4,4)*zoom
		var target:Vector2=(Vector2(-56,41) if index==2 else Vector2(-43,97))*zoom-travel*ratios[index]*zoom
		if index<2:target=size*Vector2(.193,-.275)-(Vector2(1096.0/1536.0,190.0/1024.0)-Vector2(.5,.5))*rect.size
		var error:float=offset.distance_to(target.clamp(-margin,margin))
		peak_error=maxf(peak_error,error)
		_check(error<=STEP_ERROR_PX,"painted alignment "+tags[index]+" "+str(error))
		if photo_previous.has(index) and index!=1:
			comparisons+=1
			if phase=="walk":
				photo_travel[tags[index]]+=photo_previous[index].x-offset.x
		photo_previous[index]=offset
		if index!=1:active+=1
	return active

func _initialize() -> void:
	root.unfocusable = true
	_run.call_deferred()

func _run() -> void:
	graphical = DisplayServer.get_name() != "headless"
	view = SubViewport.new()
	view.size = Vector2i(1920, 1080)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.gui_embed_subwindows = true
	root.add_child(view)
	if graphical:
		var preview: TextureRect = TextureRect.new()
		preview.texture = view.get_texture()
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		root.add_child(preview)
		preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	world = MAP_SCENE.instantiate() as PaintedMap
	if world == null:
		_fail("could not instantiate the painted map")
		_finish()
		return
	world.child_entered_tree.connect(_isolate_controls)
	view.add_child(world)
	world.child_entered_tree.disconnect(_isolate_controls)
	player = world.player
	camera = world.camera
	art = world.hd_art
	if player == null or camera == null or art == null or not art.has_method(&"get_layer_metrics"):
		_fail("missing map player, camera or scenery")
		_finish()
		return
	_check(world.controls.get(&"settings_path") == TEST_BINDINGS, "isolated controls path")
	for tick in 90:
		await physics_frame
	node_added.connect(_sprite_changed)
	node_removed.connect(_sprite_changed)
	if graphical:
		RenderingServer.frame_post_draw.connect(_sample)
	await _advance("spawn", 4)
	_check(view.get_visible_rect().size == Vector2(1920, 1080), "1920x1080 viewport")
	_check(player.is_on_floor() and district == "foothill", "grounded foothill start")
	await _exercise_motion()
	await _cross_districts()
	_check(world.recoveries == 0, "route completed without a recovery")
	_check(frames >= 300 and comparisons >= (frames - 3) * LAYERS.size(), "insufficient canvas samples")
	_check(transitions == 2 and district == "foothill", "expected foothill to west and back without flicker")
	_check(repeat_frames > 0 or swaps > 0, "western route never exposed a mirrored edge")
	_finish()

func _isolate_controls(child: Node) -> void:
	if child == world.controls:
		child.set(&"settings_path", TEST_BINDINGS)

func _exercise_motion() -> void:
	var start: Vector2 = player.global_position
	var start_camera: Vector2 = center_world
	Input.action_press(&"move_right")
	await _advance("walk", 24)
	var walk_speed: float = player.velocity.x
	_check(player.global_position.x > start.x + 90.0 and center_world.x > start_camera.x + 30.0, "right walk and follow")
	var shifts: Dictionary[String, float] = {}
	for layer in layers:
		shifts[layer.id] = layer.walk_px + float(photo_travel.get(layer.id,0.0))
	_check(shifts.has_all(LAYERS) and shifts.mid > shifts.far and shifts.far > shifts.sky, "measured walk parallax depth order")
	Input.action_release(&"move_right")
	var stopped: float = player.global_position.x
	await _advance("short_stop", 6)
	_check(absf(player.global_position.x - stopped) < 1.0, "short stop")
	Input.action_press(&"move_right")
	await _advance("tap", 4)
	Input.action_release(&"move_right")
	await _advance("release", 3)
	Input.action_press(&"move_right")
	await _advance("run", 30)
	_check(walk_speed > 0.0 and player.velocity.x > walk_speed * 1.15, "double tap produced a run")
	Input.action_release(&"move_right")
	Input.action_press(&"move_left")
	start = player.global_position
	start_camera = center_world
	await _advance("reverse", 36)
	_check(player.global_position.x < start.x - 120.0 and center_world.x < start_camera.x - 20.0, "left reversal and follow")
	held_canvas = view.get_canvas_transform()
	held_player = player.global_position
	world.set_session_paused(true)
	await _advance("pause", 18)
	_check(player.velocity.is_zero_approx(), "pause stopped the moving player")
	world.set_session_paused(false)
	start_camera = center_world
	await _advance("resume", 14)
	_check(player.global_position.x < held_player.x - 50.0 and center_world.x < start_camera.x - 20.0, "held input resumed")
	Input.action_release(&"move_left")
	await _advance("brake", 6)
	start = player.global_position
	start_camera = center_world
	Input.action_press(&"jump")
	await _advance("rise", 14)
	Input.action_release(&"jump")
	_check(not player.is_on_floor() and player.global_position.y < start.y - 50.0, "real jump")
	await _advance("apex", 12)
	_check(center_world.y < start_camera.y - 30.0, "camera followed jump vertically")
	await _advance("land", 38)
	_check(player.is_on_floor() and center_world.y > start_camera.y - 30.0, "landing and camera return")

func _cross_districts() -> void:
	var turn: Vector2 = world.pixel_to_world([536.0, 477.0])
	var return_point: Vector2 = world.pixel_to_world([632.0, 443.0])
	Input.action_press(&"move_left")
	view.size = Vector2i(960, 540)
	await _advance("resize", 60)
	_check(view.get_visible_rect().size == Vector2(960, 540), "960x540 viewport")
	view.size = Vector2i(960, 720)
	await _advance("narrow", 360, turn.x)
	Input.action_release(&"move_left")
	await _advance("turn", 6)
	_check(view.get_visible_rect().size == Vector2(960, 720), "4:3 viewport")
	_check(player.is_on_floor() and player.global_position.distance_to(turn) < 24.0, "western switchback reached")
	# The 4:3 crop keeps both edges off-screen. Widen here to cross a repeated
	# mountain edge in the same scene before walking back through the blend.
	view.size = Vector2i(1440,720)
	await _advance("panorama",100)
	_check(view.get_visible_rect().size == Vector2(1440,720), "2:1 viewport")
	Input.action_press(&"move_right")
	Input.action_press(&"jump")
	await _advance("boundary_jump", 3)
	Input.action_release(&"jump")
	await _advance("enter_west", 43)
	_check(district == "west", "western ridge entered on foot")
	await _advance("leave_west", 150, return_point.x)
	Input.action_release(&"move_right")
	await _advance("settle", 60)
	_check(player.is_on_floor() and player.global_position.distance_to(return_point) < 24.0, "return landing reached")

func _advance(label: String, ticks: int, target_x: float = INF) -> void:
	phase = label
	var before: int = frames
	for tick in ticks:
		await physics_frame
		if not graphical:
			_sample()
		if absf(player.global_position.x - target_x) < 7.0:
			break
	_check(frames > before, "no completed frame during " + label)

func _sprite_changed(node: Node) -> void:
	if node is Sprite2D and is_instance_valid(art) and art.is_ancestor_of(node):
		sprites_changed = true

func _select_district(next: String) -> void:
	if not district.is_empty():
		transitions += 1
	district = next
	sprites_changed = true
	if far_images.has(district):
		return
	for id in LAYERS:
		var metrics: Dictionary = art.call(&"get_layer_metrics", id)
		if metrics.is_empty() or not metrics.get("parallax") is Vector2:
			_fail("missing layer metrics " + id)
			continue
		var layer: Layer = Layer.new()
		layer.district = district
		layer.id = id
		layer.image = String(metrics.image)
		layer.parallax = metrics.parallax
		_check(layer.parallax.is_finite(), "non-finite parallax " + id)
		layer.repeated = bool(metrics.repeat_x)
		layer.mirrored = layer.repeated and String(metrics.repeat_mode) == "mirror"
		if id == "far":
			far_images[district] = layer.image
		layers.append(layer)

func _index_sprites() -> void:
	sprites_changed = false
	var sprites: Array[Node] = art.find_children("*", "Sprite2D", true, false)
	var parents: Dictionary[String, Node] = {}
	for node in sprites:
		var sprite: Sprite2D = node as Sprite2D
		if sprite.texture != null and (sprite.is_visible_in_tree() or not parents.has(sprite.texture.resource_path)):
			parents[sprite.texture.resource_path] = sprite.get_parent()
	for layer in layers:
		layer.sprites.clear()
		layer.group = parents.get(far_images.get(layer.district, "")) as CanvasItem
		for node in sprites:
			var sprite: Sprite2D = node as Sprite2D
			if sprite.get_parent() == layer.group and sprite.texture != null and sprite.texture.resource_path == layer.image:
				layer.sprites.append(sprite)
		layer.spans.resize(layer.sprites.size())

func _sample() -> void:
	var process: int = Engine.get_process_frames()
	if process == last_process:
		return
	last_process = process
	frames += 1
	var before_failures: int = failures
	var canvas: Transform2D = view.get_canvas_transform()
	var size: Vector2 = view.get_visible_rect().size
	var zoom: Vector2 = Vector2(canvas.x.length(), canvas.y.length())
	if not canvas.is_finite() or is_zero_approx(canvas.determinant()) or view.get_camera_2d() != camera:
		_fail("invalid final canvas or inactive camera")
		return
	var previous: Vector2 = center_world
	center_world = canvas.affine_inverse() * (size * 0.5)
	var travel_px: Vector2 = (center_world - previous) * zoom if frames > 1 else Vector2.ZERO
	var camera_center: Vector2 = camera.get_screen_center_position()
	if not camera_center.is_finite() or (canvas * camera_center).distance_to(size * 0.5) > EDGE_PX:
		_fail("camera and canvas disagree camera=%s canvas_center=%s" % [camera_center, center_world])
	_check_follow(travel_px.x)
	var next_district: String = art.get(&"current_district")
	var changed: bool = district != next_district
	if changed:
		_select_district(next_district)
	if sprites_changed:
		_index_sprites()
	var active: int = 0
	var before_swaps: int = swaps
	for layer in layers:
		if _measure(layer, size, zoom, travel_px) and layer.district == district:
			active += 1
	var painted:=_painted_samples(size,zoom,travel_px)
	if not art.visible: active=painted
	if active != LAYERS.size():
		_fail("visible layers=%d expected=%d" % [active, LAYERS.size()])
	if changed or last_phase != phase or frames % 60 == 0 or swaps != before_swaps or (before_failures == 0 and failures > 0):
		_trace(canvas, zoom, camera_center)
	last_phase = phase

func _check_follow(step_x: float) -> void:
	if phase == "pause":
		if not view.get_canvas_transform().is_equal_approx(held_canvas) or not player.global_position.is_equal_approx(held_player):
			_fail("canvas or player moved while paused")
	else:
		if last_phase == "pause" and (_opposite(step_x, live_step_px) or absf(step_x) > 2.0 * absf(live_step_px) + 1.0):
			_fail("resume camera discontinuity before_px=%.3f after_px=%.3f" % [live_step_px, step_x])
		live_step_px = step_x
	var direction: int = int(signf(player.velocity.x))
	if direction != follow_direction:
		follow_direction = direction
		following = false
	if direction * step_x > REVERSE_PX:
		following = true
	elif following and direction * step_x < -REVERSE_PX:
		_fail("camera reversed during steady travel step_px=%.3f" % step_x)

func _measure(layer: Layer, size: Vector2, zoom: Vector2, travel_px: Vector2) -> bool:
	if not is_instance_valid(layer.group) or not layer.group.is_visible_in_tree() or layer.group.modulate.a <= 0.0:
		return false
	var count: int = 0
	var visible: bool = false
	var leftmost: Rect2
	var flipped: bool = false
	var gap: float = 0.0
	for sprite in layer.sprites:
		if not is_instance_valid(sprite) or not sprite.is_visible_in_tree() or sprite.texture == null:
			continue
		if sprite.texture.resource_path != layer.image or sprite.modulate.a * sprite.self_modulate.a <= 0.0:
			continue
		visible = true
		var transform: Transform2D = sprite.get_global_transform_with_canvas()
		var rect: Rect2 = transform * sprite.get_rect()
		if not transform.is_finite() or rect.size.x <= 0.0 or rect.size.y <= 0.0:
			_fail(layer.id + " invalid screen rectangle")
			continue
		if rect.end.x <= 0.0 or rect.position.x >= size.x:
			continue
		if layer.mirrored and sprite.region_enabled:
			var tile_width := sprite.texture.get_width() * transform.x.length()
			var left_edge := rect.get_center().x - 0.5 * tile_width
			var right_edge := left_edge + tile_width
			if left_edge > 0.0 or right_edge < size.x:
				_check(sprite.texture_repeat == CanvasItem.TEXTURE_REPEAT_MIRROR, "a visible plate edge must mirror the same image")
				repeat_frames += 1
		var mirrored: bool = sprite.flip_h != (transform.x.x < 0.0)
		if count > 0 and layer.mirrored:
			var seam: float = _unwrap(rect.position.x - leftmost.position.x, rect.size.x, true, flipped != mirrored)
			if absf(seam) > EDGE_PX:
				_fail("%s mirror discontinuity px=%.3f" % [layer.id, seam])
		if count == 0 or rect.position.x < leftmost.position.x:
			leftmost = rect
			flipped = mirrored
		var slot: int = count
		while slot > 0 and layer.spans[slot - 1].x > rect.position.x:
			layer.spans[slot] = layer.spans[slot - 1]
			slot -= 1
		layer.spans[slot] = Vector2(rect.position.x, rect.end.x)
		count += 1
		gap = maxf(gap, maxf(rect.position.y, size.y - rect.end.y))
	if count == 0:
		if visible or layer.district == district:
			_fail("no on-screen %s/%s sprite" % [layer.district, layer.id])
		return false
	var covered: float = 0.0
	for index in count:
		var span: Vector2 = layer.spans[index]
		gap = maxf(gap, span.x - covered)
		covered = maxf(covered, span.y)
	gap = maxf(gap, size.x - covered)
	peak_gap = maxf(peak_gap, gap)
	if gap > EDGE_PX:
		_fail("%s/%s uncovered viewport px=%.3f" % [layer.district, layer.id, gap])
	_motion(layer, leftmost, flipped, size, zoom, travel_px)
	return true

func _unwrap(delta: float, width: float, mirrored: bool, flip_changed: bool) -> float:
	var period: float = width * (2.0 if mirrored else 1.0)
	if mirrored and flip_changed:
		delta += width
	return wrapf(delta, -period * 0.5, period * 0.5)

func _previous_layer(layer: Layer) -> Layer:
	if layer.last_frame == frames - 1:
		return layer
	for other in layers:
		if other.last_frame == frames - 1 and other.id == layer.id and other.image == layer.image \
				and other.parallax == layer.parallax and other.mirrored == layer.mirrored:
			return other
	return null

func _motion(layer: Layer, rect: Rect2, flipped: bool, size: Vector2, zoom: Vector2, travel_px: Vector2) -> void:
	layer.screen = rect.get_center()
	var offset: Vector2 = layer.screen - size * 0.5
	var margin: float = maxf(0.0, (rect.size.y - size.y) * 0.5)
	var edge_y: int = int(signf(offset.y)) if margin - absf(offset.y) <= PIN_ZONE_PX else 0
	var prior: Layer = _previous_layer(layer)
	layer.residual = Vector2.ZERO
	if prior != null:
		comparisons += 1
		var previous: Vector2 = prior.offset_world * zoom
		var observed: Vector2 = offset - previous
		if layer.repeated:
			var unwrapped: float = _unwrap(observed.x, rect.size.x, layer.mirrored, flipped != prior.flipped)
			if layer.mirrored and flipped != prior.flipped and absf(observed.x - unwrapped) > rect.size.x * 0.5:
				swaps += 1
			observed.x = unwrapped
		if phase == "walk":
			layer.walk_px -= observed.x
		var expected: Vector2 = -travel_px * layer.parallax
		expected.y = clampf(previous.y + expected.y, -margin, margin) - previous.y
		if edge_y != 0 and edge_y == prior.edge_y:
			var pinned: float = float(edge_y) * (margin - prior.margin_world * zoom.y)
			if absf(observed.y - pinned) < absf(observed.y - expected.y):
				expected.y = pinned
		layer.residual = observed - expected
		layer.drift_world = prior.drift_world + layer.residual / zoom
		var drift: Vector2 = layer.drift_world * zoom
		var error: float = maxf(absf(layer.residual.x), absf(layer.residual.y))
		var accumulated: float = maxf(absf(drift.x), absf(drift.y))
		peak_error = maxf(peak_error, error)
		peak_drift = maxf(peak_drift, accumulated)
		var reverse: bool = _opposite(observed.x, expected.x) or _opposite(observed.y, expected.y)
		var stationary: bool = phase == "pause" or layer.parallax.is_zero_approx() \
			or (travel_px.length() < 0.05 and expected.length() < 0.05)
		if reverse or error > STEP_ERROR_PX or accumulated > DRIFT_PX or (stationary and observed.length() > EDGE_PX):
			_fail("%s/%s reverse=%s observed_px=%s expected_px=%s residual_px=%s drift_px=%s" % [
				layer.district, layer.id, reverse, observed, expected, layer.residual, drift])
		if edge_y != 0:
			layer.drift_world.y = 0.0
	else:
		layer.drift_world = Vector2.ZERO
	layer.offset_world = offset / zoom
	layer.flipped = flipped
	layer.edge_y = edge_y
	layer.margin_world = margin / zoom.y
	layer.last_frame = frames

func _opposite(actual: float, expected: float) -> bool:
	return absf(expected) > 0.02 and absf(actual) > REVERSE_PX and actual * expected < 0.0

func _trace(canvas: Transform2D, zoom: Vector2, camera_center: Vector2) -> void:
	var line: String = "MOUNTAIN_FRAME frame=%d phase=%s district=%s size=%s camera_world=%s camera_px=%s canvas_px=%s zoom=%s" % [
		frames, phase, district, view.size, camera_center, camera.get_global_transform_with_canvas().origin, canvas.origin, zoom]
	for layer in layers:
		if layer.last_frame == frames:
			line += " %s/%s_px=%s flip=%d residual_px=%s" % [layer.district, layer.id, layer.screen, int(layer.flipped), layer.residual]
	print(line)

func _check(condition: bool, message: String) -> void:
	if not condition:
		_fail(message)

func _fail(message: String) -> void:
	failures += 1
	if failures <= 12:
		printerr("FAIL MOUNTAIN_MOTION frame=%d phase=%s district=%s %s" % [frames, phase, district, message])

func _finish() -> void:
	for action in [&"move_left", &"move_right", &"jump"]:
		Input.action_release(action)
	if RenderingServer.frame_post_draw.is_connected(_sample):
		RenderingServer.frame_post_draw.disconnect(_sample)
	print("PAINTED samples=",photo_frames," walk=",photo_travel)
	print("MOUNTAIN_MOTION frames=%d comparisons=%d transitions=%d swaps=%d mirror_samples=%d max_residual_px=%.3f max_drift_px=%.3f max_gap_px=%.3f failures=%d" % [
		frames, comparisons, transitions, swaps, repeat_frames, peak_error, peak_drift, peak_gap, failures])
	view.queue_free()
	quit(0 if failures == 0 else 1)
