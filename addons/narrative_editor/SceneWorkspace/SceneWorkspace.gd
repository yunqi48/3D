class_name NarrativeSceneWorkspace
extends Control

## 第二层：场景工作区。
## 三个标签页共享当前 SceneContext，但各自维护数据：
##   对话 —— 复用旧对话图编辑器核心
##   物品 —— 复用旧场景交互编辑器
##   状态 —— 阶段四实现
## 顶部保存/撤销/重做由工作区统一分发。

signal back_requested

const DIALOGUE_EDITOR_SCENE := preload("res://addons/narrative_editor/SceneWorkspace/DialogueEditor/DialogueEditor.tscn")
const INTERACTION_EDITOR := preload("res://addons/dialogue_graph/scene_interaction_panel.gd")
const STATE_EDITOR := preload("res://addons/narrative_editor/SceneWorkspace/StateEditor/StateEditor.gd")
const LOG := preload("res://addons/narrative_editor/Core/EditorLog.gd")
const VALIDATION_SERVICE := preload("res://addons/narrative_editor/Core/ValidationService.gd")
const SCENE_VALIDATOR := preload("res://addons/narrative_editor/Core/SceneValidator.gd")
const INTERACTION_VALIDATOR := preload("res://addons/narrative_editor/Core/InteractionValidator.gd")

var current_scene_id := ""
var dirty := false
var context = null

var _scene_label: Label
var _tabs: TabContainer
var _status: Label
var _dialogue_editor
var _interaction_editor
var _state_editor
var _undo_button: Button
var _redo_button: Button
var _validation_dialog: AcceptDialog
var _validation_list: ItemList
var _validation_issues: Array = []
var _active_tab := 0
var _built := false


func _ready() -> void:
	build()


## 幂等构建：场景树内外都可以调用。
func build() -> void:
	if _built:
		return
	_built = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 8)
	add_child(root)

	var top := HBoxContainer.new()
	root.add_child(top)
	var back_btn := Button.new()
	back_btn.text = "← 返回场景管理器"
	back_btn.pressed.connect(_on_back_pressed)
	top.add_child(back_btn)
	_scene_label = Label.new()
	_scene_label.text = "场景：未选择"
	_scene_label.add_theme_font_size_override("font_size", 20)
	top.add_child(_scene_label)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(spacer)
	var save_btn := Button.new()
	save_btn.text = "保存"
	save_btn.pressed.connect(_on_save_pressed)
	top.add_child(save_btn)
	_undo_button = Button.new()
	_undo_button.text = "撤销"
	_undo_button.disabled = true
	_undo_button.pressed.connect(_on_undo)
	top.add_child(_undo_button)
	_redo_button = Button.new()
	_redo_button.text = "重做"
	_redo_button.disabled = true
	_redo_button.pressed.connect(_on_redo)
	top.add_child(_redo_button)
	var validate_btn := Button.new()
	validate_btn.text = "校验全部"
	validate_btn.pressed.connect(_on_validate_all)
	top.add_child(validate_btn)

	_build_validation_dialog()

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_tabs)

	_dialogue_editor = DIALOGUE_EDITOR_SCENE.instantiate()
	_dialogue_editor.name = "对话"
	_tabs.add_child(_dialogue_editor)
	if not _dialogue_editor.is_inside_tree():
		_dialogue_editor._ready()

	_interaction_editor = INTERACTION_EDITOR.new()
	_interaction_editor.name = "物品"
	_interaction_editor.auto_load_default = false
	_tabs.add_child(_interaction_editor)
	if not _interaction_editor.is_inside_tree():
		_interaction_editor._ready()
	if _interaction_editor.has_method("set_file_bar_visible"):
		_interaction_editor.set_file_bar_visible(false)

	_state_editor = STATE_EDITOR.new()
	_state_editor.name = "状态"
	_tabs.add_child(_state_editor)
	if not _state_editor.is_inside_tree():
		_state_editor._ready()

	# 各编辑器历史变化时刷新工作区撤销/重做按钮和未保存提示。
	if _dialogue_editor.get("undo_redo") != null:
		_dialogue_editor.undo_redo.version_changed.connect(_on_editor_history_changed)
	_interaction_editor.history_changed.connect(_on_editor_history_changed)
	_state_editor.history_changed.connect(_on_editor_history_changed)

	_status = Label.new()
	_status.text = "M6 工作区 · 等待场景上下文"
	_status.add_theme_color_override("font_color", Color("9aa0a6"))
	root.add_child(_status)
	_tabs.tab_changed.connect(_on_tab_changed)
	_update_undo_buttons()


func _build_validation_dialog() -> void:
	_validation_dialog = AcceptDialog.new()
	_validation_dialog.title = "校验结果"
	_validation_dialog.min_size = Vector2i(860, 500)
	add_child(_validation_dialog)
	_validation_list = ItemList.new()
	_validation_list.custom_minimum_size = Vector2(840, 460)
	_validation_list.item_selected.connect(_on_validation_selected)
	_validation_dialog.add_child(_validation_list)


