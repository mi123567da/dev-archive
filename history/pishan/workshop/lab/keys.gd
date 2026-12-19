extends SceneTree
const HOST := preload("res://lab/host.gd")
var host := HOST.new()
var errors := 0
var seen := 0

func _initialize() -> void:
	call_deferred("_test")

func _key(key:Key, expected:String) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = true
	root.push_input(event)
	await process_frame
	event.pressed = false
	root.push_input(event)
	await physics_frame
	await physics_frame
	var actual: String = host.active.room if host.active is HOST.CAVES else host.active.state.stage
	if actual!=expected:
		printerr("FAIL: ",OS.get_keycode_string(key)," -> ",actual," expected ",expected)
		errors+=1
	else:
		print("PASS ",OS.get_keycode_string(key)," -> ",actual)
	seen+=1

func _test() -> void:
	root.content_scale_size = Vector2i(1280,720)
	root.add_child(host)
	host.manual = true
	host.cave("fern",false)
	await physics_frame
	await _key(KEY_F2,"core_taken")
	await _key(KEY_F3,"fire")
	await _key(KEY_F4,"bridge")
	await _key(KEY_F5,"pool")
	await _key(KEY_F6,"sealed")
	await _key(KEY_F1,"fern")
	var rooms := HOST.GRAPH.ROOMS.keys()
	for n in range(1,18):
		await _key(KEY_PAGEDOWN,rooms[n%17])
	await _key(KEY_PAGEUP,rooms[16])
	for channel in host.find_children("*","AudioStreamPlayer",true,false):
		channel.stop()
		channel.stream = null
	host.queue_free()
	await process_frame
	var until := Time.get_ticks_msec()+160
	while Time.get_ticks_msec()<until:
		OS.delay_msec(4)
		await process_frame
	print("KEYS checks=",seen," failures=",errors)
	quit(int(errors!=0))
