class_name NarrativeSceneEditor
extends Control

## 第一层：场景管理器。
## 以 Scenes.json 为真源，管理项目级场景列表、场景关系图和转场条件。
## 双击场景节点/列表会发 open_scene_requested，由 Router 切到第二层工作区。

signal open_scene_requested(scene_id: String)

const DB_SCRIPT := preload("res://addons/narrative_editor/Core/SceneDatabase.gd")
const GRAPH_SCRIPT := preload("res://addons/narrative_editor/SceneEditor/SceneGraphView.gd")
const INSPECTOR_SCRIPT := preload("res://addons/narrative_editor/SceneEditor/SceneInspector.gd")
const VALIDATOR_SCRIPT := preload("res://addons/narrative_editor/Core/SceneValidator.gd")
const MIGRATION := preload("res://addons/narrative_editor/Core/MigrationService.gd")
const LOG := preload("res://addons/narrative_editor/Core/EditorLog.gd")
const SKILL_EDITOR_SCRIPT := preload("res://addons/narrative_editor/SkillEditor/SkillEditor.gd")
const MAIN_EDITOR_SCENE := "res://addons/narrative_editor/MainEditor/MainEditor.tscn"

var db
var _graph_view
var _inspector
var _scene_list: ItemList
var _error_list: ItemList
var _status: Label
var _delete_dialog: ConfirmationDialog
var _reload_dialog: ConfirmationDialog
var _migrate_dialog: ConfirmationDialog
var _standalone_label: Label
var _standalone_button: Button
var _selected_id := ""
var _pending_delete_id := ""
var _built := false
var _selecting := false
var _last_click_index := -1
var _last_click_ms := 0
var _last_open_ms := 0
var _skill_editor = null


func _ready() -> void:
	# 独立运行 SceneEditor.tscn（F6）时也要有鼠标指针。
	if is_inside_tree():
		NarrativeEditorInput.prepare(get_tree())
	build()


