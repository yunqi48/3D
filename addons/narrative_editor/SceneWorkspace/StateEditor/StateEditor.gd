class_name NarrativeStateEditor
extends Control

## 第二层「状态」标签页：变量定义、默认值、全局/场景作用域、引用分析、类型校验。
## state_tables（条件 -> 文本）仍留在「物品」标签页编辑，本页只做变量定义与引用。

signal request_interaction_tab
signal history_changed

const DB_SCRIPT := preload("res://addons/narrative_editor/Core/StateDatabase.gd")
const VALIDATOR := preload("res://addons/narrative_editor/Core/StateValidator.gd")
const JSON_SERVICE := preload("res://addons/narrative_editor/Core/JsonService.gd")
const HISTORY := preload("res://addons/narrative_editor/Core/HistoryManager.gd")
const TYPES := ["bool", "num", "str"]


func _normalize_type(type: String) -> String:
	return "bool" if type == "flag" else type

var db
var context = null

var _list: ItemList
var _inspector: VBoxContainer
var _validation_list: ItemList
var _status: Label
var _scope_opt: OptionButton
var _selected_name := ""
var _selected_scope := ""
var _built := false
var _history
var _applying_history := false
var _saved_snapshot := ""


func _ready() -> void:
	build()


func build() -> void:
	if _built:
		return
	_built = true
	_history = HISTORY.new()
	_history.changed.connect(func() -> void: history_changed.emit())
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 8)
	add_child(root)

	var top := HBoxContainer.new()
	root.add_child(top)
	var title := Label.new()
	title.text = "状态"
	title.add_theme_font_size_override("font_size", 20)
	top.add_child(title)
	var mode := Label.new()
	mode.text = "M4 · 变量定义 / 引用分析"
	mode.add_theme_color_override("font_color", Color("9aa0a6"))
	top.add_child(mode)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(spacer)
	_status = Label.new()
	_status.text = "未选择场景"
	_status.add_theme_color_override("font_color", Color("9aa0a6"))
	top.add_child(_status)

	var toolbar := HBoxContainer.new()
	root.add_child(toolbar)
	_scope_opt = OptionButton.new()
	_scope_opt.add_item("场景", 0)
	_scope_opt.add_item("全局", 1)
	_scope_opt.select(0)
	toolbar.add_child(_scope_opt)
	_add_button(toolbar, "新增变量", _on_add_variable)
	_add_button(toolbar, "删除变量", _on_delete_variable)
	_add_button(toolbar, "导入缺失变量", _on_import_missing)
	_add_button(toolbar, "重新扫描", _on_rescan)
	_add_button(toolbar, "校验", _on_validate)

	var hint := Label.new()
	hint.text = "状态表（条件 → 文本）仍在「物品」标签页底部编辑；本页管理变量定义与引用。"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", Color("9aa0a6"))
	root.add_child(hint)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.split_offset = 280
	root.add_child(split)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(260, 0)
	split.add_child(left)
	var list_label := Label.new()
	list_label.text = "变量（全局 / 场景）"
	left.add_child(list_label)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_on_list_selected)
	left.add_child(_list)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(right)
	var inspector_scroll := ScrollContainer.new()
	inspector_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(inspector_scroll)
	_inspector = VBoxContainer.new()
	_inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector_scroll.add_child(_inspector)

	var validation_label := Label.new()
	validation_label.text = "校验结果"
	right.add_child(validation_label)
	_validation_list = ItemList.new()
	_validation_list.custom_minimum_size = Vector2(0, 110)
	_validation_list.item_selected.connect(_on_validation_selected)
	right.add_child(_validation_list)


