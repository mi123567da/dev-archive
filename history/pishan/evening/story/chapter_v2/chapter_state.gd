extends RefCounted
## Authoritative local state. No map, inventory, or campaign-save writes.
const CHAPTER_ID := "west_forge_v35"
const STAGES := ["sealed", "opened", "rescued", "guided", "surveyed", "braced", "core_taken", "forging", "axe_forged", "completed"]
var stage := "sealed"
var supports: Array = []
var carrying := false
var hammer_hits := 0

func snapshot() -> Dictionary:
	return {"version": 1, "chapter_id": CHAPTER_ID, "stage": stage, "supports": supports.duplicate(), "carrying": carrying, "hammer_hits": hammer_hits}

func restore(data: Dictionary) -> bool:
	if not valid(data):
		return false
	stage = data.stage
	supports = data.supports.duplicate()
	carrying = data.carrying
	hammer_hits = int(data.hammer_hits)
	return true

static func valid(data: Dictionary) -> bool:
	if data.get("version") != 1 or data.get("chapter_id") != CHAPTER_ID or data.get("stage") not in STAGES:
		return false
	if not data.get("supports") is Array or not data.get("carrying") is bool:
		return false
	var hits: Variant = data.get("hammer_hits")
	if not (hits is int or hits is float) or float(hits) != floorf(float(hits)) or hits < 0 or hits > 3:
		return false
	var s: Array = data.supports
	if s.size() > 2:
		return false
	for index in s.size():
		if s[index] not in ["left", "right"] or s.find(s[index]) != index:
			return false
	var rank := STAGES.find(data.stage)
	if rank < 4 and (not s.is_empty() or data.carrying):
		return false
	if rank == 4 and (s.size() >= 2 or (data.carrying and s.size() >= 2)):
		return false
	if rank >= 5 and (s.size() != 2 or data.carrying):
		return false
	if (rank < 7 and hits != 0) or (rank == 7 and hits >= 3) or (rank >= 8 and hits != 3):
		return false
	return true

func act(action: String, argument: String = "") -> Dictionary:
	var accepted := false
	var feedback := "当前还不能这样做。先完成上方目标。"
	match action:
		"break_seal":
			if stage == "sealed":
				stage = "opened"
				accepted = true
				feedback = "远处阵眼熄灭，拘押门打开了。去把工人带出来。"
		"free_workers":
			if stage == "opened":
				stage = "rescued"
				accepted = true
				feedback = "公冶衡：你腕上的红绳……是她打的结。快去旧井口找阿梁，炉子交给我。"
		"follow_aliang":
			if stage == "rescued":
				stage = "guided"
				accepted = true
				feedback = "阿梁：你娘当年在井里点过一盏灯。跟我来，灯下那枚铁楔能做斧芯。"
		"inspect_wedge":
			if stage == "guided":
				stage = "surveyed"
				accepted = true
				feedback = "井水正往外渗。沉香想起娘的话：“底下还有人。”　他松开铁楔，先去搬木梁。"
		"take_beam":
			if stage == "surveyed" and not carrying:
				carrying = true
				accepted = true
				feedback = "扛起一根木梁。送到石门旁发亮的支撑处。"
		"install_beam":
			if stage == "surveyed" and carrying and argument in ["left", "right"] and argument not in supports:
				supports.append(argument)
				carrying = false
				accepted = true
				if supports.size() == 2:
					stage = "braced"
					feedback = "两边的木梁都撑牢了。阿梁把灯往前递了递：“现在取铁楔吧，我盯着水。”"
				else:
					feedback = "这一侧已撑牢。回木料堆取另一根，补齐另一侧。"
		"take_wedge":
			feedback = "先加固石门两侧，再取铁楔。"
			if stage == "braced":
				stage = "core_taken"
				accepted = true
				feedback = "铁楔离开石缝，木梁纹丝未动。铁芯上有一道半月形的掌纹。带它回炉台。"
		"start_forge":
			if stage == "core_taken":
				stage = "forging"
				accepted = true
				feedback = "公冶衡：另一半掌纹在我这儿。看准金色区域，按互动落锤。"
		"hammer":
			if stage == "forging":
				if argument == "hot":
					hammer_hits += 1
					accepted = true
					feedback = "锤声落下，斧刃逐渐成形。（%d / 3）" % hammer_hits
					if hammer_hits == 3:
						stage = "axe_forged"
						feedback = "公冶衡：开山斧铸成了。先去试劈那块斧纹岩，听一听石头里有什么。"
				else:
					feedback = "这一锤没赶上火候。材料没损失，等下一次金色区域。"
		"test_axe":
			if stage == "axe_forged":
				stage = "completed"
				accepted = true
				feedback = "岩缝里涌出黑水。阿梁举起灯，水底传来一声很轻的“沉香”。"
	return {"ok": accepted, "message": feedback, "state": snapshot()}

func reward() -> Dictionary:
	return {"has_axe": stage in ["axe_forged", "completed"], "workers_freed": STAGES.find(stage) >= 2, "chapter_completed": stage == "completed"}
