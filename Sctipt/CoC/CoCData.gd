class_name CoCData
extends RefCounted

## CoC 7e 规则数据：技能基础值 + 范例职业。
## 数据唯一来源是 Text/CoCData.json；这里只做加载、缓存和查询。

const PATH := "res://Text/CoCData.json"

static var _cache: Dictionary = {}
static var _loaded := false


static func load_data() -> Dictionary:
	if not _loaded:
		var raw = JsonHelper.read_json_file(PATH)
		_cache = raw if raw is Dictionary else {}
		_loaded = true
	return _cache


static func reload() -> void:
	_loaded = false
	_cache = {}


static func skills() -> Dictionary:
	return load_data().get("skills", {})


static func occupations() -> Array:
	return load_data().get("occupations", [])


## 基础值可以是整数，也可以是 "DEX/2" / "EDU" 这类动态表达式。
static func skill_base(skill_name: String, characteristics: Dictionary = {}) -> int:
	var entry: Dictionary = skills().get(skill_name, {})
	var base = entry.get("base", 0)
	if base is String:
		match base:
			"DEX/2":
				return int(characteristics.get("DEX", 0)) / 2
			"EDU":
				return int(characteristics.get("EDU", 0))
			_:
				return 0
	return int(base)


static func family_of(skill_name: String) -> String:
	return str(skills().get(skill_name, {}).get("family", ""))


static func skills_in_family(family: String) -> Array:
	var out: Array = []
	for name in skills():
		if family_of(name) == family:
			out.append(name)
	return out


static func occupation_by_name(occupation_name: String) -> Dictionary:
	for o in occupations():
		if o is Dictionary and str(o.get("name", "")) == occupation_name:
			return o
	return {}
