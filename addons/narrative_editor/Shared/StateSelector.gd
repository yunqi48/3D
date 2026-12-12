class_name NarrativeStateSelector
extends VBoxContainer

## 变量选择器：只允许从状态表（StateDatabase.variable_options）里选择，支持搜索。
## 旧数据里的 "flag" 统一显示为 "bool"；运行时仍兼容 flag。
## 用法：
##   var selector = NarrativeStateSelector.new()
##   selector.set_variables(options, "cola")
##   selector.variable_selected.connect(...)

signal variable_selected(name: String, type: String)

const TYPE_ALIASES := {"flag": "bool"}

var variables: Array = []

var _label: Label
var _button: Button
var _popup: PopupPanel
var _search: LineEdit
var _list: ItemList
var _entries: Array = []
var _allowed_types: Array = []
var _current_name := ""
var _current_type := ""
var _block_signal := false


func _ready() -> void:
	_ensure_ui()
	_rebuild()


func _ensure_ui() -> void:
	if _button != null:
		return
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label = Label.new()
	_label.text = "变量"
	add_child(_label)

	_button = Button.new()
	_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button.clip_text = true
	_button.text = "（未选择变量）"
	_button.pressed.connect(_open_popup)
	add_child(_button)

	_popup = PopupPanel.new()
	_popup.size = Vector2i(320, 300)
	add_child(_popup)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	_popup.add_child(margin)
	var box := VBoxContainer.new()
	margin.add_child(box)
	_search = LineEdit.new()
	_search.placeholder_text = "搜索变量..."
	_search.text_changed.connect(_on_search_changed)
	box.add_child(_search)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.custom_minimum_size = Vector2(280, 220)
	_list.item_selected.connect(_on_item_selected)
	_list.item_activated.connect(_on_item_activated)
	box.add_child(_list)


func set_variables(list: Array, selected_name := "", allowed_types: Array = []) -> void:
	variables = list.duplicate(true) if list is Array else []
	_allowed_types = allowed_types.duplicate() if allowed_types is Array else []
	_ensure_ui()
	_current_name = ""
	_current_type = ""
	if not selected_name.is_empty():
		var entry := _raw_entry(selected_name)
		if not entry.is_empty():
			_current_name = str(entry.get("name", ""))
			_current_type = _normalize_type(str(entry.get("type", "bool")))
		else:
			# 保留旧数据里的未定义变量，让用户能看到并重新选择。
			_current_name = selected_name
			_current_type = ""
	_rebuild()


## 选中的变量名。
func selected_name() -> String:
	return _current_name


## 选中的变量类型（flag 会归一为 bool）。
func selected_type() -> String:
	return _current_type


func select_variable(name: String) -> void:
	var entry := _find_entry(name)
	if entry.is_empty():
		return
	_choose(entry)


func _raw_entry(name: String) -> Dictionary:
	for item in variables:
		if item is Dictionary and str(item.get("name", "")) == name:
			return item
	return {}


func _find_entry(name: String) -> Dictionary:
	for entry in _entries:
		if str(entry.get("name", "")) == name:
			return entry
	return {}


func _rebuild() -> void:
	_entries.clear()
	for item in variables:
		if not (item is Dictionary):
			continue
		var var_name := str(item.get("name", "")).strip_edges()
		if var_name.is_empty():
			continue
		var var_type := _normalize_type(str(item.get("type", "bool")))
		if not _allowed_types.is_empty() and not _allowed_types.has(var_type):
			continue
		_entries.append({
			"name": var_name,
			"type": var_type,
			"description": str(item.get("description", "")),
			"scope": str(item.get("scope", "")),
		})
	_update_button()


func _update_button() -> void:
	if _button == null:
		return
	if _current_name.is_empty():
		_button.text = "（未选择变量）" if not _entries.is_empty() else "（状态表为空，请先在状态页添加变量）"
		_button.remove_theme_color_override("font_color")
		_button.disabled = _entries.is_empty()
		return
	if _current_type.is_empty():
		_button.text = "%s（未定义）" % _current_name
		_button.add_theme_color_override("font_color", Color("d89a8f"))
	else:
		_button.text = "%s (%s)" % [_current_name, _current_type]
		_button.remove_theme_color_override("font_color")
	_button.disabled = _entries.is_empty()


func _open_popup() -> void:
	if _entries.is_empty():
		return
	_block_signal = true
	_search.text = ""
	_block_signal = false
	_refresh_list("")
	_block_signal = true
	_list.deselect_all()
	if not _current_name.is_empty():
		for i in _list.item_count:
			var meta = _list.get_item_metadata(i)
			if meta is Dictionary and str(meta.get("name", "")) == _current_name:
				_list.select(i)
				_list.ensure_current_is_visible()
				break
	_block_signal = false
	var pos := _button.get_screen_position() + Vector2(0, _button.size.y)
	var width := maxi(int(_button.size.x), 320)
	_popup.popup(Rect2i(Vector2i(pos), Vector2i(width, 300)))
	_search.grab_focus()


func _refresh_list(query: String) -> void:
	_list.clear()
	var needle := query.strip_edges().to_lower()
	for entry in _entries:
		var name := str(entry.get("name", ""))
		var type := str(entry.get("type", ""))
		var description := str(entry.get("description", ""))
		if not needle.is_empty():
			var haystack := ("%s %s %s" % [name, type, description]).to_lower()
			if not haystack.contains(needle):
				continue
		var idx := _list.add_item("%s (%s)" % [name, type])
		_list.set_item_metadata(idx, entry)
		if not description.is_empty():
			_list.set_item_tooltip(idx, description)
	if _list.item_count == 0:
		_list.add_item("（没有匹配的变量）")


func _on_search_changed(text: String) -> void:
	if _block_signal:
		return
	_refresh_list(text)


func _on_item_selected(idx: int) -> void:
	if _block_signal or idx < 0:
		return
	var meta = _list.get_item_metadata(idx)
	if meta is Dictionary:
		_choose(meta)


func _on_item_activated(idx: int) -> void:
	if _block_signal or idx < 0:
		return
	var meta = _list.get_item_metadata(idx)
	if meta is Dictionary:
		_choose(meta)


func _choose(entry: Dictionary) -> void:
	var new_name := str(entry.get("name", ""))
	var new_type := _normalize_type(str(entry.get("type", "bool")))
	_close_popup()
	if new_name == _current_name and new_type == _current_type:
		return
	_current_name = new_name
	_current_type = new_type
	_update_button()
	variable_selected.emit(new_name, new_type)


func _close_popup() -> void:
	if _popup != null:
		_popup.hide()


func _normalize_type(type: String) -> String:
	return str(TYPE_ALIASES.get(type, type))
