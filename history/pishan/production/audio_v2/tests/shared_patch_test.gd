extends SceneTree
func _initialize() -> void:
 run.call_deferred()
func run() -> void:
 var before = AudioServer.bus_count
 var source = FileAccess.get_file_as_string("res://maps/painted_session.gd")
 source = source.replace("\r\n", "\n")
 var addition = "\n\tvar audio_bridge := preload(\"res://audio_v2/painted_audio_bridge.gd\").new()\n\taudio_bridge.configure(map)\n\tadd_child(audio_bridge)\n"
 source = source.replace("\t_show_title()\n\nfunc _input", "\t_show_title()\n" + addition + "\nfunc _input")
 var script = GDScript.new()
 script.source_code = source
 if script.reload() != OK:
  quit(1)
  return
 var session = script.new()
 session.save_path = ProjectSettings.globalize_path("res://../evidence/shared_patch_campaign.json")
 root.add_child(session)
 await create_timer(.15).timeout
 var ok = AudioServer.bus_count == before + 3
 print("SHARED_PATCH_RUNTIME=", ok)
 session.queue_free()
 await create_timer(.25).timeout
 quit(0 if ok and AudioServer.bus_count == before else 1)
