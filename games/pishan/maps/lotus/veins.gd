extends RefCounted
## Coordinates also drive passage direction and the discovery chart.
const ROOMS := {
	"fern": {"name": "青萝潭", "art": "jade", "cell": Vector2i(2, 2), "anchor": "spawn"},
	"brook": {"name": "流萤栈", "art": "jade", "cell": Vector2i(3, 2), "anchor": ""},
	"falls": {"name": "鸣泉崖", "art": "dawn", "cell": Vector2i(4, 2), "anchor": ""},
	"sun": {"name": "栖日台", "art": "dawn", "cell": Vector2i(4, 1), "anchor": "bow"},
	"arch": {"name": "穿云涧", "art": "dawn", "cell": Vector2i(3, 1), "anchor": ""},
	"axis": {"name": "千灯井", "art": "jade", "cell": Vector2i(2, 1), "anchor": ""},
	"root": {"name": "盘根洞", "art": "jade", "cell": Vector2i(1, 2), "anchor": ""},
	"coal": {"name": "赤石谷", "art": "kiln", "cell": Vector2i(0, 2), "anchor": ""},
	"fire": {"name": "烛龙炉", "art": "kiln", "cell": Vector2i(0, 1), "anchor": "forge"},
	"bell": {"name": "悬钟廊", "art": "kiln", "cell": Vector2i(1, 1), "anchor": ""},
	"pool": {"name": "忘川渡", "art": "abyss", "cell": Vector2i(2, 3), "anchor": "underworld_portal"},
	"lotus": {"name": "照影沼", "art": "abyss", "cell": Vector2i(1, 3), "anchor": ""},
	"soul": {"name": "归魂台", "art": "abyss", "cell": Vector2i(0, 3), "anchor": "soul"},
	"pearl": {"name": "沉星湾", "art": "abyss", "cell": Vector2i(3, 3), "anchor": ""},
	"wind": {"name": "扶摇关", "art": "heaven", "cell": Vector2i(2, 0), "anchor": ""},
	"bridge": {"name": "鹊羽桥", "art": "heaven", "cell": Vector2i(3, 0), "anchor": ""},
	"summit": {"name": "月桂峰", "art": "heaven", "cell": Vector2i(4, 0), "anchor": "summit"}
}
const LINKS := [
	["fern", "brook", ""],
	["brook", "falls", ""],
	["falls", "sun", ""],
	["sun", "arch", "bow"],
	["arch", "axis", "bow"],
	["axis", "fern", "bow"],
	["fern", "root", "bow"],
	["root", "coal", "bow"],
	["coal", "fire", "bow"],
	["fire", "bell", "axe"],
	["bell", "axis", "axe"],
	["root", "bell", "axe"],
	["fern", "pool", "axe"],
	["pool", "lotus", "axe"],
	["lotus", "soul", ""],
	["soul", "coal", "soul"],
	["pool", "pearl", ""],
	["pearl", "brook", "soul"],
	["axis", "wind", "soul"],
	["wind", "bridge", "soul"],
	["bridge", "summit", "soul"],
	["summit", "sun", "soul"]
]
const GATE_TITLES := {"bow": "后羿弓", "axe": "开山斧", "soul": "母亲残魂"}

static func between(a: String, b: String) -> String:
	return a + "/" + b if a < b else b + "/" + a

static func ends(key: String) -> Dictionary:
	var result := {}
	for pair in LINKS:
		if key != pair[0] and key != pair[1]: continue
		var other: String = pair[1] if key == pair[0] else pair[0]
		var direction: Vector2i = ROOMS[other].cell - ROOMS[key].cell
		result[direction] = {"key": other, "need": pair[2], "id": between(other,key)}
	return result

static func room_by_gate(landmark: String) -> String:
	for key in ROOMS:
		if ROOMS[key].anchor == landmark: return key
	return ""

static func next_hop(start: String, goal: String, skills: Dictionary) -> String:
	if start == goal: return start
	var queue := [start]
	var paths := {start: ""}
	var cursor := 0
	while cursor < queue.size():
		var here: String = queue[cursor]
		cursor += 1
		for edge: Dictionary in ends(here).values():
			if paths.has(edge.key) or (edge.need != "" and not skills.get(edge.need, false)): continue
			paths[edge.key] = edge.key if here == start else paths[here]
			if edge.key == goal: return paths[edge.key]
			queue.append(edge.key)
	return ""
