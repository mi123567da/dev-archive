extends Node
# Last sibling gets input before the stock cave consumes every pressed key.
func _input(event: InputEvent) -> void:
	get_parent().review_input(event)
