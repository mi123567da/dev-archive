extends Node2D
## Compatibility entry point; reuse the audio bridge owned by the campaign shell.
const SESSION := preload("res://maps/painted_session.tscn")
var session: Node2D
var bridge: Node
func _ready() -> void:
	session = SESSION.instantiate()
	session.save_path = ProjectSettings.globalize_path("res://../evidence/playable_campaign.json")
	add_child(session)
	session.map.controls.settings_path = ProjectSettings.globalize_path("res://../evidence/playable_controls.cfg")
	bridge = session.get_node("AudioBridge")
	bridge.audio.settings_path = ProjectSettings.globalize_path("res://../evidence/playable_audio.json")
	bridge.audio.load_settings()
