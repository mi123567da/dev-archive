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
				feedback = "公冶衡和被拘押的工人脱身了。一名年轻矿工向旧井口走去。"
		"follow_aliang":
			if stage == "rescued":
				stage = "guided"
				accepted = true
				feedback = "阿梁：我熟悉旧井。石门后有一枚带掌纹的铁楔，先跟我去看看。"
		"inspect_wedge":
			if stage == "guided":
				stage = "surveyed"
				accepted = true
				feedback = "石缝在冒水。铁楔一拔，石门就没了支点。先把两处木梁撑好。"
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
					feedback = "公冶衡与阿梁合力固定木梁。石门有了新支点，现在可以取铁楔。"
				else:
					feedback = "这一侧已撑牢。回木料堆取另一根，补齐另一侧。"
		"take_wedge":
			feedback = "先加固石门两侧，再取铁楔。"
			if stage == "braced":
				stage = "core_taken"
				accepted = true
				feedback = "镇水铁楔取下，木梁稳住了石门。掌纹与公冶衡那块旧铁相合。"
		"start_forge":
			if stage == "core_taken":
				stage = "forging"
				accepted = true
				feedback = "公冶衡把旧铁与铁芯合在一起。等游标进入金色区域，按互动落锤。"
		"hammer":
			if stage == "forging":
				if argument == "hot":
					hammer_hits += 1
					accepted = true
					feedback = "锤声落下，斧刃逐渐成形。（%d / 3）" % hammer_hits
					if hammer_hits == 3:
						stage = "axe_forged"
						feedback = "开山斧铸成。阿梁说，有些旧井不许人靠近，新阵钉仍在运往中峰和山脚深处。"
				else:
					feedback = "这一锤没赶上火候。材料没损失，等下一次金色区域。"
		"test_axe":
			if stage == "axe_forged":
				stage = "completed"
				accepted = true
				feedback = "斧纹岩裂开，黑水涌出。沉香收起斧头：救出母亲以后，再来处理。"
	return {"ok": accepted, "message": feedback, "state": snapshot()}

func reward() -> Dictionary:
	return {"has_axe": stage in ["axe_forged", "completed"], "workers_freed": STAGES.find(stage) >= 2, "chapter_completed": stage == "completed"}
