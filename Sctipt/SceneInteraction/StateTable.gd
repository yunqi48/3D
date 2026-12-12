class_name StateTable
extends RefCounted

## 状态表：按顺序匹配“条件 -> 文本”，第一条成立就用它；没有 default 返回空串。
## ctx = { "vars": Dictionary, "sheet": CharacterSheet|null, "unlocked": Dictionary }

static func find_row(rows: Array, ctx: Dictionary) -> Dictionary:
	for row in rows:
		if not (row is Dictionary):
			continue
		if row.has("default"):
			return row
		if _conds_ok(row.get("if", []), ctx):
			return row
	return {}


static func evaluate(rows: Array, ctx: Dictionary) -> String:
	var row := find_row(rows, ctx)
	if row.is_empty():
		return ""
	return str(row.get("text", row.get("default", "")))


static func conditions_ok(conds, ctx: Dictionary) -> bool:
	return _conds_ok(conds, ctx)


static func _conds_ok(conds, ctx: Dictionary) -> bool:
	if not (conds is Array):
		return false
	for cond in conds:
		if not _cond_ok(cond, ctx):
			return false
	return true


static func _cond_ok(cond, ctx: Dictionary) -> bool:
	if not (cond is Array) or cond.size() < 4:
		return false
	var kind := str(cond[0])
	var name := str(cond[1])
	var op := str(cond[2])
	var expected = cond[3]
	match kind:
		"bool", "flag":
			var vars: Dictionary = ctx.get("vars", {})
			if not vars.has(name):
				return false
			return _cmp_bool(bool(vars[name]), bool(expected), op)
		"num":
			var vars: Dictionary = ctx.get("vars", {})
			if not vars.has(name):
				return false
			return _cmp_num(float(vars[name]), float(expected), op)
		"str":
			var vars: Dictionary = ctx.get("vars", {})
			if not vars.has(name):
				return false
			return _cmp_str(str(vars[name]), str(expected), op)
		"unlocked":
			var unlocked: Dictionary = ctx.get("unlocked", {})
			return _cmp_bool(bool(unlocked.get(name, false)), bool(expected), op)
		"skill":
			var sheet = ctx.get("sheet", null)
			if sheet == null:
				return false
			return _cmp_num(float(sheet.skill_value(name)), float(expected), op)
		"stat":
			var sheet = ctx.get("sheet", null)
			if sheet == null:
				return false
			return _cmp_num(float(_stat_value(sheet, name)), float(expected), op)
	return false


static func _stat_value(sheet, stat_name: String) -> int:
	match stat_name:
		"HP", "MP", "SAN", "MOV", "BUILD":
			return int(sheet.derived().get(stat_name, 0))
		"LUCK":
			return int(sheet.luck())
		_:
			return int(sheet.characteristic(stat_name))


static func _cmp_bool(a: bool, b: bool, op: String) -> bool:
	match op:
		"==": return a == b
		"!=": return a != b
	return false


static func _cmp_num(a: float, b: float, op: String) -> bool:
	match op:
		"==": return is_equal_approx(a, b)
		"!=": return not is_equal_approx(a, b)
		">": return a > b
		"<": return a < b
		">=": return a >= b
		"<=": return a <= b
	return false


static func _cmp_str(a: String, b: String, op: String) -> bool:
	match op:
		"==": return a == b
		"!=": return a != b
		">": return a > b
		"<": return a < b
		">=": return a >= b
		"<=": return a <= b
	return false
