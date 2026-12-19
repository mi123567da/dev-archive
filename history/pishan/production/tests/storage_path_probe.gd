extends SceneTree
func _initialize() -> void:
	print("USER_DATA_DIR=",OS.get_user_data_dir())
	print("CAMPAIGN_PATH=",ProjectSettings.globalize_path("user://pishan_campaign_v1.json"))
	print("CONTROLS_PATH=",ProjectSettings.globalize_path("user://controls.cfg"))
	quit()
