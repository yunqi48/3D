extends RefCounted

const CoCRules = preload("res://Sctipt/CoC/CoCRules.gd")

class StubRng:
	var queue: Array = []
	func _init(values: Array) -> void:
		queue = values.duplicate()
	func randi_range(_lo: int, _hi: int) -> int:
		return int(queue.pop_front())

func run(t) -> void:
	# 技能 60：极难 ≤12，困难 ≤30，常规 ≤60
	t.expect(CoCRules.level_for(1, 60)["level"], CoCRules.Level.CRITICAL, "01 大成功")
	t.expect(CoCRules.level_for(12, 60)["level"], CoCRules.Level.EXTREME, "12 极难")
	t.expect(CoCRules.level_for(30, 60)["level"], CoCRules.Level.HARD, "30 困难")
	t.expect(CoCRules.level_for(60, 60)["level"], CoCRules.Level.REGULAR, "60 常规")
	t.expect(CoCRules.level_for(61, 60)["level"], CoCRules.Level.FAILURE, "61 失败")
	t.expect(CoCRules.level_for(100, 60)["level"], CoCRules.Level.FUMBLE, "技能 60 只有 100 大失败")
	t.expect(CoCRules.level_for(96, 60, "hard")["level"], CoCRules.Level.FUMBLE, "困难目标 30，96 大失败")
	t.expect(CoCRules.level_for(30, 60, "hard")["success"], true, "困难目标 30 成功")
	t.expect(CoCRules.level_for(31, 60, "hard")["success"], false, "困难目标 31 失败")
	t.expect(CoCRules.effective_target(60, "hard"), 30, "困难目标值")
	t.expect(CoCRules.effective_target(60, "extreme"), 12, "极难目标值")
	t.expect(CoCRules.compare_levels(CoCRules.Level.HARD, CoCRules.Level.REGULAR), 1, "困难胜常规")
	t.expect(CoCRules.compare_levels(CoCRules.Level.REGULAR, CoCRules.Level.REGULAR), 0, "同级平手")

	# 派生值
	var c := {"STR": 60, "CON": 50, "SIZ": 65, "DEX": 70, "APP": 50, "INT": 60, "POW": 55, "EDU": 70}
	var d: Dictionary = CoCRules.derived(c, 30)
	t.expect(d["HP"], 11, "HP = (CON+SIZ)/10 向下取整")
	t.expect(d["MP"], 11, "MP = POW/5")
	t.expect(d["SAN"], 55, "SAN = POW")
	t.expect(d["MOV"], 8, "DEX 大于 SIZ → MOV 8")
	var c2 := c.duplicate(true)
	c2["STR"] = 70
	t.expect(CoCRules.derived(c2, 30)["MOV"], 9, "STR 与 DEX 均大于 SIZ → MOV 9")
	t.expect(CoCRules.db_build(64)["db"], "-2", "64 → -2")
	t.expect(CoCRules.db_build(85)["db"], "0", "85 → 0")
	t.expect(CoCRules.db_build(125)["db"], "+1D4", "125 → +1D4")
	t.expect(CoCRules.db_build(165)["db"], "+1D6", "165 → +1D6")
	t.expect(CoCRules.db_build(205)["db"], "+2D6", "205 → +2D6")
	t.expect(CoCRules.db_build(285)["db"], "+3D6", "285 → +3D6")
	t.expect(CoCRules.db_build(285)["build"], 4, "285 → 体格 4")
	t.expect(CoCRules.derived(c, 45)["MOV"], 7, "40-49 岁 MOV -1")

	# 45 岁：STR/CON/DEX 合计 -5，APP -5，EDU 2 次增强
	var aged: Dictionary = CoCRules.apply_age(c, 45, StubRng.new([10, 10]), {"STR": 3, "CON": 2, "DEX": 0})
	t.expect(aged["characteristics"]["STR"], 57, "STR 减 3")
	t.expect(aged["characteristics"]["CON"], 48, "CON 减 2")
	t.expect(aged["characteristics"]["APP"], 45, "APP 减 5")
	t.expect(aged["characteristics"]["EDU"], 70, "EDU 两次增强检定都没过")
	# 15 岁：STR+SIZ 合计 -5，EDU -5
	var teen: Dictionary = CoCRules.apply_age(c, 15, StubRng.new([20, 20]), {"STR": 5, "SIZ": 0})
	t.expect(teen["characteristics"]["STR"], 55, "15 岁 STR -5")
	t.expect(teen["characteristics"]["EDU"], 65, "15 岁 EDU -5")