## 幂等构建：场景树内外都可以调用。
func build() -> void:
	if _built:
		return
	_built = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	_load_database()
	if is_inside_tree():
		call_deferred("_check_standalone")


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 8)
	add_child(root)

	var top := HBoxContainer.new()
	root.add_child(top)
	var title := Label.new()
	title.text = "场景管理器"
	title.add_theme_font_size_override("font_size", 22)
	top.add_child(title)
	var mode := Label.new()
	mode.text = "M6 · Scenes.json 驱动 · build 2026-12-01"
	mode.add_theme_color_override("font_color", Color("9aa0a6"))
	top.add_child(mode)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(spacer)
	_status = Label.new()
	_status.text = "就绪"
	_status.add_theme_color_override("font_color", Color("9aa0a6"))
	top.add_child(_status)

	var toolbar := HBoxContainer.new()
	root.add_child(toolbar)
	_add_toolbar_button(toolbar, "新建场景", _on_new_scene)
	_add_toolbar_button(toolbar, "打开场景", _on_open_selected)
	_add_toolbar_button(toolbar, "删除场景", _on_delete_scene)
	_add_toolbar_button(toolbar, "导入缺失场景", _on_import_missing)
	_add_toolbar_button(toolbar, "校验", _on_validate)
	_add_toolbar_button(toolbar, "技能配置", _on_open_skill_editor)
	_add_toolbar_button(toolbar, "迁移检查", _on_migration_check)
	_add_toolbar_button(toolbar, "执行迁移", _on_migration_apply)
	_add_toolbar_button(toolbar, "保存", _on_save)
	_add_toolbar_button(toolbar, "重新加载", _on_reload)

	_standalone_label = Label.new()
	_standalone_label.text = "独立预览模式：这里只有场景管理器。双击不会进入工作区，请运行 MainEditor.tscn 或点击右侧按钮。"
	_standalone_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_standalone_label.add_theme_color_override("font_color", Color("ffb84d"))
	_standalone_label.visible = false
	root.add_child(_standalone_label)
	_standalone_button = Button.new()
	_standalone_button.text = "打开完整剧情编辑器 →"
	_standalone_button.visible = false
	_standalone_button.pressed.connect(_on_launch_full_editor)
	root.add_child(_standalone_button)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.split_offset = 250
	root.add_child(split)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(230, 0)
	split.add_child(left)
	var list_label := Label.new()
	list_label.text = "场景列表"
	left.add_child(list_label)
	_scene_list = ItemList.new()
	_scene_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scene_list.item_selected.connect(_on_scene_list_selected)
	_scene_list.item_activated.connect(_on_scene_list_activated)
	_scene_list.item_clicked.connect(_on_scene_list_clicked)
	_scene_list.gui_input.connect(_on_scene_list_gui_input)
	left.add_child(_scene_list)
	var enter_selected := Button.new()
	enter_selected.text = "进入选中场景 →"
	enter_selected.pressed.connect(_on_open_selected)
	left.add_child(enter_selected)

	var center := VBoxContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(center)
	var legend := Label.new()
	legend.text = "拖左侧场景的右侧输出口到另一个场景的输入口，建立转场。双击节点进入工作区。"
	legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	legend.add_theme_color_override("font_color", Color("9aa0a6"))
	center.add_child(legend)
	_graph_view = GRAPH_SCRIPT.new()
	_graph_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_graph_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.add_child(_graph_view)
	if not _graph_view.is_inside_tree():
		_graph_view.build()
	_graph_view.scene_selected.connect(_on_graph_scene_selected)
	_graph_view.scene_activated.connect(_on_graph_scene_activated)
	_graph_view.transition_created.connect(_on_transition_created)
	_graph_view.transition_deleted.connect(_on_transition_deleted)
	_graph_view.node_moved.connect(_on_node_moved)
	_graph_view.scene_delete_requested.connect(_request_delete_scene)

	var error_label := Label.new()
	error_label.text = "校验结果"
	center.add_child(error_label)
	_error_list = ItemList.new()
	_error_list.custom_minimum_size = Vector2(0, 120)
	_error_list.item_selected.connect(_on_error_selected)
	center.add_child(_error_list)

	var right_scroll := ScrollContainer.new()
	right_scroll.custom_minimum_size = Vector2(340, 0)
	split.add_child(right_scroll)
	_inspector = INSPECTOR_SCRIPT.new()
	_inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.add_child(_inspector)
	_inspector.changed.connect(_on_inspector_changed)
	_inspector.open_scene_requested.connect(_on_inspector_open_scene)
	_inspector.transition_add_requested.connect(_on_transition_add_requested)
	_inspector.transition_remove_requested.connect(_on_transition_remove_requested)
	_inspector.transition_retargeted.connect(_on_transition_retargeted)

	_delete_dialog = ConfirmationDialog.new()
	_delete_dialog.title = "删除场景"
	_delete_dialog.confirmed.connect(_confirm_delete)
	add_child(_delete_dialog)

	_reload_dialog = ConfirmationDialog.new()
	_reload_dialog.title = "重新加载"
	_reload_dialog.dialog_text = "有未保存的修改，重新加载会丢弃它们。继续吗？"
	_reload_dialog.confirmed.connect(_load_database)
	add_child(_reload_dialog)

	_migrate_dialog = ConfirmationDialog.new()
	_migrate_dialog.title = "执行数据迁移"
	_migrate_dialog.dialog_text = "将先备份到 Text/Backups/，再补齐场景、状态路径和缺失变量。继续吗？"
	_migrate_dialog.confirmed.connect(_confirm_migration)
	add_child(_migrate_dialog)


