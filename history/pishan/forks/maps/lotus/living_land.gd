extends Node2D

const CYCLE := 12.0
var _country := ""
var _rock := Sprite2D.new()
var _bank := Sprite2D.new()
var _weather := ShaderMaterial.new()
var _follow := 0.0

func _ready() -> void:
	_rock.material = _weather
	for plane in [_rock, _bank]:
		plane.centered = false
		plane.scale = Vector2(0.775,0.775)
		plane.position = Vector2(-104,-12)
		add_child(plane)

func paint_land(art: String) -> void:
	if art == _country: return
	_country = art
	_rock.texture = load("res://assets/lotus/" + art + "_far.png")
	_bank.texture = load("res://assets/lotus/" + art + "_near.png")
	_weather.shader = load("res://maps/lotus/" + art + ".gdshader")

func show_moment(seconds: float) -> void:
	_weather.set_shader_parameter(&"phase",fposmod(seconds,CYCLE) / CYCLE)

func follow(seconds: float, x: float, dt: float) -> void:
	var offset := x / 1280.0 - 0.5
	_follow = offset if dt == 0.0 else lerpf(_follow,offset,1.0-exp(-5.0*dt))
	_rock.position.x = -104.0 - 9.0 * _follow
	_bank.position.x = -104.0 - 34.0 * _follow
	show_moment(seconds)
