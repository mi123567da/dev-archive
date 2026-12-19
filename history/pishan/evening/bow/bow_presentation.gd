extends "res://animation/weapon_bow/bow_layer.gd"
## Six existing H04 poses sampled with W02's authoritative source index/clock.
## No input, body physics, damage, save state, automatic process, or raster editing.
const BODY_SHEET := preload("res://assets/hero/bow_body/raw-body-final.png")
const KEY_SHADER := preload("res://bow/chroma_key.gdshader")
var body: Sprite2D
var body_frames: Array[AtlasTexture] = []

func _ready() -> void:
    super._ready()
    body = Sprite2D.new()
    body.name = "H04BowBody"
    body.centered = false
    body.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
    # The parent origin is the W02 grip, equivalent to H04 (102.25,275).
    body.position = -Vector2(102.25, 275.0)
    body.z_index = 1 # Hands occlude the grip/string and the nocked arrow.
    var key := ShaderMaterial.new()
    key.shader = KEY_SHADER
    body.material = key
    for i in 6:
        var frame := AtlasTexture.new()
        frame.atlas = BODY_SHEET
        frame.region = Rect2((i % 3) * 512, floori(float(i) / 3.0) * 512, 512, 512)
        frame.filter_clip = true
        body_frames.append(frame)
    body.texture = body_frames[0]
    add_child(body)
    add_to_group("h04_bow_presentation")

func _on_frame_sampled(frame: Dictionary) -> void:
    super._on_frame_sampled(frame)
    if is_instance_valid(body):
        body.texture = body_frames[int(frame.index)]

func is_available() -> bool:
    return _available and body_frames.size() == 6

func debug_state() -> Dictionary:
    var state := visual_state()
    state["grip_world_relative_to_player"] = position
    state["body_origin_px"] = Vector2(256,480)
    state["atlas_frame_count"] = body_frames.size()
    state["nocked_arrow"] = is_instance_valid(_held_arrow) and _held_arrow.visible
    return state
