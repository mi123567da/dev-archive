extends SceneTree

const CODES := {"A":KEY_A,"D":KEY_D,"S":KEY_S,"W":KEY_W,"R":KEY_SPACE,"K":KEY_K,"V":KEY_V,"E":KEY_E,"C":KEY_CTRL,"G":KEY_G}
var output: String
var mode: String
var pressed := ""
var timeline: FileAccess
var strokes: FileAccess
var pixels: FileAccess
var game
var frame := 0
var fault := false
var trace := []
var transitions := []
var acquired := []
var hits := 0
var step_count := 0
var viewport_size: Vector2i

func _initialize() -> void:
	run.call_deferred()

func key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	event.echo = false
	event.ctrl_pressed = code == KEY_CTRL and down
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	strokes.store_csv_line(PackedStringArray([str(frame),str(Engine.get_physics_frames()),OS.get_keycode_string(code),str(down)]))

func send(keys: String) -> void:
	for button: String in CODES:
		if button in pressed and button not in keys: key(CODES[button],false)
	for button: String in CODES:
		if button in keys and button not in pressed: key(CODES[button],true)
	pressed = keys

func fail(message: String) -> void:
	fault = true
	print("FAILED ",message)

func save_frame() -> void:
	var picture := root.get_texture().get_image()
	if picture.get_size()!=viewport_size:
		fail("viewport "+str(picture.get_size()))
		return
	if mode=="movie":
		picture.convert(Image.FORMAT_RGB8)
		pixels.store_buffer(picture.get_data())
		if pixels.get_error()!=OK: fail("RGB write error")
	else:
		if picture.save_png(output.path_join("frames/%04d.png"%frame))!=OK: fail("PNG write error")

func run() -> void:
	var args := OS.get_cmdline_user_args()
	output=args[0].replace("\\","/")
	mode=args[1]
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(output.path_join("shot.json")))
	viewport_size = Vector2i(spec.width,spec.height)
	var actual := OS.get_user_data_dir().replace("\\","/")
	print("SAVE ",actual," MODE ",mode," SHOT ",spec.room)
	if not actual.begins_with(output+"/APPDATA/") or OS.get_environment("APPDATA").replace("\\","/")!=output+"/APPDATA" or Engine.physics_ticks_per_second!=60:
		print("BAD_SANDBOX")
		quit(3)
		return
	strokes=FileAccess.open(output.path_join("keys.csv"),FileAccess.WRITE)
	strokes.store_line("frame,tick,key,down")
	timeline=FileAccess.open(output.path_join("trace.csv"),FileAccess.WRITE)
	timeline.store_line("frame,tick,buttons,room,x,y,vx,vy,floor,action,hook,pose,pose_frame,face,seed_count,enemies_gone,warp,health_delay,open")
	if mode=="movie": pixels=FileAccess.open(output.path_join("frames.rgb"),FileAccess.WRITE)
	seed(121914)
	game=load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(game)
	for count in 24: await process_frame
	var button := root.gui_get_focus_owner() as Button
	if button==null or button.disabled or not button.text.contains("继续旅程"):
		print("CONTINUE_UNAVAILABLE ",game.page," ",button.text if button else "none")
		quit(4)
		return
	await physics_frame
	key(KEY_ENTER,true)
	await process_frame
	key(KEY_ENTER,false)
	for count in int(spec.warm):
		if spec.has("crop") and count==2: send("G")
		if spec.has("crop") and count==6: send("")
		await process_frame
	if game.page!="lotus" or game._cave==null or game._cave.room!=spec.room or game._cave.mode!="travel":
		print("WRONG_ROOM ",game.page," ",game._cave.room if game._cave else "none")
		quit(5)
		return
	var cave = game._cave
	if spec.has("crop") and cave.show_route: fail("G did not toggle guide")
	var previous_pos: Vector2 = cave.motor.pos
	var previous_room: String = cave.room
	var previous_inv: float = cave.invulnerable
	var previous_gone := 0
	var previous_seeds: int = cave.seeds.size()
	var last_tick := -1
	var initial_pos: Vector2 = previous_pos
	var initial_floor: int = cave.motor.floor_id
	print("START ",cave.room," ",initial_pos," focus=",button.text if is_instance_valid(button) else "continue"," flags=",cave.flags)
	for block: String in spec.play.split(" "):
		var keys := block.rstrip("0123456789")
		var duration := block.substr(keys.length()).to_int()
		if keys=="-": keys=""
		for count in duration:
			await physics_frame
			frame+=1
			send(keys)
			if mode=="dry": await process_frame
			else: await RenderingServer.frame_post_draw
			var tick := Engine.get_physics_frames()
			if last_tick>=0 and tick!=last_tick+1: fail("physics gap at %d"%frame)
			last_tick=tick
			if game.page!="lotus" or not is_instance_valid(cave) or cave.mode!="travel":
				fail("scene exited early")
				break
			var motor = cave.motor
			var foot: Vector2 = motor.pos
			var action: String = motor.event if cave.warp<=0.0 else ""
			var gone := 0
			for foe: Dictionary in cave.foes:
				if foe.gone: gone+=1
			if cave.room!=previous_room:
				if cave.warp<=0.0 or cave.warp>0.21: fail("unexpected room change")
				transitions.append([frame,previous_room,cave.room])
				action="door"
			elif foot.distance_to(previous_pos)>26.0 or (cave.invulnerable>1.0 and cave.invulnerable>previous_inv+0.2):
				fail("fall or rescue at %d"%frame)
				action="rescue"
			if gone>previous_gone:
				hits+=gone-previous_gone
				action+=" hit"
			if cave.seeds.size()>previous_seeds:
				action+=" seed"
				acquired.append(cave.room)
			if not action.is_empty():
				trace.append([frame,action.strip_edges(),roundi(foot.x),roundi(foot.y),motor.floor_id])
			var ink=cave.hero.ink
			timeline.store_csv_line(PackedStringArray([frame,tick,keys,cave.room,foot.x,foot.y,motor.velocity.x,motor.velocity.y,motor.floor_id,action.strip_edges(),motor.ready_hook,ink.painting,ink.sample,motor.facing,cave.seeds.size(),gone,cave.warp,cave.invulnerable,str(cave.opened)]))
			if mode=="movie" or (mode=="probe" and (frame==1 or frame%25==0 or not action.is_empty() or float(frame) in spec.preview or frame==int(spec.ticks))):
				save_frame()
			step_count+=1
			previous_pos=foot
			previous_room=cave.room
			previous_inv=cave.invulnerable
			previous_gone=gone
			previous_seeds=cave.seeds.size()
		if not is_instance_valid(cave): break
	send("")
	timeline.close()
	strokes.close()
	if pixels: pixels.close()
	if not is_instance_valid(cave):
		quit(6)
		return
	var result := {"room":spec.room,"start":str(initial_pos),"start_floor":initial_floor,"end_room":cave.room,"end":str(cave.motor.pos),"end_floor":cave.motor.floor_id,"ticks":step_count,"hits":hits,"events":trace,"doors":transitions,"seeds":acquired,"open":cave.opened.duplicate(),"fault":fault}
	var report := FileAccess.open(output.path_join("result.json"),FileAccess.WRITE)
	report.store_string(JSON.stringify(result,"\t"))
	report.close()
	print("TAKE_DONE ",JSON.stringify(result))
	var invalid: bool = fault or step_count!=int(spec.ticks) or initial_floor<0 or result.end_floor<0 or not pressed.is_empty()
	game.queue_free()
	for count in 4: await process_frame
	quit(2 if invalid else 0)