func _add_toolbar_button(parent: HBoxContainer, text: String, on_pressed: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.pressed.connect(on_pressed)
	parent.add_child(button)


func _load_database() -> void:
	db = DB_SCRIPT.new()
	db.load_from(DB_SCRIPT.DEFAULT_PATH)
	if db.scenes.is_empty():
		var added: int = db.import_missing_from_sources(DB_SCRIPT.DIALOGUE_SOURCES)
		if added > 0:
			db.dirty = true
	_refresh_all()
	if not _selected_id.is_empty():
		_select_scene(_selected_id, false)


func has_unsaved_changes() -> bool:
	return db != null and db.dirty


func _refresh_all() -> void:
	_selecting = true
	_populate_scene_list()
	_graph_view.render(db)
	if _selected_id.is_empty() or not db.has_graph_node(_selected_id):
		_selected_id = _first_scene_id()
		if _selected_id.is_empty():
			_selected_id = DB_SCRIPT.START_ID
	if _selected_id.is_empty():
		_inspector.setup(db, "")
	else:
		_graph_view.focus_scene(_selected_id, false)
		_inspector.setup(db, _selected_id)
	_sync_list_selection()
	_selecting = false
	_update_status()


func _populate_scene_list() -> void:
	_scene_list.clear()
	for scene in db.scenes:
		if not (scene is Dictionary):
			continue
		var scene_id := str(scene.get("scene_id", ""))
		var scene_name := str(scene.get("name", scene_id))
		var index := _scene_list.add_item("%s  (%s)" % [scene_name, scene_id])
		_scene_list.set_item_metadata(index, scene_id)


func _sync_list_selection() -> void:
	for i in _scene_list.item_count:
		if str(_scene_list.get_item_metadata(i)) == _selected_id:
			_scene_list.select(i)
			return
	_scene_list.deselect_all()


func _first_scene_id() -> String:
	for scene in db.scenes:
		if scene is Dictionary:
			var id := str(scene.get("scene_id", ""))
			if not id.is_empty():
				return id
	return ""


func _select_scene(scene_id: String, center: bool) -> void:
	if not db.has_scene(scene_id):
		return
	_select_node(scene_id, center)


func _select_node(node_id: String, center: bool) -> void:
	if _selecting or node_id.is_empty() or not db.has_graph_node(node_id):
		return
	_selecting = true
	_selected_id = node_id
	_inspector.setup(db, node_id)
	_sync_list_selection()
	_graph_view.focus_scene(node_id, center)
	_selecting = false
	_update_status()


func _update_status() -> void:
	if db == null:
		return
	var text := "%d 场景 · %d 转场 · %s" % [db.scenes.size(), db.transitions.size(), db.path]
	if db.dirty:
		text += "  *未保存"
	_status.text = text


# ---------- 列表 / 画布选择 ----------

func _on_scene_list_selected(index: int) -> void:
	# 单击只选中，不移动画布视角；避免看起来像“跳回初始视角”。
	_select_scene(str(_scene_list.get_item_metadata(index)), false)


func _on_scene_list_activated(index: int) -> void:
	_open_scene(str(_scene_list.get_item_metadata(index)))


## 直接在 ItemList 的 gui_input 上兜底检测双击，绕开 item_activated 的平台差异。
func _on_scene_list_gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed or not mb.double_click:
		return
	var index := _scene_list.get_item_at_position(_scene_list.get_local_mouse_position())
	if index < 0:
		return
	_open_scene(str(_scene_list.get_item_metadata(index)))


## ItemList 的 item_activated 在部分平台/主题下不触发双击，这里补一层手动检测。
func _on_scene_list_clicked(index: int, _at_position: Vector2, mouse_button_index: int) -> void:
	if mouse_button_index != MOUSE_BUTTON_LEFT:
		return
	var now := Time.get_ticks_msec()
	if index == _last_click_index and now - _last_click_ms <= 400:
		_last_click_index = -1
		_open_scene(str(_scene_list.get_item_metadata(index)))
	else:
		_last_click_index = index
		_last_click_ms = now


func _on_graph_scene_selected(scene_id: String) -> void:
	_select_node(scene_id, false)


func _on_graph_scene_activated(scene_id: String) -> void:
	if db.has_scene(scene_id):
		_open_scene(scene_id)
	else:
		_select_node(scene_id, true)
		_status.text = "开始/结束节点只作为流程标记，不能进入工作区"


## 统一的“进入工作区”入口，短时间去重，防止双击被多个信号重复触发。
func _open_scene(scene_id: String) -> void:
	if scene_id.is_empty() or not db.has_scene(scene_id):
		return
	# 直接运行 SceneEditor.tscn 时没有 Router 接收信号，页面永远进不去。
	# 这里给出明确提示，避免误以为双击失效。
	if open_scene_requested.get_connections().is_empty():
		LOG.write("open_scene without router listener: " + scene_id)
		_status.text = "当前是独立 SceneEditor；请运行 MainEditor.tscn 才能进入工作区"
		_show_standalone_hint()
		return
	var now := Time.get_ticks_msec()
	if _last_open_ms > 0 and now - _last_open_ms < 250:
		return
	_last_open_ms = now
	LOG.write("open_scene: " + scene_id)
	_select_scene(scene_id, true)
	_status.text = "进入场景：%s" % scene_id
	open_scene_requested.emit(scene_id)


func _check_standalone() -> void:
	if not is_inside_tree():
		return
	if open_scene_requested.get_connections().is_empty():
		LOG.write("standalone SceneEditor detected")
		_show_standalone_hint()


func _show_standalone_hint() -> void:
	if _standalone_label != null:
		_standalone_label.visible = true
	if _standalone_button != null:
		_standalone_button.visible = true


func _on_launch_full_editor() -> void:
	get_tree().change_scene_to_file(MAIN_EDITOR_SCENE)


func _on_open_selected() -> void:
	if _selected_id.is_empty():
		_status.text = "先在列表或画布中选中一个场景"
		return
	if not db.has_scene(_selected_id):
		_status.text = "开始/结束节点只作为流程标记，不能进入工作区"
		return
	_open_scene(_selected_id)


# ---------- 转场 ----------

func _on_transition_created(from_id: String, to_id: String) -> void:
	if db.add_transition(from_id, to_id):
		_refresh_all()
	else:
		_status.text = "无法添加转场：自环、重复或场景不存在"


func _on_transition_deleted(from_id: String, to_id: String) -> void:
	if db.remove_transition(from_id, to_id):
		_refresh_all()


func _on_transition_add_requested(from_id: String, to_id: String) -> void:
	_on_transition_created(from_id, to_id)


func _on_transition_remove_requested(from_id: String, to_id: String) -> void:
	_on_transition_deleted(from_id, to_id)


func _on_transition_retargeted(_from_id: String, _to_id: String) -> void:
	_update_status()
	# 目标改变会影响画布连线；延迟重建，避免在 Inspector 自己的信号回调里销毁控件。
	call_deferred("_refresh_all")


func _on_node_moved(scene_id: String, pos: Vector2) -> void:
	db.set_node_position(scene_id, pos)
	_update_status()


# ---------- 场景增删 ----------

func _on_new_scene() -> void:
	var scene_id: String = db.next_scene_id("scene")
	var scene = db.add_scene(scene_id, "新场景", "", "")
	if scene.is_empty():
		return
	_selected_id = scene_id
	_refresh_all()
	_status.text = "已新建场景 %s（未保存）" % scene_id


func _on_delete_scene() -> void:
	_request_delete_scene(_selected_id)


func _on_graph_scene_delete_requested(scene_id: String) -> void:
	_request_delete_scene(scene_id)


func _request_delete_scene(scene_id: String) -> void:
	if not db.has_scene(scene_id):
		_status.text = "开始/结束节点不能删除"
		return
	var deps: Array = db.scene_dependencies(scene_id)
	if not deps.is_empty():
		var parts: PackedStringArray = []
		for dep in deps:
			parts.append(str(dep))
		_status.text = "无法删除 %s：存在 %d 条转场（%s）" % [scene_id, deps.size(), ", ".join(parts)]
		return
	_pending_delete_id = scene_id
	_delete_dialog.dialog_text = "确定删除场景 %s 吗？此操作会从 Scenes.json 中移除该场景。" % scene_id
	_delete_dialog.popup_centered()


func _confirm_delete() -> void:
	var scene_id := _pending_delete_id
	_pending_delete_id = ""
	if scene_id.is_empty():
		return
	if db.remove_scene(scene_id):
		if _selected_id == scene_id:
			_selected_id = ""
		_refresh_all()
		_status.text = "已删除场景 %s（未保存）" % scene_id


# ---------- 导入 / 保存 / 校验 ----------

func _on_import_missing() -> void:
	var added: int = db.import_missing_from_sources(DB_SCRIPT.DIALOGUE_SOURCES)
	if added > 0:
		_refresh_all()
		_status.text = "导入了 %d 个缺失场景（未保存）" % added
	else:
		_status.text = "没有发现缺失场景"


func _on_save() -> void:
	if db.save():
		_update_status()
		_status.text = "已保存: " + db.path
	else:
		_status.text = "保存失败: " + db.path


func _on_reload() -> void:
	if db != null and db.dirty:
		_reload_dialog.popup_centered()
	else:
		_load_database()


# ---------- M6 迁移 ----------

func _on_migration_check() -> void:
	if db == null:
		return
	var probe = db.copy()
	var report: Dictionary = MIGRATION.migrate(probe, DB_SCRIPT.DIALOGUE_SOURCES, "", false)
	_show_migration_report(report, false)


func _on_migration_apply() -> void:
	if db == null:
		return
	_migrate_dialog.popup_centered()


func _confirm_migration() -> void:
	if db == null:
		return
	var report: Dictionary = MIGRATION.migrate(db, DB_SCRIPT.DIALOGUE_SOURCES, MIGRATION.default_backup_root(), true)
	_refresh_all()
	_show_migration_report(report, true)


func _show_migration_report(report: Dictionary, applied: bool) -> void:
	var scene_issues: Array = report.get("scene_issues", [])
	var state_issues: Array = report.get("state_issues", [])
	var runtime_issues: Array = report.get("runtime_issues", [])
	var count := scene_issues.size() + state_issues.size() + runtime_issues.size()
	var prefix := "迁移完成" if applied else "迁移检查"
	_status.text = "%s：新增场景 %d，状态路径 %d，变量 %d，问题 %d" % [
		prefix,
		int(report.get("added_scenes", 0)),
		int(report.get("assigned_state_paths", 0)),
		int(report.get("added_variables", 0)),
		count]
	if applied:
		var backup_dir := str(report.get("backup_dir", ""))
		if not backup_dir.is_empty():
			_status.text += "；备份：" + backup_dir
		if not str(report.get("error", "")).is_empty():
			_status.text += "；错误：" + str(report.get("error"))

	_error_list.clear()
	for key in ["scene_issues", "state_issues", "runtime_issues"]:
		for item in report.get(key, []):
			var level := str(item.get("level", "warning"))
			var level_text := "错误" if level == "error" else "警告"
			var scene_id := str(item.get("scene_id", ""))
			var index := _error_list.add_item("%s | %s | %s" % [level_text, scene_id, str(item.get("message", ""))])
			_error_list.set_item_metadata(index, scene_id)


func _on_open_skill_editor() -> void:
	if _skill_editor != null and is_instance_valid(_skill_editor):
		_skill_editor.move_to_front()
		return
	_skill_editor = SKILL_EDITOR_SCRIPT.new()
	_skill_editor.name = "SkillEditor"
	add_child(_skill_editor)
	if not _skill_editor.is_inside_tree():
		_skill_editor._ready()
	_skill_editor.closed.connect(func() -> void:
		_skill_editor = null)


func _on_validate() -> void:
	_error_list.clear()
	var issues: Array = VALIDATOR_SCRIPT.validate(db)
	for item in issues:
		var level := str(item.get("level", "warning"))
		var prefix := "错误" if level == "error" else "警告"
		var scene_id := str(item.get("scene_id", ""))
		var where := scene_id if not scene_id.is_empty() else "(项目)"
		var index := _error_list.add_item("%s | %s: %s" % [prefix, where, str(item.get("message", ""))])
		_error_list.set_item_metadata(index, scene_id)
	_status.text = "校验完成：%d 个问题" % issues.size()


func _on_error_selected(index: int) -> void:
	var scene_id := str(_error_list.get_item_metadata(index))
	if scene_id.is_empty() or not db.has_scene(scene_id):
		return
	_select_scene(scene_id, true)


# ---------- Inspector ----------

func _on_inspector_changed(refresh_scene: bool) -> void:
	db.dirty = true
	if refresh_scene:
		_populate_scene_list()
		_sync_list_selection()
		_graph_view.refresh_titles()
	_update_status()


func _on_inspector_open_scene(scene_id: String) -> void:
	if db.has_scene(scene_id):
		open_scene_requested.emit(scene_id)
