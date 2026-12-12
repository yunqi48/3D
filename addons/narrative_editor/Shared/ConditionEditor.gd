class_name NarrativeConditionEditor
extends VBoxContainer

## 统一条件编辑器。条件格式：
## [["bool", "has_chip", "==", true], ["skill", "侦查", ">=", 50]]
## 多行之间是 AND；调用方可用 setup(conds, allowed_types, variables) 限定类型并注入状态表。
## bool/num/str 的变量名在注入 variables 后改为状态表下拉；旧数据里的 flag 按 bool 处理。

signal changed(conditions: Array)

const TYPES := ["bool", "num", "str", "unlocked", "skill", "stat"]
const OPS := ["==", "!=", ">", "<", ">=", "<="]
const BOOL_TYPES := ["bool", "flag", "unlocked"]
const NUM_TYPES := ["num", "skill", "stat"]
const STATE_TYPES := ["bool", "flag", "num", "str"]

var conditions: Array = []
var allowed_types: Array = []
var variables: Array = []
var _box: VBoxContainer


func _ready() -> void:
	_box = VBoxContainer.new()
	add_child(_box)
	_rebuild()


func setup(conds: Array, types: Array = [], vars: Array = []) -> void:
	conditions = conds.duplicate(true) if conds is Array else []
	var raw_types: Array = types.duplicate() if not types.is_empty() else TYPES.duplicate()
	allowed_types = _normalize_types(raw_types)
	variables = vars.duplicate(true) if vars is Array else []
	for cond in conditions:
		if cond is Array and not cond.is_empty():
			cond[0] = _normalize_type(str(cond[0]))
	if _box != null:
		_rebuild()


func _normalize_type(type: String) -> String:
	return "bool" if type == "flag" else type


func _normalize_types(types: Array) -> Array:
	var out: Array = []
	for type in types:
		var normalized := _normalize_type(str(type))
		if not out.has(normalized):
			out.append(normalized)
	return out


func _types() -> Array:
	return allowed_types if not allowed_types.is_empty() else TYPES


func _rebuild() -> void:
	for child in _box.get_children():
		_box.remove_child(child)
		child.queue_free()

	var types := _types()
	for i in conditions.size():
		var cond: Array = conditions[i]
		if not (cond is Array) or cond.size() < 4:
			conditions[i] = _default_condition(str(types[0]))
			cond = conditions[i]
		else:
			cond[0] = _normalize_type(str(cond[0]))
			if not types.has(str(cond[0])):
				conditions[i] = _default_condition(str(types[0]))
				cond = conditions[i]
		_build_row(i, cond)

	var add := Button.new()
	add.text = "＋ 条件"
	add.pressed.connect(_add_condition)
	_box.add_child(add)


func _build_row(index: int, cond: Array) -> void:
	var types := _types()
	var row := HBoxContainer.new()
	_box.add_child(row)

	var type_opt := OptionButton.new()
	for t in types:
		type_opt.add_item(str(t))
	type_opt.select(maxi(0, types.find(str(cond[0]))))
	type_opt.item_selected.connect(func(idx: int) -> void:
		cond[0] = types[idx]
		cond[3] = _default_value(str(types[idx]))
		_rebuild()
		_emit())
	row.add_child(type_opt)

	if STATE_TYPES.has(_normalize_type(str(cond[0]))) and not variables.is_empty():
		row.add_child(_build_variable_option(str(cond[0]), str(cond[1]), func(name: String) -> void:
			cond[1] = name
			_emit()))
	else:
		var name_edit := LineEdit.new()
		name_edit.text = str(cond[1])
		name_edit.custom_minimum_size = Vector2(120, 0)
		name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_edit.placeholder_text = "变量名 / 技能名 / 属性名"
		name_edit.text_submitted.connect(func(t: String) -> void:
			cond[1] = t.strip_edges()
			_emit())
		name_edit.focus_exited.connect(func() -> void:
			cond[1] = name_edit.text.strip_edges()
			_emit())
		row.add_child(name_edit)

	var ops := _ops_for(str(cond[0]))
	var op_opt := OptionButton.new()
	for op in ops:
		op_opt.add_item(op)
	op_opt.select(maxi(0, ops.find(str(cond[2]))))
	op_opt.item_selected.connect(func(idx: int) -> void:
		cond[2] = ops[idx]
		_emit())
	row.add_child(op_opt)

	var value_edit := LineEdit.new()
	value_edit.text = _value_text(str(cond[0]), cond[3])
	value_edit.custom_minimum_size = Vector2(90, 0)
	value_edit.placeholder_text = "值"
	value_edit.text_submitted.connect(func(t: String) -> void:
		cond[3] = _parse_value(str(cond[0]), t)
		_emit())
	value_edit.focus_exited.connect(func() -> void:
		cond[3] = _parse_value(str(cond[0]), value_edit.text)
		_emit())
	row.add_child(value_edit)

	var del := Button.new()
	del.text = "×"
	del.pressed.connect(func() -> void:
		conditions.remove_at(index)
		_rebuild()
		_emit())
	row.add_child(del)


## 状态类型（bool/num/str）的变量下拉：只列状态表里对应类型的变量。
## 当前值不在表里时保留为“未定义”项，提示用户重新选择。
func _build_variable_option(type: String, current: String, on_pick: Callable) -> OptionButton:
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.custom_minimum_size = Vector2(120, 0)
	var normalized := _normalize_type(type)
	var found := false
	for item in variables:
		if not (item is Dictionary):
			continue
		if _normalize_type(str(item.get("type", "bool"))) != normalized:
			continue
		var name := str(item.get("name", "")).strip_edges()
		if name.is_empty():
			continue
		var idx := opt.item_count
		opt.add_item(name)
		opt.set_item_metadata(idx, name)
		if name == current:
			opt.select(idx)
			found = true
	if not current.is_empty() and not found:
		var idx := opt.item_count
		opt.add_item("%s（未定义）" % current)
		opt.set_item_metadata(idx, current)
		opt.select(idx)
	if opt.item_count == 0:
		opt.add_item("（状态表里没有该类型的变量）")
		opt.set_item_metadata(0, "")
		opt.disabled = true
	opt.item_selected.connect(func(idx: int) -> void:
		var meta = opt.get_item_metadata(idx)
		on_pick.call(str(meta) if meta != null else ""))
	return opt


func _add_condition() -> void:
	var type := str(_types()[0])
	conditions.append(_default_condition(type))
	_rebuild()
	_emit()


func _default_condition(type: String) -> Array:
	return [type, _first_variable_for(type), "==", _default_value(type)]


func _first_variable_for(type: String) -> String:
	var normalized := _normalize_type(type)
	for item in variables:
		if not (item is Dictionary):
			continue
		if _normalize_type(str(item.get("type", "bool"))) != normalized:
			continue
		var name := str(item.get("name", "")).strip_edges()
		if not name.is_empty():
			return name
	return ""


func _ops_for(type: String) -> Array:
	if BOOL_TYPES.has(type):
		return ["==", "!="]
	return OPS


func _default_value(type: String):
	if BOOL_TYPES.has(type):
		return true
	if NUM_TYPES.has(type):
		return 0
	return ""


func _parse_value(type: String, text: String):
	var t := text.strip_edges()
	if BOOL_TYPES.has(type):
		return t.to_lower() == "true"
	if NUM_TYPES.has(type):
		if t.is_valid_int():
			return int(t)
		return t.to_float()
	return text


func _value_text(type: String, value) -> String:
	if BOOL_TYPES.has(type):
		return "true" if bool(value) else "false"
	return str(value)


func _emit() -> void:
	changed.emit(conditions.duplicate(true))
