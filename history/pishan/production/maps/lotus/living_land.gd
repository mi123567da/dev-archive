extends Node2D
## 08 still supplies the route. The room override selects an independent
## background plane, a middle plane and a bank, all below collision and actors.
const CYCLE := 12.0
const MIST := "res://assets/map/foothill-courtyard/silver-mist.png"
const HIGH := "res://assets/map/huashan-hd/"
const CAVE := "res://assets/map/youming-08/"
var _country := ""
var _key := ""
var _rock := Sprite2D.new()
var _pendants := preload("res://maps/lotus/shaft_lights.gd").new()
var _middle := Sprite2D.new()
var _veil := Sprite2D.new()
var _bank := Sprite2D.new()
var _weather := ShaderMaterial.new()
var _brook_filter := ShaderMaterial.new()
var _follow := 0.0
var _origins := Vector4(-104,-104,-104,-104)

func _ready() -> void:
	# A decorative lotus on the parallax painting used to fill the first
	# ravine. Reveal the flowing water behind it, keeping the real spring.
	var pool := Shader.new()
	pool.code = """shader_type canvas_item;
render_mode unshaded;
void fragment(){
	vec2 delta=(UV*vec2(1920.,960.)-vec2(742.,764.))/vec2(146.,97.);
	COLOR.a *= smoothstep(0.66,1.03,length(delta));
}"""
	_brook_filter.shader = pool
	for plane in [_rock,_middle,_veil,_bank]:
		plane.centered = false
		add_child(plane)
	add_child(_pendants)
	move_child(_pendants,2)
	_pendants.hide()

func _layer(plane: Sprite2D, file: String, at: Vector2, zoom: float, tint := Color.WHITE) -> void:
	plane.texture = load(file)
	plane.position = at
	plane.scale = Vector2.ONE*zoom
	plane.modulate = tint
	plane.show()

func paint_land(art: String, room := "") -> void:
	if art == _country and room == _key: return
	_country = art
	_key = room
	_middle.hide()
	_veil.hide()
	_bank.flip_h = false
	_bank.material = _brook_filter if art=="jade" else null
	_pendants.visible = room=="axis"
	_rock.material = _weather
	_weather.shader = load("res://maps/lotus/" + art + ".gdshader")
	if art == "kiln": _weather.set_shader_parameter("quiet_lip",room=="fire")
	_layer(_bank,"res://assets/lotus/"+art+"_near.png",Vector2(-104,-12),0.775)
	match room:
		"axis":
			# Keep both carved faces outside the crop. The same portal remains usable.
			_rock.material = _pendants.stone
			_layer(_rock,HIGH+"underworld-far-bg.png",Vector2(-512,-87),1.50)
			_layer(_veil,MIST,Vector2(-51,310),1.96,Color("a3efd860"))
			_bank.modulate = Color("6aabb0")
		"brook":
			_rock.material = null
			_layer(_rock,HIGH+"mountain-sky.png",Vector2(-88,-178),0.96,Color("b5ecd8"))
			_layer(_middle,HIGH+"mountain-far-bg.png",Vector2(-124,-252),1.0,Color("a0ffca"))
			_layer(_veil,MIST,Vector2(-55,310),2.00,Color("98fff985"))
			_bank.flip_h = true
			_bank.modulate = Color("92c6c6")
		"pool":
			# Left bank only. Source x <= 1000 keeps the actual giant for soul.
			_layer(_rock,"res://assets/lotus/abyss_far.png",Vector2(-39,-425),1.36)
			_layer(_middle,CAVE+"seep.png",Vector2(1034,-108),0.9,Color("b3daffa1"))
			_layer(_veil,MIST,Vector2(-65,382),1.98,Color("93d0f9aa"))
		"lotus":
			_rock.material = null
			_layer(_rock,CAVE+"cavern.png",Vector2(-112,-22),0.856,Color("d5eaff"))
			_layer(_middle,CAVE+"dead-roots.png",Vector2(755,-123),1.03,Color("94bfddd5"))
			_layer(_veil,MIST,Vector2(-69,349),1.99,Color("97d9ffa1"))
			_bank.flip_h = true
			_bank.modulate = Color("b2dcff")
		_:
			_layer(_rock,"res://assets/lotus/"+art+"_far.png",Vector2(-104,-12),0.775)
			if room == "fern":
				_layer(_middle,MIST,Vector2(339,241),1.22,Color("b2fff33d"))
			elif room == "fire":
				_layer(_middle,MIST,Vector2(302,64),1.17,Color("6f708494"))
			elif room == "bridge":
				_layer(_middle,MIST,Vector2(696,291),1.06,Color("abc9ef70"))
	_origins = Vector4(_rock.position.x,_middle.position.x,_veil.position.x,_bank.position.x)

func show_moment(seconds: float) -> void:
	_weather.set_shader_parameter(&"phase",fposmod(seconds,CYCLE) / CYCLE)

func follow(seconds: float, x: float, dt: float) -> void:
	var offset := clampf(x/1280.0-0.5,-0.5,0.5)
	_follow = offset if dt == 0.0 else lerpf(_follow,offset,1.0-exp(-5.0*dt))
	_rock.position.x = _origins.x - 9.0*_follow
	_middle.position.x = _origins.y - 22.0*_follow
	_veil.position.x = _origins.z - 28.0*_follow + 6*sin(TAU*seconds/CYCLE)
	_bank.position.x = _origins.w - 34.0*_follow
	if _pendants.visible:
		_pendants.position.x = -22.0*_follow
		_pendants.phase(seconds)
	show_moment(seconds)
