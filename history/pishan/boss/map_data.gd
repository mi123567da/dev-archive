extends RefCounted

## World coordinates. Rooms are empty SPACE; terrain is their solid complement.
const WORLD_BOUNDS := Rect2(0, -3400, 12000, 6800)
const SPAWN := Vector2(6200, 400)
const LANDMARKS := {
 "mother_foot":Vector2(6200,400), "bow":Vector2(11100,-1000),
 "forge":Vector2(2700,-1000), "mother_middle":Vector2(5700,-1600),
 "soul":Vector2(2800,2040), "summit":Vector2(7200,-2700),
 "portal_a":Vector2(6500,400), "portal_b":Vector2(5900,2040),
}
const MAIN_ROUTE_PLATFORMS := [
 {"id":"foot_base","anchors":[Vector2(5200,400),Vector2(6200,400),Vector2(6800,400)],"kind":"mountain"},
 {"id":"east_lower","anchors":[Vector2(6800,400),Vector2(7500,300),Vector2(7580,274),Vector2(8160,83),Vector2(8200,70),Vector2(8700,-200)],"kind":"peak","jump_at":[Vector2(7580,274)]},
 {"id":"east_middle","anchors":[Vector2(8700,-200),Vector2(9200,-377),Vector2(9500,-498),Vector2(9700,-589),Vector2(9970,-706.7273)],"kind":"peak","jump_at":[Vector2(9700,-589)],"reverse_jump_at":[Vector2(9970,-706.7273)]},
 {"id":"east_upper","anchors":[Vector2(9970,-706.7273),Vector2(10450,-890),Vector2(10800,-1000),Vector2(11300,-1000)],"kind":"peak"},
 {"id":"west_climb_main","anchors":[Vector2(5200,400),Vector2(4700,250),Vector2(4300,55),Vector2(3900,-170),Vector2(3500,-430),Vector2(3000,-700),Vector2(2700,-1000),Vector2(2450,-1000)],"kind":"peak"},
 {"id":"central_climb_main","anchors":[Vector2(2700,-1000),Vector2(3200,-1060),Vector2(3280,-1074),Vector2(3820,-1166),Vector2(3900,-1180),Vector2(4250,-1260),Vector2(4500,-1030),Vector2(4880,-1405),Vector2(5200,-1480),Vector2(5700,-1600)],"kind":"peak","jump_at":[Vector2(2700,-1000),Vector2(3280,-1074),Vector2(4250,-1260)]},
 {"id":"summit_lower","anchors":[Vector2(5700,-1600),Vector2(6000,-1790),Vector2(6300,-2010)],"kind":"peak"},
 {"id":"summit_middle","anchors":[Vector2(6300,-2010),Vector2(6650,-2250),Vector2(6950,-2520)],"kind":"peak"},
 {"id":"summit_upper","anchors":[Vector2(6950,-2520),Vector2(7150,-2700),Vector2(7470,-2700)],"kind":"peak"},
 {"id":"underworld_entry","anchors":[Vector2(5900,2040),Vector2(5000,2180),Vector2(4840,2196),Vector2(4290,2251),Vector2(4200,2260),Vector2(3500,2250),Vector2(3270,2181),Vector2(2800,2040)],"kind":"underworld","jump_at":[Vector2(4840,2196),Vector2(3270,2181)]},
]
const EXPLORATION_PLATFORMS := [
 {"id":"reed_secret_ledge","anchors":[Vector2(8050,-670),Vector2(8140,-670)],"kind":"side_path","thickness":18.0,"one_way":true,"drop_through":true},
 {"id":"echo_secret_ledge","anchors":[Vector2(3810,1700),Vector2(3900,1700)],"kind":"underworld","thickness":18.0,"one_way":true,"drop_through":true},
]
const GATES := {
 "bow_gate":{"position":Vector2(4400,-148),"size":Vector2(72,560)},
 "axe_gate":{"position":Vector2(5200,-1580),"size":Vector2(76,540)},
}
const REGION_LABELS := [
 {"text":"山脚 · 山门庭院","position":Vector2(6050,530),"color":Color("e7e0c8")},
 {"text":"东峰 · 望日台","position":Vector2(10800,-1160),"color":Color("f0d596")},
 {"text":"西峰 · 铁匠石窟","position":Vector2(2300,-1200),"color":Color("f0d596")},
 {"text":"中峰 · 母亲封印","position":Vector2(5510,-1790),"color":Color("f0d596")},
 {"text":"山顶 · 救母","position":Vector2(7070,-2920),"color":Color("fff0bb")},
 {"text":"幽冥 · 回声墓域","position":Vector2(5650,1810),"color":Color("d7b9ed")},
]

static func sampled_routes(routes:Array) -> Array:
 var result:Array=[]
 for source in routes:
  var route:Dictionary=source.duplicate(true)
  route.points=PackedVector2Array(route.anchors)
  route.a=route.points[0]
  route.b=route.points[route.points.size()-1]
  route.one_way=bool(route.get("one_way",false))
  route.drop_through=bool(route.get("drop_through",false))
  route.thickness=float(route.get("thickness",260))
  route.reverse_jump_at=[]
  for point in route.get("jump_at",[]):
   for i in range(route.points.size()-1):
    if route.points[i].distance_to(point)<1.0:route.reverse_jump_at.append(route.points[i+1])
  result.append(route)
 return result

static func world_geometry() -> Dictionary:
 return preload("res://terrain_geometry.gd").build(sampled_routes(MAIN_ROUTE_PLATFORMS))
