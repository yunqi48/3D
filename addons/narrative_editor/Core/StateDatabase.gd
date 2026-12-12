class_name NarrativeStateDatabase
extends RefCounted

## 状态定义数据：
## - Text/GlobalStates.json：项目级变量定义
## - Text/States/<scene_id>.json：场景级变量定义
## 只存定义与默认值；运行时值仍由 GameState 管理，state_tables 仍留在交互文件。

const GLOBAL_PATH := "res://Text/GlobalStates.json"
const SCENE_DIR := "res://Text/States"
const VALID_TYPES := ["bool", "num", "str"]


## 旧数据兼容：flag 视为 bool。
static func normalize_type(type: String) -> String:
	return "bool" if type == "flag" else type


static func is_valid_type(type: String) -> bool:
	return VALID_TYPES.has(normalize_type(type))

const JSON_SERVICE := preload("res://addons/narrative_editor/Core/JsonService.gd")

var global_path := GLOBAL_PATH
var scene_path := ""
var scene_id := ""
var global_data: Dictionary = {}
var scene_data: Dictionary = {}
var global_vars: Array = []
var scene_vars: Array = []
var dirty_global := false
var dirty_scene := false
var refs: Dictionary = {}


static func default_scene_path(id: String) -> String:
	return "%s/%s.json" % [SCENE_DIR, NarrativeStateDatabase._file_safe(id)]


static func _file_safe(id: String) -> String:
	var out := id.strip_edges()
	for bad in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|", " "]:
		out = out.replace(bad, "_")
	return out if not out.is_empty() else "scene"


func load_for_scene(id: String, states_path: String) -> void:
	scene_id = id
	global_path = GLOBAL_PATH
	var target := states_path.strip_edges()
	scene_path = target if not target.is_empty() else default_scene_path(id)
	global_data = _read_dict(global_path, {"version": 1, "variables": []})
	scene_data = _read_dict(scene_path, {"version": 1, "scene_id": id, "variables": []})
	scene_data["scene_id"] = id
	global_vars = _array_field(global_data, "variables")
	scene_vars = _array_field(scene_data, "variables")
	dirty_global = false
	dirty_scene = false
	refs = {}


func save() -> bool:
	var ok := true
	if dirty_global:
		global_data["version"] = 1
		global_data["variables"] = global_vars
		_ensure_dir(global_path)
		if JSON_SERVICE.save_file(global_path, global_data):
			dirty_global = false
		else:
			ok = false
	if dirty_scene:
		scene_data["version"] = 1
		scene_data["scene_id"] = scene_id
		scene_data["variables"] = scene_vars
		_ensure_dir(scene_path)
		if JSON_SERVICE.save_file(scene_path, scene_data):
			dirty_scene = false
		else:
			ok = false
	return ok


func entries() -> Array:
	var out: Array = []
	for item in global_vars:
		out.append({"scope": "global", "variable": item})
	for item in scene_vars:
		out.append({"scope": "scene", "variable": item})
	return out


func variables_for(scope: String) -> Array:
	return global_vars if scope == "global" else scene_vars


func has_variable(name: String, scope: String) -> bool:
	for item in variables_for(scope):
		if item is Dictionary and str(item.get("name", "")) == name:
			return true
	return false


func variable(name: String, scope: String) -> Dictionary:
	for item in variables_for(scope):
		if item is Dictionary and str(item.get("name", "")) == name:
			return item
	return {}


func find_any(name: String) -> Dictionary:
	var item := variable(name, "global")
	if not item.is_empty():
		return {"scope": "global", "variable": item}
	item = variable(name, "scene")
	if not item.is_empty():
		return {"scope": "scene", "variable": item}
	return {}


## 给编辑器（物品/对话）使用的只读变量选项。
func variable_options() -> Array:
	var out: Array = []
	for entry in entries():
		var item: Dictionary = entry.get("variable", {})
		var var_name := str(item.get("name", ""))
		if var_name.is_empty():
			continue
		out.append({
			"name": var_name,
			"type": normalize_type(str(item.get("type", "bool"))),
			"default": item.get("default", false),
			"description": str(item.get("description", "")),
			"scope": str(entry.get("scope", "scene")),
		})
	return out


func type_of(name: String) -> String:
	var found: Dictionary = find_any(name)
	if found.is_empty():
		return ""
	return normalize_type(str(found.get("variable", {}).get("type", "")))


func scope_of(name: String) -> String:
	var found: Dictionary = find_any(name)
	if found.is_empty():
		return ""
	return str(found.get("scope", ""))


func display_name(name: String) -> String:
	var found: Dictionary = find_any(name)
	if found.is_empty():
		return name
	var item: Dictionary = found.get("variable", {})
	return str(item.get("label", item.get("name", name)))


func add_variable(scope: String, name: String, type: String, default_value, description := "") -> Dictionary:
	var key := name.strip_edges()
	var normalized := normalize_type(type)
	if key.is_empty() or not VALID_TYPES.has(normalized) or has_variable(key, scope):
		return {}
	var item := {
		"name": key,
		"type": normalized,
		"default": default_value,
		"description": description,
	}
	variables_for(scope).append(item)
	mark_dirty(scope)
	return item


func remove_variable(name: String, scope: String) -> bool:
	var list := variables_for(scope)
	for i in list.size():
		if str(list[i].get("name", "")) == name:
			list.remove_at(i)
			mark_dirty(scope)
			return true
	return false


