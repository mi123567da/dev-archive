extends RefCounted
## Sole contour against a local floor plane. Values are relative to (256,480),
## in unmirrored image pixels. Include both shoes during weight transfer.
## The hull approximates alpha >= 96 to less than 0.65 px at grades up to 1:1.

const STRIDE := [
	[Vector2(-97,-11), Vector2(-95,-9), Vector2(-91,-7), Vector2(-81,-5), Vector2(-49,-2), Vector2(48,0), Vector2(56,0), Vector2(67,-3), Vector2(89,-16), Vector2(92,-19)],
	[Vector2(-92,-9), Vector2(-89,-6), Vector2(-86,-5), Vector2(-47,-1), Vector2(51,0), Vector2(62,-1), Vector2(71,-5), Vector2(87,-17), Vector2(92,-22)],
	[Vector2(-83,-6), Vector2(-81,-4), Vector2(-78,-3), Vector2(-42,-1), Vector2(57,0), Vector2(60,0), Vector2(69,-4), Vector2(76,-10)],
	[Vector2(-70,-5), Vector2(-68,-3), Vector2(-64,-2), Vector2(-19,0), Vector2(59,-7), Vector2(64,-10)],
	[Vector2(-64,-4), Vector2(-61,-2), Vector2(-56,-1), Vector2(-8,-1), Vector2(61,-8), Vector2(63,-10)],
	[Vector2(-57,-4), Vector2(-53,-1), Vector2(-13,0), Vector2(60,-8), Vector2(63,-10)],
	[Vector2(-43,-4), Vector2(-41,-2), Vector2(-38,-1), Vector2(1,0), Vector2(12,-1), Vector2(14,-2), Vector2(30,-15), Vector2(37,-22)],
	[Vector2(-37,-3), Vector2(-32,-1), Vector2(-24,0), Vector2(10,0), Vector2(18,-1), Vector2(21,-3)],
	[Vector2(-29,-3), Vector2(-26,-1), Vector2(-15,0), Vector2(25,-1), Vector2(29,-3)],
	[Vector2(-64,-4), Vector2(-59,-1), Vector2(-55,0), Vector2(22,-1), Vector2(40,-2), Vector2(44,-4)],
	[Vector2(-65,-4), Vector2(-62,-2), Vector2(-56,0), Vector2(43,-2), Vector2(47,-3), Vector2(49,-5)],
	[Vector2(-70,-4), Vector2(-68,-2), Vector2(-63,0), Vector2(42,-2), Vector2(52,-3), Vector2(56,-6)],
	[Vector2(-106,-18), Vector2(-98,-11), Vector2(-86,-5), Vector2(-59,0), Vector2(37,-1), Vector2(66,-5), Vector2(69,-6), Vector2(71,-8)],
	[Vector2(-106,-18), Vector2(-99,-12), Vector2(-87,-6), Vector2(-62,0), Vector2(31,-1), Vector2(72,-7), Vector2(76,-10)],
	[Vector2(-106,-18), Vector2(-99,-12), Vector2(-87,-6), Vector2(-62,0), Vector2(44,-2), Vector2(76,-8), Vector2(80,-11)],
	[Vector2(-104,-16), Vector2(-97,-10), Vector2(-88,-6), Vector2(-62,0), Vector2(49,-2), Vector2(78,-10), Vector2(86,-13), Vector2(91,-16)],
	[Vector2(-102,-14), Vector2(-97,-10), Vector2(-91,-7), Vector2(-77,-3), Vector2(-60,0), Vector2(52,-2), Vector2(86,-13), Vector2(93,-18)],
	[Vector2(-98,-13), Vector2(-93,-8), Vector2(-82,-4), Vector2(-58,0), Vector2(54,-2), Vector2(65,-5), Vector2(88,-16), Vector2(95,-21)],
	[Vector2(-80,-7), Vector2(-77,-5), Vector2(-59,0), Vector2(62,-5), Vector2(66,-7), Vector2(73,-14)],
	[Vector2(-74,-7), Vector2(-64,-2), Vector2(-53,0), Vector2(-28,0), Vector2(64,-6), Vector2(67,-8), Vector2(73,-14)],
	[Vector2(-67,-6), Vector2(-63,-3), Vector2(-49,0), Vector2(-21,0), Vector2(65,-7), Vector2(71,-12)],
	[Vector2(-56,-6), Vector2(-51,-3), Vector2(-39,0), Vector2(-8,-1), Vector2(55,-13), Vector2(58,-16)],
	[Vector2(-49,-6), Vector2(-45,-3), Vector2(-34,0), Vector2(-2,-1), Vector2(52,-12), Vector2(56,-15)],
	[Vector2(-43,-6), Vector2(-38,-3), Vector2(-25,0), Vector2(5,-2), Vector2(49,-12), Vector2(55,-17)],
	[Vector2(-31,-6), Vector2(-27,-3), Vector2(-13,0), Vector2(17,-2), Vector2(23,-5)],
	[Vector2(-26,-6), Vector2(-22,-3), Vector2(-6,0), Vector2(21,-2), Vector2(26,-3), Vector2(29,-5)],
	[Vector2(-20,-5), Vector2(-16,-2), Vector2(-5,0), Vector2(8,0), Vector2(30,-2), Vector2(35,-5)],
	[Vector2(-62,-5), Vector2(-56,-2), Vector2(8,0), Vector2(17,0), Vector2(39,-3), Vector2(44,-4), Vector2(48,-7)],
	[Vector2(-63,-5), Vector2(-60,-3), Vector2(-54,-2), Vector2(18,0), Vector2(36,-2), Vector2(50,-5), Vector2(54,-8)],
	[Vector2(-67,-7), Vector2(-62,-3), Vector2(-56,-2), Vector2(21,0), Vector2(27,0), Vector2(49,-4), Vector2(56,-6), Vector2(59,-8)],
	[Vector2(-108,-24), Vector2(-105,-21), Vector2(-96,-16), Vector2(-66,-7), Vector2(-56,-5), Vector2(31,0), Vector2(45,-1), Vector2(68,-7), Vector2(73,-10)],
	[Vector2(-108,-23), Vector2(-104,-19), Vector2(-96,-15), Vector2(-59,-4), Vector2(34,0), Vector2(47,0), Vector2(55,-2), Vector2(74,-8), Vector2(78,-11)],
	[Vector2(-108,-23), Vector2(-104,-19), Vector2(-94,-14), Vector2(-60,-4), Vector2(37,-1), Vector2(54,-1), Vector2(58,-2), Vector2(80,-10), Vector2(83,-13)],
]

