extends "res://combat/trial_controller.gd"
## Optional sword encounter using the existing trial room, damage and revival.

func _build_room() -> void:
	sword_room = true
	super._build_room()
	guardian.position.x = 580.0
	for label in _hud.find_children("*", "Label", true, false):
		if label.text == "试炼 · 镇山阵眼":
			label.text = "切磋 · 守山阵眼（剑）"

func enter(target_player: CharacterBody2D, permanent_state: Dictionary, start_paused: bool = false) -> void:
	# Reuse round logic with local state; never pass these trial keys to the map.
	var cleared: bool = permanent_state.get("sword_encounter_cleared", false)
	super.enter(target_player, {"trial_cleared":cleared,"shortcut_open":cleared}, start_paused)
	player.can_shoot = false
	if trial_won:
		_status.text = "剑术切磋已通过 · 可安全返回或再次挑战"
	_update_hint()

func exit_to_shortcut() -> void:
	# This optional encounter has no progression teleport reward.
	exit()

func _on_guardian_destroyed() -> void:
	super._on_guardian_destroyed()
	_status.text = "剑术切磋通过 · 可返回入口或再次挑战"

func _update_hint() -> void:
	if not is_instance_valid(_hint):
		return
	if trial_won:
		_hint.text = "左侧灯前%s返回 · 阵眼旁%s再挑战 · 也可从右侧离开" % [_prompt("interact","E"),_prompt("interact","E")]
	else:
		_hint.text = "靠近并面向阵眼，按%s挥剑（需松开再按）· 跳跃躲灵火 · 入口处%s返回" % [_prompt("sword","K"),_prompt("interact","E")]