func _add_button(parent: HBoxContainer, text: String, on_pressed: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.pressed.connect(on_pressed)
	parent.add_child(button)


## 由 SceneWorkspace 在进入场景时调用。
func set_context(ctx) -> void:
	context = ctx
	_selected_name = ""
	_selected_scope = ""
	if ctx == null or str(ctx.scene_id).is_empty():
		db = null
		_clear_ui()
		_status.text = "未选择场景"
		return
	db = DB_SCRIPT.new()
	db.load_for_scene(str(ctx.scene_id), ctx.states_path())
	db.scan_references(ctx.dialogue_path(), ctx.interaction_path())
	_saved_snapshot = _snapshot()
	if _history != null:
		_history.reset(_saved_snapshot)
	_validation_list.clear()
	_refresh_all()
	_status.text = "已加载状态：%s" % str(ctx.scene_id)


func variable_options() -> Array:
	return db.variable_options() if db != null else []


func has_unsaved_changes() -> bool:
	return db != null and _snapshot() != _saved_snapshot


func save_file() -> bool:
	if db == null:
		return false
	var ok: bool = db.save()
	if ok:
		_saved_snapshot = _snapshot()
	_update_status()
	if not ok:
		_status.text = "保存失败: " + db.scene_path
	return ok


func _snapshot() -> String:
	if db == null:
		return ""
	return JSON_SERVICE.stringify({
		"global": db.global_vars,
		"scene": db.scene_vars,
	})


func _record_history() -> void:
	if _history != null and not _applying_history:
		_history.record(_snapshot())


func _touch(scope: String) -> void:
	db.mark_dirty(scope)
	_record_history()
	_update_status()


func can_undo() -> bool:
	return _history != null and _history.can_undo()


func can_redo() -> bool:
	return _history != null and _history.can_redo()


func undo() -> void:
	if _applying_history or not can_undo():
		return
	var snap = _history.undo()
	if snap != null:
		_apply_history_snapshot(str(snap))


func redo() -> void:
	if _applying_history or not can_redo():
		return
	var snap = _history.redo()
	if snap != null:
		_apply_history_snapshot(str(snap))


func _apply_history_snapshot(text: String) -> void:
	var parsed = JSON_SERVICE.parse(text)
	if not (parsed is Dictionary):
		return
	_applying_history = true
	db.global_vars.clear()
	db.global_vars.append_array(parsed.get("global", []).duplicate(true))
	db.scene_vars.clear()
	db.scene_vars.append_array(parsed.get("scene", []).duplicate(true))
	db.mark_dirty("global")
	db.mark_dirty("scene")
	_applying_history = false
	_refresh_all()
	_status.text = "未保存" if has_unsaved_changes() else "已保存"


func discard_changes() -> void:
	set_context(context)


func _clear_ui() -> void:
	if _list != null:
		_list.clear()
	if _inspector != null:
		for child in _inspector.get_children():
			_inspector.remove_child(child)
			child.queue_free()
	if _validation_list != null:
		_validation_list.clear()


func _refresh_all() -> void:
	_populate_list()
	if db == null:
		_build_inspector()
		_update_status()
		return
	if _selected_name.is_empty() or db.find_any(_selected_name).is_empty():
		var entries: Array = db.entries()
		if entries.is_empty():
			_selected_name = ""
			_selected_scope = ""
		else:
			_selected_scope = str(entries[0].get("scope", "scene"))
			_selected_name = str(entries[0].get("variable", {}).get("name", ""))
	_build_inspector()
	_sync_list_selection()
	_update_status()


func _populate_list() -> void:
	if _list == null:
		return
	_list.clear()
	if db == null:
		return
	for entry in db.entries():
		var scope := str(entry.get("scope", "scene"))
		var variable: Dictionary = entry.get("variable", {})
		var name := str(variable.get("name", ""))
		var type := str(variable.get("type", ""))
		var prefix := "[全局] " if scope == "global" else "[场景] "
		var index := _list.add_item("%s%s  (%s)" % [prefix, name, type])
		_list.set_item_metadata(index, {"scope": scope, "name": name})


func _sync_list_selection() -> void:
	if _list == null:
		return
	for i in _list.item_count:
		var meta = _list.get_item_metadata(i)
		if meta is Dictionary and str(meta.get("scope", "")) == _selected_scope and str(meta.get("name", "")) == _selected_name:
			_list.select(i)
			return


func _on_list_selected(index: int) -> void:
	var meta = _list.get_item_metadata(index)
	if not (meta is Dictionary):
		return
	_selected_scope = str(meta.get("scope", "scene"))
	_selected_name = str(meta.get("name", ""))
	_build_inspector()


func _build_inspector() -> void:
	if _inspector == null:
		return
	for child in _inspector.get_children():
		_inspector.remove_child(child)
		child.queue_free()
	if db == null or _selected_name.is_empty():
		_add_hint("选择左侧变量，或点「新增变量」。")
		return
	var variable: Dictionary = db.variable(_selected_name, _selected_scope)
	if variable.is_empty():
		_add_hint("变量不存在: " + _selected_name)
		return

	var title := Label.new()
	title.text = "%s · %s" % ["[全局]" if _selected_scope == "global" else "[场景]", _selected_name]
	title.add_theme_font_size_override("font_size", 18)
	_inspector.add_child(title)

	_line_field("变量名", _selected_name, func(text: String) -> void: _rename_selected(text))
	_line_field("作用域", "全局" if _selected_scope == "global" else "场景", Callable(), false)

	var type_row := HBoxContainer.new()
	_inspector.add_child(type_row)
	var type_label := Label.new()
	type_label.text = "类型"
	type_label.custom_minimum_size = Vector2(96, 0)
	type_row.add_child(type_label)
	var type_opt := OptionButton.new()
	for type in TYPES:
		type_opt.add_item(type)
	var type_index := TYPES.find(_normalize_type(str(variable.get("type", "bool"))))
	type_opt.select(maxi(0, type_index))
	type_opt.item_selected.connect(func(index: int) -> void: _change_type(TYPES[index]))
	type_row.add_child(type_opt)

	_build_default_field(variable)

	var desc_label := Label.new()
	desc_label.text = "说明"
	_inspector.add_child(desc_label)
	var desc := TextEdit.new()
	desc.text = str(variable.get("description", ""))
	desc.custom_minimum_size = Vector2(0, 64)
	desc.text_changed.connect(func() -> void:
		variable["description"] = desc.text
		db.mark_dirty(_selected_scope)
		_update_status())
	desc.focus_exited.connect(func() -> void: _record_history())
	_inspector.add_child(desc)

	var refs_title := Label.new()
	refs_title.text = "— 引用 —"
	_inspector.add_child(refs_title)
	var refs_label := Label.new()
	refs_label.text = _references_text(_selected_name)
	refs_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	refs_label.add_theme_color_override("font_color", Color("9aa0a6"))
	_inspector.add_child(refs_label)

	var del := Button.new()
	del.text = "删除变量"
	del.pressed.connect(_on_delete_variable)
	_inspector.add_child(del)


func _build_default_field(variable: Dictionary) -> void:
	var type := _normalize_type(str(variable.get("type", "bool")))
	var row := HBoxContainer.new()
	_inspector.add_child(row)
	var label := Label.new()
	label.text = "默认值"
	label.custom_minimum_size = Vector2(96, 0)
	row.add_child(label)

	if type == "bool":
		var check := CheckBox.new()
		check.button_pressed = bool(variable.get("default", false))
		check.toggled.connect(func(on: bool) -> void:
			variable["default"] = on
			_touch(_selected_scope))
		row.add_child(check)
		return

	var edit := LineEdit.new()
	edit.text = str(variable.get("default", ""))
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var commit := func(text: String) -> void:
		variable["default"] = _parse_default(type, text)
		_touch(_selected_scope)
	edit.text_submitted.connect(commit)
	edit.focus_exited.connect(func() -> void: commit.call(edit.text))
	row.add_child(edit)


func _parse_default(type: String, text: String):
	var value := text.strip_edges()
	if type == "num":
		if value.is_valid_int():
			return int(value)
		return value.to_float()
	return value


func _rename_selected(text: String) -> void:
	if db == null or _selected_name.is_empty():
		return
	var target := text.strip_edges()
	if target == _selected_name:
		return
	if target.is_empty():
		_status.text = "变量名不能为空"
		_build_inspector()
		return
	if not db.rename_variable(_selected_name, _selected_scope, target):
		_status.text = "变量名已存在或无效：" + target
		_build_inspector()
		return
	_selected_name = target
	_record_history()
	_refresh_all()
	_status.text = "变量已重命名（对话/交互里的旧引用不会自动改写）"


func _change_type(type: String) -> void:
	if db == null or _selected_name.is_empty():
		return
	var variable: Dictionary = db.variable(_selected_name, _selected_scope)
	if variable.is_empty():
		return
	variable["type"] = type
	variable["default"] = db.default_value_for(type)
	_touch(_selected_scope)
	_refresh_all()


func _references_text(name: String) -> String:
	var entry: Dictionary = db.references_for(name)
	if entry.is_empty():
		return "未被引用的变量。"
	var lines: Array[String] = []
	var types: Array = entry.get("types", {}).keys()
	types.sort()
	lines.append("使用类型：" + ", ".join(_string_list(types)))
	var reads: Array = entry.get("reads", [])
	if reads.is_empty():
		lines.append("读取：无")
	else:
		lines.append("读取：")
		for item in reads:
			lines.append("  · " + str(item))
	var writes: Array = entry.get("writes", [])
	if writes.is_empty():
		lines.append("写入：无")
	else:
		lines.append("写入：")
		for item in writes:
			lines.append("  · " + str(item))
	return "\n".join(lines)


func _on_add_variable() -> void:
	if db == null:
		return
	var scope: String = "global" if _scope_opt.selected == 1 else "scene"
	var name: String = db.next_variable_name(scope)
	var variable: Dictionary = db.add_variable(scope, name, "bool", false, "")
	if variable.is_empty():
		return
	_selected_scope = scope
	_selected_name = name
	_record_history()
	_refresh_all()


func _on_delete_variable() -> void:
	if db == null or _selected_name.is_empty():
		return
	if db.remove_variable(_selected_name, _selected_scope):
		_selected_name = ""
		_selected_scope = ""
		_record_history()
		_refresh_all()


func _on_import_missing() -> void:
	if db == null or context == null:
		return
	var added: int = db.import_missing_from_sources(context.dialogue_path(), context.interaction_path())
	if added > 0:
		_record_history()
	_refresh_all()
	if added > 0:
		_status.text = "导入 %d 个缺失变量（未保存）" % added
	else:
		_status.text = "没有发现缺失变量"


func _on_rescan() -> void:
	if db == null or context == null:
		return
	db.scan_references(context.dialogue_path(), context.interaction_path())
	_refresh_all()
	_status.text = "引用已重新扫描"


func validate_current() -> Array:
	if db == null:
		return []
	return VALIDATOR.validate(db, db.refs)


func focus_variable(name: String) -> bool:
	if db == null:
		return false
	var found: Dictionary = db.find_any(name)
	if found.is_empty():
		return false
	_selected_scope = str(found.get("scope", "scene"))
	_selected_name = name
	_sync_list_selection()
	_build_inspector()
	return true


func _on_validate() -> void:
	if db == null:
		return
	_validation_list.clear()
	var issues: Array = validate_current()
	for item in issues:
		var level := str(item.get("level", "warning"))
		var prefix := "错误" if level == "error" else "警告"
		var variable := str(item.get("variable", ""))
		var where := variable if not variable.is_empty() else "(项目)"
		var index := _validation_list.add_item("%s | %s: %s" % [prefix, where, str(item.get("message", ""))])
		_validation_list.set_item_metadata(index, {
			"scope": str(item.get("scope", "")),
			"name": variable,
		})
	_status.text = "校验完成：%d 个问题" % issues.size()


func _on_validation_selected(index: int) -> void:
	var meta = _validation_list.get_item_metadata(index)
	if not (meta is Dictionary):
		return
	var name := str(meta.get("name", ""))
	if name.is_empty() or db == null or db.find_any(name).is_empty():
		return
	var found: Dictionary = db.find_any(name)
	_selected_scope = str(found.get("scope", "scene"))
	_selected_name = name
	_sync_list_selection()
	_build_inspector()


func _line_field(label_text: String, value: String, on_commit: Callable, editable := true) -> LineEdit:
	var row := HBoxContainer.new()
	_inspector.add_child(row)
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size = Vector2(96, 0)
	row.add_child(label)
	var edit := LineEdit.new()
	edit.text = value
	edit.editable = editable
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if editable:
		edit.text_submitted.connect(on_commit)
		edit.focus_exited.connect(func() -> void: on_commit.call(edit.text))
	row.add_child(edit)
	return edit


func _add_hint(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Color("9aa0a6"))
	_inspector.add_child(label)


func _update_status() -> void:
	if _status == null:
		return
	if db == null:
		_status.text = "未选择场景"
		return
	var dirty := " *未保存" if has_unsaved_changes() else ""
	_status.text = "全局 %d · 场景 %d · %s%s" % [
		db.global_vars.size(), db.scene_vars.size(), db.scene_path, dirty]


func _string_list(items: Array) -> PackedStringArray:
	var out: PackedStringArray = []
	for item in items:
		out.append(str(item))
	return out
