extends SceneTree
func _initialize() -> void:
 run.call_deferred()
func run() -> void:
 var scene = load("res://audio_v2/audition.tscn").instantiate()
 root.add_child(scene)
 await create_timer(.5).timeout
 await RenderingServer.frame_post_draw
 var path = ProjectSettings.globalize_path("res://../evidence/audition_ui.png")
 var result = root.get_texture().get_image().save_png(path)
 print("UI_CAPTURE=",result)
 scene.queue_free()
 await create_timer(.2).timeout
 quit(result)
