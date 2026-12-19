extends SceneTree
## Re-open only the one candidate clip. This does not install a player or modify a game.
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size()!=1:
		fail("manifest path")
		return
	var manifest_path := args[0].replace("\\","/")
	var base := manifest_path.get_base_dir()
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	if not data is Dictionary or data.get("id")!="heng/forge/left" or data.get("frames",[]).size()!=36:
		fail("manifest")
		return
	var bank:=SpriteFrames.new()
	var clip:=&"heng_forge_left"
	bank.add_animation(clip)
	bank.set_animation_loop(clip,false)
	bank.set_animation_speed(clip,data.fps)
	var duration := 0.0
	var events := 0
	for i in 36:
		var frame: Dictionary=data.frames[i]
		if frame.file!=("strike_%02d.png"%i):
			fail("frame sequence")
			return
		var path:=base.path_join(frame.file)
		if FileAccess.get_sha256(path)!=frame.sha256:
			fail("frame hash")
			return
		var image:=Image.load_from_file(path)
		if image==null or image.get_size()!=Vector2i(512,512) or image.get_format()!=Image.FORMAT_RGBA8:
			fail("RGBA")
			return
		var rect:=image.get_used_rect()
		if rect.size.x<80 or rect.end.y>465 or rect.end.y<463 or rect.position.y<2:
			fail("frame foot / bounds")
			return
		if frame.event=="impact":
			events+=1
			if i!=18 or absf(frame.edge[0]-100.0)>0.001 or absf(frame.edge[1]-156.0)>0.001:
				fail("impact")
				return
		bank.add_frame(clip,ImageTexture.create_from_image(image),frame.ms*0.001*data.fps)
		duration+=bank.get_frame_duration(clip,i)/bank.get_animation_speed(clip)
	if events!=1 or bank.get_frame_count(clip)!=36 or absf(duration-1.5)>0.001:
		fail("clip timing")
		return
	print("SAMPLE_OK ",clip," 36 RGBA frames at 24 fps, duration=",duration," s, impact=18 once, origin=(256,464)")
	quit(0)

func fail(msg: String)->void:
	push_error(msg)
	quit(1)

