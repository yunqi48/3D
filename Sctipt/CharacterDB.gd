class_name CharacterDB
extends RefCounted

## 角色表：pid -> 名字 / 颜色 / 立绘。
## 对话节点只存 pid 和可选的覆盖名字；运行时和编辑器都从这里取角色信息。
## 以后接人物系统时，只需要改这个类的数据来源（all/reload），上层不用动。

const PATH := "res://Text/Characters.json"
const DEFAULT_COLOR := Color("9aa0a6")

static var _cache: Array = []
static var _loaded := false


static func reload() -> void:
	var data = JsonHelper.read_json_file(PATH)
	_cache = data if data is Array else []
	_loaded = true


static func all() -> Array:
	if not _loaded:
		reload()
	return _cache


static func get_character(pid: int) -> Dictionary:
	for c in all():
		if c is Dictionary and int(c.get("pid", -1)) == pid:
			return c
	return {}


static func color_for(pid: int) -> Color:
	var character := get_character(pid)
	var hex := str(character.get("color", "")).strip_edges()
	if hex.is_empty():
		return DEFAULT_COLOR
	return Color(hex)


static func name_for(pid: int) -> String:
	return str(get_character(pid).get("name", ""))


static func save_all(items: Array) -> bool:
	if not JsonHelper.save_json_file(PATH, items):
		return false
	_cache = items.duplicate(true)
	_loaded = true
	return true


static func next_pid(items: Array) -> int:
	var highest := 0
	for c in items:
		if c is Dictionary:
			highest = maxi(highest, int(c.get("pid", 0)))
	return highest + 1
