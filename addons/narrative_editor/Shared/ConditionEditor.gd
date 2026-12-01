class_name NarrativeConditionEditor
extends VBoxContainer

## 统一条件编辑器。条件格式：
## [["flag", "has_chip", "==", true], ["skill", "侦查", ">=", 50]]
## 多行之间是 AND；调用方可用 setup(conds, allowed_types) 限定可用类型。

signal changed(conditions: Array)

const TYPES := ["flag", "num", "str", "unlocked", "skill", "stat"]
const OPS := ["==", "!=", ">", "<", ">=", "<="]
const BOOL_TYPES := ["flag", "unlocked"]
const NUM_TYPES := ["num", "skill", "stat"]

var conditions: Array = []
var allowed_types: Array = []
var _box: VBoxContainer


func _ready() -> void:
	_box = VBoxContainer.new()
	add_child(_box)
	_rebuild()


func setup(conds: Array, types: Array = []) -> void:
	conditions = conds.duplicate(true) if conds is Array else []
	allowed_types = types.duplicate() if not types.is_empty() else TYPES.duplicate()
	if _box != null:
		_rebuild()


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
			conditions[i] = [str(types[0]), "new_flag", "==", _default_value(str(types[0]))]
			cond = conditions[i]
		elif not types.has(str(cond[0])):
			conditions[i] = [str(types[0]), str(cond[1]), "==", _default_value(str(types[0]))]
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


func _add_condition() -> void:
	var type := str(_types()[0])
	conditions.append([type, "new_flag", "==", _default_value(type)])
	_rebuild()
	_emit()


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
