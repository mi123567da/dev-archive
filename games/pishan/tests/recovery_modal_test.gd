extends "res://tests/recovery_session_test.gd"
func _run() -> void:
 session = SESSION_SCENE.instantiate()
 var safe_path := "user://modal_" + str(Time.get_ticks_usec()) + ".json"
 session.save_path = safe_path
 root.add_child(session)
 await _frames(5)
 _check(root.get_visible_rect().encloses(session._panel.get_global_rect()), "title panel is inside viewport")
 session._start_new()
 await _frames(8)
 _check(session.journey_initialized and session.map.player.is_on_floor(), "new journey starts grounded")
 session._save_and_title()
 session._confirm_new()
 await _frames(2)
 session._dialog.get_cancel_button().pressed.emit()
 session._dialog.canceled.emit()
 session._dialog.hide()
 _check(not session._confirming_new and session._title_open, "cancel new journey clears pending overwrite without leaving title")
 session._continue_game()
 await _frames(4)
 session.save_path = safe_path + "/missing/save.json"
 _check(not session._save_current() and session._save_error.visible, "save failure displays feedback")
 _check(session.map.session_paused and session.map.player.controls_frozen and not session.map.controls.is_processing_input(), "save failure freezes gameplay and settings input")
 var before: Vector2 = session.map.player.global_position
 Input.action_press("move_right")
 Input.action_press("jump")
 await _frames(12)
 Input.action_release("move_right")
 Input.action_release("jump")
 _check(session.map.player.global_position.is_equal_approx(before), "save feedback blocks real movement and jump input")
 await _key(KEY_TAB, true)
 await _key(KEY_TAB, false)
 _check(not session._menu_open, "journey menu cannot stack above save error")
 session._save_error.hide()
 await _frames(3)
 _check(session.page == "game" and not session.map.session_paused and not session.map.player.controls_frozen, "dismissing error resumes active play")
 var before_resume: Vector2 = session.map.player.global_position
 Input.action_press("move_right")
 await _frames(6)
 Input.action_release("move_right")
 _check(session.map.player.global_position.x > before_resume.x + 3.0, "movement is accepted after dismissing the save error")
 session.save_path = safe_path
 session._toggle_menu()
 session.save_path = safe_path + "/missing/save.json"
 session._save_current()
 session._save_error.hide()
 await _frames(3)
 _check(session._menu_open and session.map.session_paused and session.map.player.controls_frozen, "dismissing error preserves an existing journey menu pause")
 session.save_path = safe_path
 session._toggle_menu()
 await _frames(3)
 _check(not session.map.player.controls_frozen, "closing remaining journey menu resumes play")
 var summit: Dictionary = SAVE.read_save(safe_path).data
 summit.checkpoints.mountain = "summit"
 summit.progress.has_bow = true
 summit.progress.has_axe = true
 summit.progress.has_soul = true
 session.map.apply_campaign(summit)
 session.save_path = safe_path + "/missing/save.json"
 await SUMMIT_INPUT.play(session.map, _frames, _check, session._ending)
 _check(session._ending.visible and not session._save_error.visible, "failed completion save uses one exclusive result dialog")
 _check(session._ending.dialog_text.contains("未成功") and session.map.player.controls_frozen, "ending explains failed persistence and pauses play")
 session.save_path = safe_path
 session._ending.hide()
 await _frames(2)
 _check(not session.map.player.controls_frozen, "closing last ending dialog restores gameplay")
 session.queue_free()
 await _frames(2)
 print("RECOVERY_MODAL checks=%d failures=%d" % [checks,failures])
 quit(1 if failures else 0)
