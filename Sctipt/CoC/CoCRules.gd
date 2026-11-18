class_name CoCRules
extends RefCounted

## CoC 7e 核心规则：成功等级、难度、派生属性、DB/体格。

enum Level { FUMBLE = 0, FAILURE = 1, REGULAR = 2, HARD = 3, EXTREME = 4, CRITICAL = 5 }

const LEVEL_NAMES := ["大失败", "失败", "常规成功", "困难成功", "极难成功", "大成功"]
const DIFFICULTY_LEVEL := {"regular": Level.REGULAR, "hard": Level.HARD, "extreme": Level.EXTREME}


## 难度要求的掷骰上限：regular=技能，hard=技能/2，extreme=技能/5。
static func effective_target(skill: int, difficulty := "regular") -> int:
	match difficulty:
		"hard":
			return int(skill / 2)
		"extreme":
			return int(skill / 5)
		_:
			return skill


## 掷骰等级按完整技能计算；难度只决定“最低要求”。
## 大失败阈值按本次目标值判断：目标 ≥50 只有 100，目标 <50 是 96-100。
static func level_for(roll: int, skill: int, difficulty := "regular") -> Dictionary:
	var target := effective_target(skill, difficulty)
	var level: int
	if roll == 1:
		level = Level.CRITICAL
	elif roll == 100 or (target < 50 and roll >= 96):
		level = Level.FUMBLE
	elif roll <= int(skill / 5):
		level = Level.EXTREME
	elif roll <= int(skill / 2):
		level = Level.HARD
	elif roll <= skill:
		level = Level.REGULAR
	else:
		level = Level.FAILURE
	var required: int = DIFFICULTY_LEVEL.get(difficulty, Level.REGULAR)
	return {
		"level": level,
		"level_name": LEVEL_NAMES[level],
		"success": level >= required,
		"required": required,
		"target": target,
	}


static func compare_levels(a: int, b: int) -> int:
	if a == b:
		return 0
	return 1 if a > b else -1


## 伤害加值与体格：STR + SIZ。
static func db_build(total: int) -> Dictionary:
	if total <= 64:
		return {"db": "-2", "build": -2}
	if total <= 84:
		return {"db": "-1", "build": -1}
	if total <= 124:
		return {"db": "0", "build": 0}
	if total <= 164:
		return {"db": "+1D4", "build": 1}
	if total <= 204:
		return {"db": "+1D6", "build": 2}
	var dice := 2 + int((total - 205) / 80)
	return {"db": "+%dD6" % dice, "build": dice + 1}


static func age_mov_penalty(age: int) -> int:
	if age >= 80:
		return 5
	if age >= 70:
		return 4
	if age >= 60:
		return 3
	if age >= 50:
		return 2
	if age >= 40:
		return 1
	return 0


## 年龄规则表。physical 是 STR/CON/DEX（15-19 为 STR/SIZ）合计要扣的点数。
static func age_rule(age: int) -> Dictionary:
	if age <= 19:
		return {"physical": 5, "physical_keys": ["STR", "SIZ"], "edu": -5, "app": 0, "edu_checks": 0, "luck_twice": true}
	if age <= 39:
		return {"physical": 0, "physical_keys": ["STR", "CON", "DEX"], "edu": 0, "app": 0, "edu_checks": 1, "luck_twice": false}
	if age <= 49:
		return {"physical": 5, "physical_keys": ["STR", "CON", "DEX"], "edu": 0, "app": 5, "edu_checks": 2, "luck_twice": false}
	if age <= 59:
		return {"physical": 10, "physical_keys": ["STR", "CON", "DEX"], "edu": 0, "app": 10, "edu_checks": 3, "luck_twice": false}
	if age <= 69:
		return {"physical": 20, "physical_keys": ["STR", "CON", "DEX"], "edu": 0, "app": 15, "edu_checks": 4, "luck_twice": false}
	if age <= 79:
		return {"physical": 40, "physical_keys": ["STR", "CON", "DEX"], "edu": 0, "app": 20, "edu_checks": 4, "luck_twice": false}
	return {"physical": 80, "physical_keys": ["STR", "CON", "DEX"], "edu": 0, "app": 25, "edu_checks": 4, "luck_twice": false}


## dist: {属性名: 扣减点数}，合计必须等于 rule["physical"]。
## EDU 增强检定：d100 > 当前 EDU 时 +1D10，上限 99。
static func apply_age(c: Dictionary, age: int, rng, dist: Dictionary) -> Dictionary:
	var out := c.duplicate(true)
	var rule := age_rule(age)
	var spent := 0
	for k in dist:
		var v := int(dist[k])
		spent += v
		out[k] = int(out.get(k, 0)) - v
	if spent != int(rule["physical"]):
		push_error("年龄调整分配不合法: %d != %d" % [spent, rule["physical"]])
	out["APP"] = int(out.get("APP", 0)) - int(rule["app"])
	out["EDU"] = int(out.get("EDU", 0)) + int(rule["edu"])
	for i in int(rule["edu_checks"]):
		if int(rng.randi_range(1, 100)) > int(out["EDU"]):
			out["EDU"] = mini(99, int(out["EDU"]) + int(rng.randi_range(1, 10)))
	return {"characteristics": out, "rule": rule}


## HP/MP/SAN 上限、MOV、DB/体格。年龄只影响 MOV（属性调整由 apply_age 负责）。
static func derived(c: Dictionary, age: int) -> Dictionary:
	var str_v := int(c.get("STR", 0))
	var con := int(c.get("CON", 0))
	var siz := int(c.get("SIZ", 0))
	var dex := int(c.get("DEX", 0))
	var pow := int(c.get("POW", 0))
	var mov := 7
	if str_v > siz and dex > siz:
		mov = 9
	elif str_v >= siz or dex >= siz:
		mov = 8
	mov -= age_mov_penalty(age)
	var db := db_build(str_v + siz)
	return {
		"HP": int((con + siz) / 10),
		"MP": int(pow / 5),
		"SAN": pow,
		"MOV": mov,
		"DB": db["db"],
		"BUILD": db["build"],
	}
