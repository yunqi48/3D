class_name CharacterSheet
extends RefCounted

## 角色卡包装：包住 Characters.json 里的一个角色条目（必须含 sheet 字典）。
## 静态数据（属性/技能/背景）在这里只读；运行时 HP/SAN 等改动以后走 GameState 存档。

const Data = preload("res://Sctipt/CoC/CoCData.gd")
const Rules = preload("res://Sctipt/CoC/CoCRules.gd")

var data: Dictionary = {}


static func from_dict(raw) -> CharacterSheet:
	if not (raw is Dictionary) or not (raw.get("sheet") is Dictionary):
		return null
	var s = new()
	s.data = raw
	return s


func sheet() -> Dictionary:
	return data.get("sheet", {})


func characteristics() -> Dictionary:
	return sheet().get("characteristics", {})


func characteristic(stat_name: String) -> int:
	return int(characteristics().get(stat_name, 0))


func luck() -> int:
	return int(sheet().get("luck", 0))


func skills() -> Dictionary:
	return sheet().get("skills", {})


func skill_value(skill_name: String) -> int:
	if skill_name == "信用评级":
		return int(sheet().get("credit_rating", 0))
	var allocated: Dictionary = skills()
	if allocated.has(skill_name):
		return int(allocated[skill_name])
	return Data.skill_base(skill_name, characteristics())


func derived() -> Dictionary:
	return Rules.derived(characteristics(), int(sheet().get("age", 30)))


## 角色卡运行时资源：优先 resources 里的覆盖值，其次派生值/luck。
func resources() -> Dictionary:
	if not (data.get("sheet") is Dictionary):
		data["sheet"] = {}
	var s: Dictionary = data["sheet"]
	if not (s.get("resources") is Dictionary):
		s["resources"] = {}
	return s["resources"]


func resource_value(name: String) -> int:
	var res := resources()
	if res.has(name):
		return int(res[name])
	match name:
		"HP", "MP", "SAN":
			return int(derived().get(name, 0))
		"LUCK":
			return luck()
		_:
			return 0


func set_resource(name: String, value: int) -> void:
	resources()[name] = maxi(0, value)
	GameState.notify_sheet_changed()


func spend_resource(name: String, amount: int) -> bool:
	if amount <= 0:
		return true
	var current := resource_value(name)
	if current < amount:
		return false
	set_resource(name, current - amount)
	return true


func validate() -> Array:
	var errors: Array = []
	for k in ["STR", "CON", "SIZ", "DEX", "APP", "INT", "POW", "EDU"]:
		var v := characteristic(k)
		if v < 1 or v > 99:
			errors.append("%s 超出 1-99: %d" % [k, v])
	var age := int(sheet().get("age", 30))
	if age < 15 or age > 89:
		errors.append("年龄超出 15-89: %d" % age)
	for name in skills():
		var v := int(skills()[name])
		if v < 0 or v > 99:
			errors.append("技能 %s 超出 0-99" % name)
	var occupation := str(sheet().get("occupation", ""))
	if not occupation.is_empty():
		var occ := Data.occupation_by_name(occupation)
		if occ.is_empty():
			errors.append("未知职业: %s" % occupation)
		elif sheet().has("credit_rating"):
			var cr := int(sheet().get("credit_rating", 0))
			var range_arr: Array = occ.get("credit", [0, 99])
			if cr < int(range_arr[0]) or cr > int(range_arr[1]):
				errors.append("信用评级 %d 不在 %s 的 %d-%d 内" % [cr, occupation, int(range_arr[0]), int(range_arr[1])])
	return errors


func to_dict() -> Dictionary:
	return data.duplicate(true)
