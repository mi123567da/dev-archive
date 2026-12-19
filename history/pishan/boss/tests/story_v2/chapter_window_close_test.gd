extends SceneTree
const SCENE := preload("res://story/chapter_v2/forge_rescue.tscn")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var scene := SCENE.instantiate()
	scene.save_path = "res://story/chapter_v2/.local/title-close-test.json"
	root.add_child(scene)
	await process_frame
	print("TITLE_CLOSE_REQUEST sent from real unopened chapter title")
	scene.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	await create_timer(0.5).timeout
	printerr("FAIL: title ignored close request")
	quit(1)