## Router 在进入工作区时调用。
func set_context(ctx) -> void:
	context = ctx
	current_scene_id = str(ctx.scene_id) if ctx != null else ""
	dirty = false
	if _scene_label != null:
		if current_scene_id.is_empty():
			_scene_label.text = "场景：未选择"
		else:
			_scene_label.text = "场景：%s（%s）" % [ctx.scene_name(), current_scene_id]

	var dialogue_path: String = ctx.dialogue_path() if ctx != null else ""
	var interaction_path: String = ctx.interaction_path() if ctx != null else ""
	LOG.write("workspace set_context scene=%s dialogue=%s interaction=%s" % [
		current_scene_id, dialogue_path, interaction_path])
	if _dialogue_editor != null:
		_dialogue_editor.open_scene_file(dialogue_path, current_scene_id)
	if _interaction_editor != null:
		_interaction_editor.open_file(interaction_path)
	if _state_editor != null:
		_state_editor.set_context(ctx)
	_sync_interaction_state_variables()
	_switch_tab(0)
	_update_undo_buttons()


## 兼容 M1 的简化入口；正式流程使用 set_context。
func set_scene(scene_id: String) -> void:
	current_scene_id = scene_id
	dirty = false
	if _scene_label != null:
		_scene_label.text = "场景：%s" % scene_id
	if _dialogue_editor != null:
		_dialogue_editor.open_scene_file("", scene_id)
	if _interaction_editor != null:
		_interaction_editor.open_file("")
	if _state_editor != null:
		_state_editor.set_context(null)
	_update_undo_buttons()


func has_unsaved_changes() -> bool:
	if dirty:
		return true
	if _dialogue_editor != null and _dialogue_editor.has_unsaved_changes():
		return true
	if _interaction_editor != null and _interaction_editor.has_unsaved_changes():
		return true
	if _state_editor != null and _state_editor.has_unsaved_changes():
		return true
	return false


func mark_dirty() -> void:
	dirty = true


func clear_dirty() -> void:
	dirty = false


func save_all() -> bool:
	var ok := true
	var saved_any := false
	if _dialogue_editor != null and _dialogue_editor.has_unsaved_changes():
		ok = _dialogue_editor.save_file() and ok
		saved_any = true
	if _interaction_editor != null and _interaction_editor.has_unsaved_changes():
		ok = _interaction_editor.save_file() and ok
		saved_any = true
	if _state_editor != null and _state_editor.has_unsaved_changes():
		ok = _state_editor.save_file() and ok
		saved_any = true
	if saved_any:
		_status.text = "已保存当前场景" if ok else "保存失败"
	else:
		_status.text = "没有需要保存的修改"
	if ok:
		dirty = false
	_update_undo_buttons()
	return ok


func discard_changes() -> void:
	dirty = false
	var dialogue_path: String = context.dialogue_path() if context != null else ""
	var interaction_path: String = context.interaction_path() if context != null else ""
	if _dialogue_editor != null:
		_dialogue_editor.open_scene_file(dialogue_path, current_scene_id)
	if _interaction_editor != null:
		_interaction_editor.open_file(interaction_path)
	if _state_editor != null:
		_state_editor.set_context(context)
	_status.text = "已放弃未保存修改"
	_update_undo_buttons()


## 离开工作区时的收尾钩子；M4 暂无额外持久状态。
func on_leave() -> void:
	pass


func _on_back_pressed() -> void:
	back_requested.emit()


func _on_save_pressed() -> void:
	save_all()


func _active_editor():
	match _active_tab:
		0:
			return _dialogue_editor
		1:
			return _interaction_editor
		2:
			return _state_editor
	return null


func _can_undo(editor) -> bool:
	return editor != null and editor.has_method("can_undo") and editor.can_undo()


func _can_redo(editor) -> bool:
	return editor != null and editor.has_method("can_redo") and editor.can_redo()


func _on_undo() -> void:
	var editor = _active_editor()
	if _can_undo(editor):
		editor.undo()
		_status.text = "已撤销"
	else:
		_status.text = "当前标签页没有可撤销的操作"
	_update_undo_buttons()


func _on_redo() -> void:
	var editor = _active_editor()
	if _can_redo(editor):
		editor.redo()
		_status.text = "已重做"
	else:
		_status.text = "当前标签页没有可重做的操作"
	_update_undo_buttons()


func _switch_tab(index: int) -> void:
	_active_tab = index
	if _tabs != null:
		_tabs.current_tab = index
	_on_tab_changed(index)


func _on_tab_changed(index: int) -> void:
	_active_tab = index
	_refresh_active_tab_status()
	_update_undo_buttons()


func _on_editor_history_changed() -> void:
	_update_undo_buttons()
	_refresh_active_tab_status()
	_sync_interaction_state_variables()


