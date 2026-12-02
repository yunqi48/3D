class_name NarrativeStateSelector
extends HBoxContainer

## 变量下拉。物品/对话编辑器共用；变量列表由 StateDatabase.variable_options() 提供。

signal variable_selected(name: String, type: String)

var variables: Array = []
var _opt: OptionButton
var _label: Label
var _block_signal := false


func _ready() -> void:
	_ensure_ui()
	_rebuild()


func _ensure_ui() -> void:
	if _opt != null:
		return
	_label = Label.new()
	_label.text = "变量"
	_label.custom_minimum_size = Vector2(110, 0)
	add_child(_label)
	_opt = OptionButton.new()
	_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_opt.item_selected.connect(_on_selected)
	add_child(_opt)


func set_variables(list: Array, selected_name := "", allowed_types: Array = []) -> void:
	variables = list.duplicate(true)
	_ensure_ui()
	_rebuild(selected_name, allowed_types)


func _rebuild(selected_name := "", allowed_types: Array = []) -> void:
	_opt.clear()
	var selected_index := -1
	for item in variables:
		if not (item is Dictionary):
			continue
		var var_name := str(item.get("name", ""))
		var var_type := str(item.get("type", "flag"))
		if var_name.is_empty():
			continue
		if not allowed_types.is_empty() and not allowed_types.has(var_type):
			continue
		var idx := _opt.item_count
		_opt.add_item("%s (%s)" % [var_name, var_type])
		_opt.set_item_metadata(idx, {"name": var_name, "type": var_type})
		if var_name == selected_name:
			selected_index = idx
	_opt.disabled = _opt.item_count == 0
	if selected_index >= 0:
		_opt.select(selected_index)
	elif _opt.item_count > 0:
		_opt.select(0)


func select_variable(name: String) -> void:
	if _opt == null:
		return
	var current := selected_name()
	for i in _opt.item_count:
		var meta = _opt.get_item_metadata(i)
		if meta is Dictionary and str(meta.get("name", "")) == name:
			_opt.select(i)
			# OptionButton.select() 不会触发 item_selected，这里手动补发。
			if current != name:
				variable_selected.emit(name, str(meta.get("type", "")))
			return


func selected_name() -> String:
	if _opt == null or _opt.selected < 0:
		return ""
	var meta = _opt.get_item_metadata(_opt.selected)
	return str(meta.get("name", "")) if meta is Dictionary else ""


func selected_type() -> String:
	if _opt == null or _opt.selected < 0:
		return ""
	var meta = _opt.get_item_metadata(_opt.selected)
	return str(meta.get("type", "")) if meta is Dictionary else ""


func _on_selected(idx: int) -> void:
	if _block_signal:
		return
	var meta = _opt.get_item_metadata(idx)
	if meta is Dictionary:
		variable_selected.emit(str(meta.get("name", "")), str(meta.get("type", "")))
