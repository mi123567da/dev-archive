extends RefCounted
## Position denotes the centre of the soles. Shelves are one-way from below.
const SPEED := 410.0
const GRAVITY := 1600.0
const JUMP := 636.0
const TETHER_REACH := 465.0
const DASH_SECONDS := 0.15
const PAD := 12.0
var pos := Vector2.ZERO
var velocity := Vector2.ZERO
var facing := 1
var floor_id := -1
var left_limit := 0.0
var right_limit := 1280.0
var air_jumps := 0
var grace := 0.0
var buffer := 0.0
var dash := 0.0
var dash_left := false
var swing := 0.0
var heavy := 0.0
var jump_lock := -1
var carry:=0.0
var age:=0.0
var ready_hook := -1
var tether := -1
var pull := Vector2.ZERO
var last_ring := -1
var target := Vector2.ZERO
var _pull_time := 0.0
var _cool := 0.0
var trail := PackedVector2Array()
var _extra := 0
var event := ""
var plunge := false

func reset(at: Vector2, ledges: Array, bonus: bool) -> void:
	pos = at
	carry=0.0
	velocity = Vector2.ZERO
	floor_id = floor_at(at, ledges)
	_extra = int(bonus)
	air_jumps = 1 + _extra
	grace = 0.10 if floor_id >= 0 else 0.0
	buffer = 0
	dash = 0
	dash_left = true
	swing = 0
	heavy = 0
	jump_lock = -1
	ready_hook = -1
	tether = -1
	last_ring = -1
	_cool = 0
	plunge = false
	trail.clear()

func add_jump() -> void:
	_extra = 1
	air_jumps += 1

static func floor_at(at: Vector2, ledges: Array) -> int:
	for i in ledges.size():
		var ledge: Array = ledges[i]
		if absf(at.y - ledge[1]) < 2.0 and at.x >= ledge[0]-PAD and at.x <= ledge[0]+ledge[2]+PAD:
			return i
	return -1

func select_ring(rings: Array, axis: float) -> int:
	var best := INF
	var choice := -1
	for i in rings.size():
		if i == last_ring: continue
		var off := Vector2(rings[i][0], rings[i][1]) - pos
		var distance := off.length()
		if distance > TETHER_REACH or distance < 58 or off.y > 98: continue
		if absf(axis) > 0.2 and off.x * axis < -48.0: continue
		var cost := distance * 0.75 + off.y * 0.25 - off.x * axis * 0.52
		if cost < best:
			choice = i
			best = cost
	return choice

func step(dt: float, axis: float, keys: Dictionary, land: Array, rings: Array, springs: Array, bow: bool, soul: bool) -> void:
	event = ""
	var was_on_floor := floor_id >= 0
	_cool = maxf(0.0, _cool - dt)
	swing = maxf(0.0, swing - dt)
	heavy = maxf(0.0, heavy - dt)
	buffer = 0.13 if keys.jump else maxf(0.0, buffer - dt)
	grace = 0.105 if was_on_floor else maxf(0.0, grace - dt)
	if absf(axis) > 0.18 and dash <= 0 and tether == -1: facing = 1 if axis > 0.0 else -1
	ready_hook = select_ring(rings, axis) if bow and tether < 0 and _cool <= 0.0 else -1
	if keys.shoot and ready_hook >= 0:
		carry=0
		tether = ready_hook
		last_ring = tether
		target = Vector2(rings[tether][0], rings[tether][1]) + Vector2(0, 52)
		pull = pos.direction_to(target)
		if absf(pull.x) > 0.15: facing = signi(roundi(pull.x * 10.0))
		_pull_time = 0.45
		buffer = 0.0
		dash = 0.0
		event = "pull"
	if tether >= 0:
		floor_id = -1
		var diff := target - pos
		_pull_time -= dt
		if diff.length() <= 1420.0 * dt or _pull_time <= 0:
			pos = target
			velocity = Vector2(axis * SPEED, -475.0)
			tether = -1
			air_jumps = 1 + _extra
			dash_left = true
			_cool = 0.13
			event = "cast"
		else:
			velocity = pull * 1420.0
			pos += velocity * dt
		_trace()
		return
	if keys.attack and swing == 0.0 and heavy == 0.0:
		swing = 0.36
		event = "sword"
	if keys.axe and heavy == 0.0 and swing == 0.0:
		heavy = 0.52
		event = "axe"
	if keys.dash and dash_left and _cool <= 0.0:
		carry=0
		dash_left = false
		dash = DASH_SECONDS
		_cool = 0.32
		event = "dash"
	if dash > 0:
		dash = maxf(0.0, dash - dt)
		velocity = Vector2(facing*840.0, 0.0)
	else:
		var accel := 4400.0 if was_on_floor or absf(axis) > 0.1 else 2900.0
		if not was_on_floor and not is_zero_approx(carry):
			age+=dt
			if absf(axis)>.04:carry=move_toward(carry,SPEED*axis,dt*5150.0)
			elif keys.down:carry=move_toward(carry,0.0,dt*2400.0)
			elif age>.16:carry=move_toward(carry,0.0,dt*215.0)
			velocity.x=carry
		else:
			velocity.x = move_toward(velocity.x, SPEED * axis, dt * accel)
		velocity.y = minf(1024.0, velocity.y + GRAVITY * dt)
		if buffer > 0.0:
			if keys.down and was_on_floor:
				jump_lock = floor_id
				grace = 0
				velocity.y = 146.0
				buffer = 0
			elif grace > 0.0 or air_jumps > 0:
				if grace <= 0.0: air_jumps -= 1
				jump_lock = -1
				carry=SPEED*axis if absf(axis)>.04 else facing*300.0
				age=0.0
				velocity.x=carry
				velocity.y = -JUMP
				for spr in springs:
					if absf(spr[0] - pos.x) < 53 and absf(spr[1] - pos.y) < 7:
						velocity.y = -1060.0
						break
				grace = 0.0
				buffer = 0.0
				event = "spring" if velocity.y < -JUMP else "jump"
		if soul and keys.float_held and velocity.y > 115.0:
			velocity.y = 115.0
	plunge = soul and keys.float_held and velocity.y >= 115.0
	var after := pos + velocity * dt
	if after.x < left_limit or after.x > right_limit:
		after.x = clampf(after.x,left_limit,right_limit)
		velocity.x = 0.0
	floor_id = -1
	if jump_lock >= 0 and pos.y > land[jump_lock][1] + 4.0: jump_lock = -1
	if velocity.y >= 0.0:
		for i in land.size():
			var item: Array = land[i]
			if i == jump_lock or after.x < item[0] - PAD or after.x > item[0] + item[2] + PAD: continue
			if pos.y <= item[1]+0.01 and after.y >= item[1]:
				after.y = item[1]
				velocity.y = 0.0
				carry=0
				floor_id = i
				air_jumps = 1 + _extra
				last_ring = -1
				if dash <= 0: dash_left = true
				if not was_on_floor: event = "land"
	pos = after
	if pos.y < 75.0:
		pos.y = 75.0
		velocity.y = maxf(0, velocity.y)
	_trace()

func _trace() -> void:
	if dash > 0 or tether >= 0 or plunge or velocity.y < -710.0:
		trail.append(pos - Vector2(0, 36))
		if trail.size() > 10: trail.remove_at(0)
	elif not trail.is_empty():
		trail.remove_at(0)