const REST := [
	[Vector2(-76,-8), Vector2(-72,-6), Vector2(-65,-5), Vector2(27,-1), Vector2(42,-1), Vector2(47,-2), Vector2(64,-8), Vector2(67,-11)],
	[Vector2(-80,-9), Vector2(-78,-7), Vector2(-69,-5), Vector2(22,-1), Vector2(39,-1), Vector2(61,-8), Vector2(64,-11)],
	[Vector2(-75,-8), Vector2(-71,-6), Vector2(-61,-5), Vector2(34,0), Vector2(44,-1), Vector2(51,-3), Vector2(66,-9), Vector2(69,-12)],
	[Vector2(-75,-8), Vector2(-69,-6), Vector2(27,-1), Vector2(44,-1), Vector2(66,-8), Vector2(69,-11)],
]

## Ground is expressed at the foot origin as (left slope, depth, right slope).
## Preserve each drawing's authored clearance on level ground. The uphill
## shoe can be the one about to land, so evaluate both sides every time.
static func height(clip:String, index:int, dx:float, floor_sample:Vector3, pixels:Vector2) -> float:
	if floor_sample==Vector3.ZERO:
		return 0.0
	var profile:Array = STRIDE[index] if clip=="stride" else REST[index]
	var nearest := INF
	var flat := INF
	for p:Vector2 in profile:
		var x := (p.x + dx + 0.5) * pixels.x
		var slope := floor_sample.x if x < 0.0 else floor_sample.z
		nearest = minf(nearest, slope*x - p.y*pixels.y)
		flat = minf(flat, -p.y)
	return clampf(floor_sample.y + nearest - flat*pixels.y, -3.0, 12.0)
