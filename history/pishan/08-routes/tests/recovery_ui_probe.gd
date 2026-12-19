extends SceneTree
const SESSION = preload("res://maps/painted_session.tscn")
func _initialize() -> void:
 call_deferred("run")
func frames(n: int) -> void:
 for i in n:
  await process_frame
  await physics_frame
func run() -> void:
 var session = SESSION.instantiate()
 session.save_path = "user://probe_" + str(Time.get_ticks_usec()) + ".json"
 root.add_child(session)
 await frames(5)
 print("VIEWPORT ",root.get_visible_rect())
 print("TITLE ",session._panel.get_global_rect())
 for b in session._panel.find_children("*", "Button", true, false):
  print("BUTTON ",b.text," ",b.get_global_rect()," visible=",b.is_visible_in_tree())
 session._start_new()
 await frames(8)
 print("PLAY initialized=",session.journey_initialized," grounded=",session.map.player.is_on_floor()," frozen=",session.map.player.controls_frozen)
 session._toggle_menu()
 await frames(3)
 print("MENU ",session._panel.get_global_rect())
 session._save_and_title()
 await frames(3)
 print("TITLE_AFTER ",session._panel.get_global_rect()," initialized=",session.journey_initialized)
 session._confirm_new()
 await frames(2)
 session._dialog.canceled.emit()
 session._dialog.hide()
 print("CANCELED new_pending=",session._confirming_new)
 session._continue_game()
 await frames(4)
 session.save_path = "user://missing-parent/save.json"
 session._save_current()
 await frames(2)
 var before: Vector2 = session.map.player.position
 Input.action_press("move_right")
 await frames(10)
 Input.action_release("move_right")
 print("SAVE_ERROR visible=",session._save_error.visible," frozen=",session.map.player.controls_frozen," movement=",session.map.player.position.distance_to(before))
 quit()
