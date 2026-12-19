extends Sprite2D
## Manual F8 audition of gait art. No animation clock, collision or weapon state of its own.
const NEG := preload("res://assets/study09/left.png")
const POS := preload("res://assets/study09/right.png")
const LEFT := [[255,412,0],[674,425,0],[1104,427,3],[1540,415,11],[259,869,0],[688,870,0],[1115,870,3],[1545,860,11]]
const RIGHT := [[231,422,0],[674,423,0],[1119,421,3],[1546,406,11],[219,857,0],[666,859,0],[1111,856,3],[1551,854,11]]
var enabled := false
var sample := -1
var heading := 0
var rig: Node2D
func _ready() -> void:
	rig = get_parent()
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	centered = false
	region_enabled = true
	region_filter_clip_enabled = true
	visible = false
	rig.sprite.animation_changed.connect(refresh)
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_F8:
		enabled = not enabled
		refresh()
func _process(_delta:float) -> void:
	refresh()
func refresh() -> void:
	if not is_instance_valid(rig) or not is_instance_valid(rig.sprite): return
	var draw_new:bool = enabled and rig.sprite.animation==&"run" and rig.motion_state==&"run" and rig._grounded and rig._action==&""
	if not draw_new:
		if visible:
			visible=false
			rig.sprite.visible=true
		sample=-1
		return
	var way:int=1 if rig.get_parent().scale.x<0.0 else -1
	# Read the distance phase directly. Pairing two nonuniform source frames skips samples at 30 Hz.
	var frame_index:int=clampi(floori(float(rig.locomotion_phase)*8.0),0,7)
	if frame_index==sample and way==heading and visible: return
	heading=way
	sample=frame_index
	var anchor:Array = RIGHT[sample] if way>0 else LEFT[sample]
	var x := floori((sample%4)*443.5)
	var y := 443 if sample>=4 else 0
	var factor := 410.0 / (395.0 if way>0 else 408.0)
	texture=POS if way>0 else NEG
	region_rect=Rect2(x,y,443,443)
	# The parent mirrors the old left-facing movie. Cancel its negative X scale
	# for the right atlas. Each painted strip retains its own native orientation.
	scale=Vector2(-way*factor,factor)
	position=Vector2(x-int(anchor[0]),y-int(anchor[1])-int(anchor[2]))*scale
	visible=true
	rig.sprite.visible=false
