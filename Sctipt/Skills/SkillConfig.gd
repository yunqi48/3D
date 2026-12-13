class_name SkillConfig
extends RefCounted

## 技能配置：Text/Skills.json。
## 这里只做数据读取与基础校验，不持有运行状态。

const PATH := "res://Text/Skills.json"

## 读取路径。测试可替换，运行时保持默认。
static var path := PATH

static var _cache: Dictionary = {}
static var _loaded := false


## 注意：不要命名为 reload——会与 Script.reload() 冲突。
static func reload_from_disk() -> bool:
	var raw = JsonHelper.read_json_file(path)
	if not (raw is Dictionary):
		_cache = {}
		_loaded = true
		return false
	_cache = raw.get("skills", {})
	_loaded = true
	return _cache is Dictionary


static func all() -> Dictionary:
	if not _loaded:
		reload_from_disk()
	return _cache


static func get_skill(skill_id: String) -> Dictionary:
	var s = all().get(skill_id, {})
	return s if s is Dictionary else {}


static func mode(skill_id: String) -> String:
	var m := str(get_skill(skill_id).get("mode", "instant"))
	return m if m in ["instant", "drag"] else "instant"


static func target_kinds(skill_id: String) -> Array:
	var kinds = get_skill(skill_id).get("target_kinds", [])
	return kinds if kinds is Array else []


static func accepts_target(skill_id: String, kind: String) -> bool:
	return target_kinds(skill_id).has(kind)


static func cost(skill_id: String) -> Dictionary:
	var c = get_skill(skill_id).get("cost", {})
	return c if c is Dictionary else {}


static func default_graph_id(skill_id: String) -> String:
	var interaction = get_skill(skill_id).get("interaction", {})
	if not (interaction is Dictionary):
		return ""
	return str(interaction.get("default_graph", "")).strip_edges()
