extends SceneTree
func _initialize():
	var location := OS.get_user_data_dir().replace("\\", "/")
	print("ISOLATED=",location.begins_with(ProjectSettings.globalize_path("res://../隔离数据").simplify_path()))
	print("TARGET=",location.get_file(),"; RENDER=", DisplayServer.get_name())
	quit()
