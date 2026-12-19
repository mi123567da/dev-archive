extends SceneTree

const RIGHT := Vector2(300,200)
const HIGH := Vector2(300,100)
var bow := preload("res://bow/archery.gd").new()
var mouse := InputEventMouseButton.new()
var key := InputEventKey.new()
var pad := InputEventJoypadButton.new()
var shots: Array[Dictionary] = []
var failures := 0
var checks := 0

func _initialize() -> void:
	_run.call_deferred()

func _send(binding: InputEvent, down: bool, at := RIGHT) -> void:
	var event = binding.duplicate()
	if event is InputEventMouse: event.position = at
	if not event is InputEventMouseMotion: event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	bow.observe(event)

func _steps(count: int) -> void:
	for frame in count:
		await physics_frame
		var shot := bow.update_draw(1.0/60.0,true,1)
		if not shot.is_empty(): shots.append(shot)

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL: ",label)

func _run() -> void:
	root.add_child(bow)
	bow.position = Vector2(200,200)-bow.origin
	mouse.button_index = MOUSE_BUTTON_RIGHT
	key.keycode = KEY_J
	pad.button_index = JOY_BUTTON_X
	if not InputMap.has_action("shoot"): InputMap.add_action("shoot")
	InputMap.action_erase_events("shoot")
	for binding in [mouse,key,pad]: InputMap.action_add_event("shoot",binding)
	_send(mouse,true)
	await _steps(62)
	_send(mouse,false)
	_send(InputEventMouseMotion.new(),false,HIGH)
	_send(mouse,true,HIGH)
	await _steps(1)
	_check(shots.size()==1 and shots[0].velocity==Vector2(2100,0) and shots[0].gravity==68,"same-step re-press preserves first release")
	await _steps(7)
	_check(not bow.drawing and bow.cooldown>0,"cooldown not shortened")
	await _steps(1)
	_check(bow.drawing and is_equal_approx(bow.charge,1.0/60.0),"fresh draw on ready")
	_send(mouse,false,HIGH)
	await _steps(1)
	_check(shots.size()==2 and shots[-1].velocity.y<0,"next aim follows mouse")
	_send(mouse,true)
	await _steps(7)
	_send(mouse,false)
	await _steps(2)
	_check(shots.size()==2 and not bow.drawing,"release inside cooldown never queues a shot")
	shots.clear()
	_send(mouse,true)
	_send(key,true)
	await _steps(5)
	_send(mouse,false)
	await _steps(1)
	_check(shots.is_empty() and bow.drawing,"J still holds shoot")
	_send(key,false)
	_send(InputEventMouseMotion.new(),false,HIGH)
	await _steps(10)
	_check(shots.size()==1 and shots[0].velocity.y==0,"final J release locks pointer")
	shots.clear()
	_send(pad,true)
	await _steps(4)
	_send(InputEventMouseMotion.new(),false,HIGH+Vector2.RIGHT)
	await _steps(1)
	_check(bow.drawing and bow.aim==Vector2.RIGHT,"mouse nudge cannot steal pad draw")
	_send(pad,false)
	_send(mouse,true,HIGH)
	await _steps(10)
	_check(shots.size()==1 and shots[0].velocity.y==0 and bow.drawing and bow.aim.y<0,"pad release then mouse handoff")
	bow.cancel()
	await _steps(10)
	_send(mouse,false)
	await _steps(1)
	_check(shots.size()==1 and not bow.drawing,"cancel while held requires a fresh press")
	print("BOW_INPUT_EDGES checks=",checks," failures=",failures)
	quit(1 if failures else 0)