## 改变量名；不自动改写对话/交互文件里的引用，调用方需要提示用户重新扫描。
func rename_variable(name: String, scope: String, new_name: String) -> bool:
	var key := new_name.strip_edges()
	if key.is_empty() or key == name or has_variable(key, scope):
		return false
	var item := variable(name, scope)
	if item.is_empty():
		return false
	item["name"] = key
	mark_dirty(scope)
	return true


func mark_dirty(scope: String) -> void:
	if scope == "global":
		dirty_global = true
	else:
		dirty_scene = true


func next_variable_name(scope: String) -> String:
	var index := 1
	var candidate := "new_var_%d" % index
	while has_variable(candidate, scope):
		index += 1
		candidate = "new_var_%d" % index
	return candidate


func default_value_for(type: String):
	match normalize_type(type):
		"bool":
			return false
		"num":
			return 0
		_:
			return ""


func references_for(name: String) -> Dictionary:
	return refs.get(name, {})


## 扫描对话与交互文件中的变量读写，返回 name -> {reads, writes, types}。
func scan_references(dialogue_path: String, interaction_path: String) -> Dictionary:
	refs = {}
	_scan_dialogue(dialogue_path, refs)
	_scan_interactions(interaction_path, refs)
	return refs


func import_missing_from_sources(dialogue_path: String, interaction_path: String) -> int:
	var scanned := scan_references(dialogue_path, interaction_path)
	var names: Array = scanned.keys()
	names.sort()
	var added := 0
	for name in names:
		var key := str(name)
		if not find_any(key).is_empty():
			continue
		var types: Array = scanned[key].get("types", {}).keys()
		types.sort()
		var type := normalize_type(str(types[0])) if not types.is_empty() else "bool"
		if not VALID_TYPES.has(type):
			type = "bool"
		var item := add_variable("scene", key, type, default_value_for(type), "从现有数据导入")
		if not item.is_empty():
			added += 1
	return added


# ---------- 内部 ----------

func _read_dict(path: String, fallback: Dictionary) -> Dictionary:
	if not FileAccess.file_exists(path):
		return fallback.duplicate(true)
	var raw = JSON_SERVICE.read_file(path)
	return raw if raw is Dictionary else fallback.duplicate(true)


func _read_array(path: String) -> Array:
	if path.strip_edges().is_empty() or not FileAccess.file_exists(path):
		return []
	var raw = JSON_SERVICE.read_file(path)
	return raw if raw is Array else []


func _array_field(data: Dictionary, key: String) -> Array:
	var value = data.get(key, [])
	if not (value is Array):
		value = []
		data[key] = value
	return value


func _ensure_dir(path: String) -> void:
	var dir := path.get_base_dir()
	if dir.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))


func _scan_dialogue(path: String, out: Dictionary) -> void:
	var data := _read_array(path)
	for node in data:
		if not (node is Dictionary):
			continue
		var dialogue_name := str(node.get("DialogueName", "?"))
		_scan_conditions(node.get("if", []), dialogue_name + ".if", out)
		_scan_effects(node.get("set", []), dialogue_name + ".set", out)
		var choices = node.get("choices", [])
		if choices is Array:
			for ci in choices.size():
				var choice = choices[ci]
				if not (choice is Dictionary):
					continue
				var label := "%s 选项%d" % [dialogue_name, ci + 1]
				_scan_conditions(choice.get("if", []), label + ".if", out)
				_scan_effects(choice.get("set", []), label + ".set", out)


func _scan_interactions(path: String, out: Dictionary) -> void:
	var data := _read_dict(path, {})
	if data.is_empty():
		return
	_walk_interactions(data, "交互", out)


func _walk_interactions(value, path: String, out: Dictionary) -> void:
	if value is Dictionary:
		var item: Dictionary = value
		if item.has("condition"):
			_scan_conditions(item.get("condition", []), path + ".condition", out)
		if item.has("if"):
			_scan_conditions(item.get("if", []), path + ".if", out)
		var kind := str(item.get("kind", ""))
		var var_name := str(item.get("name", ""))
		if is_valid_type(kind) and not var_name.is_empty() and (item.has("op") or str(item.get("type", "")) == "set_flag"):
			_add_use(out, var_name, kind, "write", path + ".set")
		for key in item.keys():
			_walk_interactions(item[key], path + "." + str(key), out)
	elif value is Array:
		for i in value.size():
			_walk_interactions(value[i], path + "[%d]" % i, out)


func _scan_conditions(conds, label: String, out: Dictionary) -> void:
	if not (conds is Array):
		return
	for cond in conds:
		if not (cond is Array) or cond.size() < 2:
			continue
		var kind := str(cond[0])
		if is_valid_type(kind):
			_add_use(out, str(cond[1]), normalize_type(kind), "read", label)


func _scan_effects(effects, label: String, out: Dictionary) -> void:
	if not (effects is Array):
		return
	for effect in effects:
		if not (effect is Array) or effect.size() < 2:
			continue
		var kind := str(effect[0])
		if is_valid_type(kind):
			_add_use(out, str(effect[1]), normalize_type(kind), "write", label)


func _add_use(out: Dictionary, name: String, type: String, kind: String, label: String) -> void:
	if not out.has(name):
		out[name] = {"reads": [], "writes": [], "types": {}}
	var entry: Dictionary = out[name]
	entry["types"][type] = true
	var list: Array = entry["reads"] if kind == "read" else entry["writes"]
	if not list.has(label):
		list.append(label)
