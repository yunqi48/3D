class_name NarrativeStateValidator
extends RefCounted

## 状态定义校验：变量名、类型、默认值、跨作用域冲突、引用类型冲突、未定义变量。

const VALID_TYPES := ["bool", "num", "str"]


static func normalize_type(type: String) -> String:
	return "bool" if type == "flag" else type


static func validate(db, refs: Dictionary) -> Array:
	var issues: Array = []
	var seen_any: Dictionary = {}
	var seen_by_scope := {"global": {}, "scene": {}}

	for scope in ["global", "scene"]:
		var list: Array = db.global_vars if scope == "global" else db.scene_vars
		var scope_seen: Dictionary = seen_by_scope[scope]
		for item in list:
			if not (item is Dictionary):
				continue
			var name := str(item.get("name", "")).strip_edges()
			var type := normalize_type(str(item.get("type", "")))
			if name.is_empty():
				_add(issues, "error", "empty_variable_name", scope, name, "变量名为空")
				continue
			if scope_seen.has(name):
				_add(issues, "error", "duplicate_variable", scope, name, "变量重复: " + name)
			else:
				scope_seen[name] = true
			if seen_any.has(name) and seen_any[name] != scope:
				_add(issues, "warning", "duplicate_variable_scope", scope, name,
					"变量 %s 同时定义在全局和场景作用域" % name)
			elif not seen_any.has(name):
				seen_any[name] = scope
			if not VALID_TYPES.has(type):
				_add(issues, "error", "bad_variable_type", scope, name, "变量类型非法: " + type)
				continue
			if not _default_ok(type, item.get("default")):
				_add(issues, "warning", "bad_default", scope, name,
					"%s 的默认值类型不匹配" % name)

	for name in refs.keys():
		var key := str(name)
		var entry: Dictionary = refs[name]
		var used_types: Array = []
		for used in entry.get("types", {}).keys():
			var normalized := normalize_type(str(used))
			if not used_types.has(normalized):
				used_types.append(normalized)
		if not seen_any.has(key):
			_add(issues, "warning", "undefined_variable", "", key,
				"引用了未定义的变量: " + key)
			continue
		var defined = db.find_any(key)
		if defined.is_empty():
			continue
		var defined_type := normalize_type(str(defined.get("variable", {}).get("type", "")))
		if used_types.size() > 1:
			_add(issues, "warning", "variable_multi_type", str(defined.get("scope", "")), key,
				"%s 在不同位置使用了多种类型: %s" % [key, ", ".join(_string_list(used_types))])
		if used_types.size() == 1 and defined_type != str(used_types[0]):
			_add(issues, "error", "variable_type_conflict", str(defined.get("scope", "")), key,
				"%s 定义为 %s，但数据里按 %s 使用" % [key, defined_type, str(used_types[0])])

	return issues


static func _default_ok(type: String, value) -> bool:
	match normalize_type(type):
		"bool":
			return typeof(value) == TYPE_BOOL
		"num":
			return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT
		"str":
			return typeof(value) == TYPE_STRING or typeof(value) == TYPE_STRING_NAME
	return false


static func _string_list(items: Array) -> PackedStringArray:
	var out: PackedStringArray = []
	for item in items:
		out.append(str(item))
	out.sort()
	return out


static func _add(issues: Array, level: String, code: String, scope: String, variable: String, message: String) -> void:
	issues.append({
		"level": level,
		"code": code,
		"scope": scope,
		"variable": variable,
		"message": message,
	})