## 把状态页的变量定义注入物品/对话编辑器，供变量下拉使用。
func _sync_interaction_state_variables() -> void:
	if _state_editor == null:
		return
	var options: Array = _state_editor.variable_options()
	if _interaction_editor != null and _interaction_editor.has_method("set_state_variables"):
		_interaction_editor.set_state_variables(options)
	if _dialogue_editor != null and _dialogue_editor.has_method("set_state_variables"):
		_dialogue_editor.set_state_variables(options)


## 状态栏显示当前标签页是否还有未保存修改，避免改完没保存就去运行游戏。
func _refresh_active_tab_status() -> void:
	if _status == null:
		return
	var names := ["对话", "物品", "状态"]
	var title: String = names[_active_tab] if _active_tab >= 0 and _active_tab < names.size() else "?"
	var editor = _active_editor()
	var dirty: bool = editor != null and editor.has_method("has_unsaved_changes") and editor.has_unsaved_changes()
	_status.text = "当前标签页：%s%s" % [title, "（未保存）" if dirty else ""]


func _update_undo_buttons() -> void:
	if _undo_button == null or _redo_button == null:
		return
	var editor = _active_editor()
	_undo_button.disabled = not _can_undo(editor)
	_redo_button.disabled = not _can_redo(editor)


# ---------- 统一校验 ----------

func validate_all() -> Array:
	var scene_issues: Array = []
	if context != null and context.db != null:
		for item in SCENE_VALIDATOR.validate(context.db):
			var scene_id := str(item.get("scene_id", ""))
			if scene_id.is_empty() or scene_id == current_scene_id:
				scene_issues.append(item)
	var dialogue_issues: Array = _dialogue_editor.validate_current() if _dialogue_editor != null and _dialogue_editor.has_method("validate_current") else []
	var interaction_issues: Array = []
	if context != null and not context.interaction_path().is_empty() and _interaction_editor != null and _interaction_editor.has_method("validate_current"):
		interaction_issues = _interaction_editor.validate_current()
	if context != null and context.db != null and _interaction_editor != null:
		var known_transitions: Array = []
		for tr in context.db.transitions:
			if tr is Dictionary:
				var tid := str(tr.get("transition_id", "")).strip_edges()
				if tid.is_empty():
					tid = str(tr.get("from", "")) + "->" + str(tr.get("to", ""))
				known_transitions.append(tid)
		interaction_issues.append_array(INTERACTION_VALIDATOR.validate_transition_refs(
			_interaction_editor.get("data"), known_transitions))
	var state_issues: Array = _state_editor.validate_current() if _state_editor != null and _state_editor.has_method("validate_current") else []
	return VALIDATION_SERVICE.collect(scene_issues, dialogue_issues, interaction_issues, state_issues)


func _on_validate_all() -> void:
	_validation_issues = validate_all()
	_validation_list.clear()
	for item in _validation_issues:
		var level := str(item.get("level", "warning"))
		var prefix := "错误" if level == "error" else "警告"
		var domain := _domain_label(str(item.get("domain", "")))
		var index := _validation_list.add_item("%s | %s | %s" % [prefix, domain, str(item.get("message", ""))])
		_validation_list.set_item_metadata(index, item)
	_validation_dialog.popup_centered(Vector2i(880, 540))
	_status.text = "校验完成：%d 个问题" % _validation_issues.size()


func _domain_label(domain: String) -> String:
	match domain:
		"scene":
			return "场景"
		"dialogue":
			return "对话"
		"interaction":
			return "物品"
		"state":
			return "状态"
	return domain


func _on_validation_selected(index: int) -> void:
	var item = _validation_list.get_item_metadata(index)
	if not (item is Dictionary):
		return
	var domain := str(item.get("domain", ""))
	match domain:
		"dialogue":
			_switch_tab(0)
			if _dialogue_editor != null and _dialogue_editor.has_method("focus_node_index"):
				_dialogue_editor.focus_node_index(int(item.get("node_index", -1)))
			_validation_dialog.hide()
		"interaction":
			_switch_tab(1)
			var target := str(item.get("target", ""))
			var hotspot_id := target.trim_prefix("hotspot:").get_slice("/", 0)
			if _interaction_editor != null and _interaction_editor.has_method("focus_hotspot"):
				_interaction_editor.focus_hotspot(hotspot_id)
			_validation_dialog.hide()
		"state":
			_switch_tab(2)
			if _state_editor != null and _state_editor.has_method("focus_variable"):
				_state_editor.focus_variable(str(item.get("variable", "")))
			_validation_dialog.hide()
		_:
			_status.text = "场景问题需返回场景管理器处理：" + str(item.get("message", ""))
			_validation_dialog.hide()


func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo or not key.is_command_or_control_pressed():
		return
	if key.keycode == KEY_S:
		save_all()
		get_viewport().set_input_as_handled()
	elif key.keycode == KEY_Z and not key.shift_pressed:
		_on_undo()
		get_viewport().set_input_as_handled()
	elif key.keycode == KEY_Y or (key.keycode == KEY_Z and key.shift_pressed):
		_on_redo()
		get_viewport().set_input_as_handled()
