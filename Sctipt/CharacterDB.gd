class_name CharacterDB
extends RefCounted

const SheetScript = preload("res://Sctipt/CoC/CharacterSheet.gd")

## 角色表：pid -> 名字 / 颜色 / 立绘。
## 对话节点只存 pid 和可选的覆盖名字；运行时和编辑器都从这里取角色信息。
## 以后接人物系统时，只需要改这个类的数据来源（all/reload），上层不用动。

const PATH := "res://Text/Characters.json"
const DEFAULT_COLOR := Color("9aa0a6")

## 数据文件路径；测试里可替换成 user:// 临时文件。
static var path := PATH
static var _cache: Array = []
static var _loaded := false


## 从 path 重新读取角色表。
## 注意：不要命名为 reload——会与 Script.reload() 冲突，导致脚本被重新编译、静态变量重置。
static func reload_from_disk() -> void:
	var data = JsonHelper.read_json_file(path)
	_cache = data if data is Array else []
	_loaded = true


static func all() -> Array:
	if not _loaded:
		reload_from_disk()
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


## 玩家角色：优先 is_player，其次第一个带 sheet 的角色，最后退回列表第一个。
static func active() -> Dictionary:
	var fallback: Dictionary = {}
	for c in all():
		if c is Dictionary:
			if bool(c.get("is_player", false)):
				return c
			if fallback.is_empty() and c.get("sheet") is Dictionary:
				fallback = c
	if not fallback.is_empty():
		return fallback
	return all()[0] if not all().is_empty() else {}


static func active_sheet():
	var c := active()
	if c.is_empty() or not (c.get("sheet") is Dictionary):
		return null
	return SheetScript.from_dict(c)


static func sheet_for(pid: int):
	var c := get_character(pid)
	if c.is_empty() or not (c.get("sheet") is Dictionary):
		return null
	return SheetScript.from_dict(c)


static func save_all(items: Array) -> bool:
	var player_count := 0
	for c in items:
		if c is Dictionary and bool(c.get("is_player", false)):
			player_count += 1
		if c is Dictionary and c.get("sheet") is Dictionary:
			var sheet = SheetScript.from_dict(c)
			if sheet == null or not sheet.validate().is_empty():
				return false
	if player_count > 1:
		return false
	if not JsonHelper.save_json_file(path, items):
		return false
	_cache = items.duplicate(true)
	_loaded = true
	return true


## 保存当前缓存的角色表（用于运行时改动角色卡资源）。
static func save_active() -> bool:
	return save_all(_cache)


static func next_pid(items: Array) -> int:
	var highest := 0
	for c in items:
		if c is Dictionary:
			highest = maxi(highest, int(c.get("pid", 0)))
	return highest + 1
