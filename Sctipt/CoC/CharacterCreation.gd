class_name CharacterCreation
extends RefCounted

## 创建调查员的草稿：只保存在内存里，校验通过后才 to_sheet() 写进角色表。
## 技能点规则：本职点只能加固定本职技能/选择组/信用评级；兴趣点除克苏鲁神话外任意。

const Data = preload("res://Sctipt/CoC/CoCData.gd")

var occupation: Dictionary = {}
var characteristics: Dictionary = {}
var age := 30
var luck := 0
var credit_target := 0
var formula_index := 0
var occ_budget := 0
var int_budget := 0
var occ_by_skill: Dictionary = {}
var int_by_skill: Dictionary = {}
## 选择组：group_index -> 已选技能名数组
var option_choices: Dictionary = {}


static func occupation_points(c: Dictionary, terms: Array) -> int:
	var total := 0
	for term in terms:
		total += int(c.get(str(term[0]), 0)) * int(term[1])
	return total


static func personal_points(c: Dictionary) -> int:
	return int(c.get("INT", 0)) * 2


func setup(occ_name: String, c: Dictionary, age_value: int, credit_value: int, luck_value := 0, formula := 0) -> void:
	occupation = Data.occupation_by_name(occ_name)
	characteristics = c.duplicate(true)
	age = age_value
	credit_target = credit_value
	luck = luck_value
	formula_index = formula
	occ_by_skill.clear()
	int_by_skill.clear()
	option_choices.clear()
	var formulas: Array = occupation.get("point_formulas", [])
	if formula_index < 0 or formula_index >= formulas.size():
		formula_index = 0
	occ_budget = occupation_points(characteristics, formulas[formula_index]["terms"]) if not formulas.is_empty() else 0
	int_budget = personal_points(characteristics)


func formula_terms() -> Array:
	var formulas: Array = occupation.get("point_formulas", [])
	if formula_index < 0 or formula_index >= formulas.size():
		return []
	return formulas[formula_index].get("terms", [])


func occupation_remaining() -> int:
	return occ_budget - _sum(occ_by_skill)


func personal_remaining() -> int:
	return int_budget - _sum(int_by_skill)


func total_value(skill_name: String) -> int:
	return Data.skill_base(skill_name, characteristics) + int(occ_by_skill.get(skill_name, 0)) + int(int_by_skill.get(skill_name, 0))


## 固定本职技能 + 已选中的选择组技能。
func occupation_skill_names() -> Array:
	var out: Array = []
	for s in occupation.get("skills", []):
		out.append(str(s))
	for group in option_choices.values():
		for s in group:
			if not out.has(s):
				out.append(s)
	out.append("信用评级")
	return out


func is_occupation_skill(skill_name: String) -> bool:
	return occupation_skill_names().has(skill_name)


func add_occupation(skill_name: String, points: int) -> bool:
	if points <= 0 or not is_occupation_skill(skill_name):
		return false
	if points > occupation_remaining():
		return false
	if total_value(skill_name) + points > 99:
		return false
	occ_by_skill[skill_name] = int(occ_by_skill.get(skill_name, 0)) + points
	return true


func add_personal(skill_name: String, points: int) -> bool:
	if points <= 0 or skill_name == "克苏鲁神话":
		return false
	if not Data.skills().has(skill_name) and skill_name != "信用评级":
		return false
	if points > personal_remaining():
		return false
	if total_value(skill_name) + points > 99:
		return false
	int_by_skill[skill_name] = int(int_by_skill.get(skill_name, 0)) + points
	return true


func validate_credit(value: int) -> bool:
	var range_arr: Array = occupation.get("credit", [0, 99])
	return value >= int(range_arr[0]) and value <= int(range_arr[1])


## 某个选择组可选的技能池。from 支持数组 / "any" / "family:家族名"。
func choice_pool(group_index: int) -> Array:
	var groups: Array = occupation.get("choices", [])
	if group_index < 0 or group_index >= groups.size():
		return []
	var from = groups[group_index].get("from", "any")
	if from is Array:
		return from.duplicate()
	if str(from) == "any":
		var all: Array = []
		for name in Data.skills():
			if name != "克苏鲁神话":
				all.append(name)
		return all
	if str(from).begins_with("family:"):
		return Data.skills_in_family(str(from).substr(7))
	return []


func choose_option(group_index: int, skill_names: Array) -> bool:
	var groups: Array = occupation.get("choices", [])
	if group_index < 0 or group_index >= groups.size():
		return false
	var need := int(groups[group_index].get("count", 1))
	if skill_names.size() != need:
		return false
	var pool := choice_pool(group_index)
	var unique := {}
	for s in skill_names:
		if not pool.has(s) or unique.has(s):
			return false
		unique[s] = true
	option_choices[group_index] = skill_names.duplicate()
	return true


func validate() -> Array:
	var errors: Array = []
	if occupation.is_empty():
		errors.append("未选择职业")
		return errors
	if occupation_remaining() < 0:
		errors.append("本职技能点超额")
	if personal_remaining() < 0:
		errors.append("兴趣技能点超额")
	if not validate_credit(credit_target):
		var range_arr: Array = occupation.get("credit", [0, 99])
		errors.append("信用评级 %d 不在 %d-%d 内" % [credit_target, int(range_arr[0]), int(range_arr[1])])
	var groups: Array = occupation.get("choices", [])
	for i in groups.size():
		var chosen: Array = option_choices.get(i, [])
		if chosen.size() != int(groups[i].get("count", 1)):
			errors.append("选择组「%s」需要选 %d 项" % [groups[i].get("label", ""), int(groups[i].get("count", 1))])
	return errors


func to_sheet() -> Dictionary:
	var allocated := {}
	var names := {}
	for s in occ_by_skill:
		names[s] = true
	for s in int_by_skill:
		names[s] = true
	for s in names:
		allocated[s] = total_value(s)
	return {
		"system": "coc7e",
		"age": age,
		"occupation": str(occupation.get("name", "")),
		"point_formula": formula_index,
		"credit_rating": total_value("信用评级") if occ_by_skill.has("信用评级") else credit_target,
		"characteristics": characteristics.duplicate(true),
		"luck": luck,
		"skills": allocated,
		"background": {
			"description": "", "beliefs": "", "people": "",
			"locations": "", "possessions": "", "traits": ""
		}
	}


func _sum(d: Dictionary) -> int:
	var total := 0
	for v in d.values():
		total += int(v)
	return total
