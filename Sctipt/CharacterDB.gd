class_name CharacterDB
extends RefCounted

const SheetScript = preload("res://Sctipt/CoC/CharacterSheet.gd")

## 角色表：pid -> 名字 / 颜色 / 立绘。
## 对话节点只存 pid 和可选的覆盖名字；运行时和编辑器都从这里取角色信息。
## 以后接人物系统时，只需要改这个类的数据来源（all/reload），上层不用动。

const PATH := "res://Text/Characters.json"
const DEFAULT_COLOR := Color("9aa0a6")
const SAVE_VERSION := 1
const OVERRIDE_PATH := "user://character_state.json"

## 数据文件路径；测试里可替换成 user:// 临时文件。
static var path := PATH
## 运行时覆盖文件；测试可替换。仅保存资源，不写回 res://。
static var override_path := OVERRIDE_PATH
## 关闭后 reload 不读取覆盖层（测试默认关闭）。
static var override_enabled := true
static var _cache: Array = []
static var _loaded := false
static var _overrides: Dictionary = {}


## 从 path 重新读取角色表，再应用 user:// 运行时覆盖层。
## 注意：不要命名为 reload——会与 Script.reload() 冲突，导致脚本被重新编译、静态变量重置。
static func reload_from_disk() -> void:
	var data = JsonHelper.read_json_file(path)
	_cache = data if data is Array else []
	_loaded = true
	_load_overrides()
	_apply_overrides()


static func _load_overrides() -> void:
	_overrides = {}
	# 编辑器里只显示作者默认数据；运行时游玩存档不进入编辑器。
	if Engine.is_editor_hint():
		return
	if not override_enabled:
		return
	if override_path.strip_edges().is_empty():
		return
	if not FileAccess.file_exists(override_path):
		return
	var raw = JsonHelper.read_json_file(override_path)
	if not (raw is Dictionary):
		push_warning("[CharacterDB] 覆盖存档解析失败，忽略: " + override_path)
		return
	if int(raw.get("version", 0)) != SAVE_VERSION:
		push_warning("[CharacterDB] 覆盖存档版本不支持，忽略: %s" % str(raw.get("version", 0)))
		return
	var characters = raw.get("characters", {})
	_overrides = characters if characters is Dictionary else {}


static func _apply_overrides() -> void:
	for pid_key in _overrides.keys():
		var entry = _overrides[pid_key]
		if not (entry is Dictionary):
			continue
		var character := _find_in_cache(int(pid_key))
		if character.is_empty() or not (character.get("sheet") is Dictionary):
			continue
		var sheet: Dictionary = character["sheet"]
		if not (sheet.get("resources") is Dictionary):
			sheet["resources"] = {}
		var resources = entry.get("resources", {})
		if not (resources is Dictionary):
			continue
		for name in resources.keys():
			var value = resources[name]
			if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
				sheet["resources"][str(name)] = maxi(0, int(value))


static func _find_in_cache(pid: int) -> Dictionary:
	for c in _cache:
		if c is Dictionary and int(c.get("pid", -1)) == pid:
			return c
	return {}


## 运行时只把当前玩家角色的资源写入 user://；不修改 res://。
static func save_runtime() -> bool:
	if Engine.is_editor_hint():
		return true
	if not override_enabled:
		return true
	if override_path.strip_edges().is_empty():
		return true
	var player := active()
	if player.is_empty() or not (player.get("sheet") is Dictionary):
		return false
	var sheet: Dictionary = player["sheet"]
	var resources: Dictionary = {}
	var raw_resources = sheet.get("resources", {})
	if raw_resources is Dictionary:
		for name in raw_resources.keys():
			var value = raw_resources[name]
			if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
				resources[str(name)] = int(value)
	var pid := str(int(player.get("pid", 0)))
	var all_characters := _overrides.duplicate(true)
	all_characters[pid] = {"resources": resources}
	var payload := {
		"version": SAVE_VERSION,
		"characters": all_characters,
	}
	if not JsonHelper.save_json_file(override_path, payload):
		push_warning("[CharacterDB] 运行时资源保存失败: " + override_path)
		return false
	_overrides = all_characters
	return true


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


## 编辑器/项目数据保存：写回 path（默认 res://Text/Characters.json）。
## 运行时资源请用 save_runtime()，不要写 res://。
static func save_active() -> bool:
	return save_all(_cache)


static func next_pid(items: Array) -> int:
	var highest := 0
	for c in items:
		if c is Dictionary:
			highest = maxi(highest, int(c.get("pid", 0)))
	return highest + 1
