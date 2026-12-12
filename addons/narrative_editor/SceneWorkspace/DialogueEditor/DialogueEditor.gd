class_name NarrativeDialogueEditor
extends "res://addons/dialogue_graph/dialogue_editor.gd"

## 工作区内的对话编辑器：复用旧编辑器的画布、Inspector、校验、自动布局和撤销逻辑，
## 去掉文件管理/场景交互页签，由 SceneContext 提供当前场景的对话文件。

var scene_id_hint := ""


func _ready() -> void:
	# 不调用父类 _ready：父类会创建 TabContainer 并自动加载 Text.json。
	# @onready 在手动 _ready 的 headless 场景下不保证执行，这里显式绑定节点。
	graph_edit = get_node("%GraphEdit") as GraphEdit
	inspector = get_node("%Inspector") as VBoxContainer
	error_list = get_node("%ErrorList") as ItemList
	status = get_node("%Status") as Label

	CharacterDB.reload_from_disk()
	graph = DialogueGraph.empty()
	graph_edit.minimap_enabled = MINIMAP
	graph_edit.connection_request.connect(_on_connection_request)
	graph_edit.disconnection_request.connect(_on_disconnection_request)
	graph_edit.delete_nodes_request.connect(_on_delete_nodes_request)
	graph_edit.end_node_move.connect(_on_end_node_move)
	graph_edit.node_selected.connect(_on_node_selected)
	graph_edit.popup_request.connect(_on_popup_request)
	graph_edit.begin_node_move.connect(_begin_edit)
	error_list.item_selected.connect(_on_error_selected)

	_undo_button = get_node("%UndoButton") as Button
	_redo_button = get_node("%RedoButton") as Button
	_undo_button.pressed.connect(_on_undo)
	_redo_button.pressed.connect(_on_redo)
	undo_redo.version_changed.connect(_refresh_undo_buttons)
	if undo_redo.has_method("set_max_steps"):
		undo_redo.set_max_steps(MAX_UNDO_STEPS)

	(get_node("%ValidateButton") as Button).pressed.connect(_on_validate)
	(get_node("%AutoLayoutButton") as Button).pressed.connect(_on_auto_layout)
	(get_node("%CharactersButton") as Button).pressed.connect(_on_reload_characters)
	(get_node("%SearchEdit") as LineEdit).text_submitted.connect(_on_search_submitted)

	_text_undo_timer = Timer.new()
	_text_undo_timer.one_shot = true
	_text_undo_timer.wait_time = 0.7
	_text_undo_timer.timeout.connect(func() -> void: _commit_edit("编辑台词"))
	add_child(_text_undo_timer)

	_clear_for_empty_scene("未选择场景对话文件")


func open_scene_file(path: String, scene_id: String) -> void:
	scene_id_hint = scene_id
	var target := path.strip_edges()
	if target.is_empty():
		_clear_for_empty_scene("该场景未配置对话文件")
		return
	if not FileAccess.file_exists(target):
		_clear_for_empty_scene("对话文件不存在: " + target)
		return
	var probe = DialogueJson.read_file(target)
	if not (probe is Array):
		_clear_for_empty_scene("对话文件读取失败: " + target)
		return
	load_file(target)


func has_unsaved_changes() -> bool:
	return dirty


func save_file() -> bool:
	if current_path.is_empty():
		status.text = "没有可保存的对话文件"
		return false
	return _write_to(current_path)


func reload_file() -> void:
	if current_path.is_empty():
		return
	load_file(current_path)


func current_file_path() -> String:
	return current_path


func validate_current() -> Array:
	if graph == null:
		return []
	return DialogueValidator.validate(graph)


func focus_node_index(node_index: int) -> bool:
	if node_index < 0:
		return false
	return _focus_node(node_index)


func can_undo() -> bool:
	return undo_redo.has_undo()


func can_redo() -> bool:
	return undo_redo.has_redo()


func undo() -> void:
	_on_undo()
	_refresh_undo_buttons()


func redo() -> void:
	_on_redo()
	_refresh_undo_buttons()


func _clear_for_empty_scene(message: String) -> void:
	graph = DialogueGraph.empty()
	current_path = ""
	_selected_node_index = -1
	undo_redo.clear_history()
	_edit_in_progress = false
	if _text_undo_timer != null:
		_text_undo_timer.stop()
	_saved_snapshot = _snapshot()
	dirty = false
	_refresh_undo_buttons()
	_rebuild()
	status.text = message


## 父类新建节点默认取第一个节点的 Scene；工作区里优先用当前场景 ID。
func _create_node_at(local_pos: Vector2) -> void:
	if current_path.is_empty():
		status.text = "该场景未配置对话文件，无法新建节点"
		return
	var graph_pos: Vector2 = (local_pos + graph_edit.scroll_offset) / graph_edit.zoom
	var scene_name := scene_id_hint
	if scene_name.is_empty() and graph.nodes.size() > 0:
		scene_name = str(graph.nodes[0].get("Scene", "Bunker"))
	if scene_name.is_empty():
		scene_name = "Bunker"
	var seq := graph.nodes.size() + 1
	var new_name := ""
	while true:
		new_name = "%s.%03d" % [scene_name, seq]
		if graph.index_of(new_name) == -1:
			break
		seq += 1
	_begin_edit()
	graph.create_node(new_name, scene_name, graph_pos)
	_rebuild()
	_restore_selection(new_name)
	_commit_edit("新建节点")


func _input(event: InputEvent) -> void:
	# 标签页隐藏时不要抢 Ctrl+Z / Ctrl+Y，避免在物品/状态页误撤销对话。
	if not visible:
		return
	super._input(event)


func _process(delta: float) -> void:
	# 保留父类的框选边缘平移，但不读取父类的文件对话框。
	if not _box_selecting_view or not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return
	var local := graph_edit.get_local_mouse_position()
	var sz := graph_edit.size
	if local.x < 0.0 or local.y < 0.0 or local.x > sz.x or local.y > sz.y:
		return
	var dir := Vector2.ZERO
	if local.x < EDGE_MARGIN:
		dir.x = -1.0
	elif local.x > sz.x - EDGE_MARGIN:
		dir.x = 1.0
	if local.y < EDGE_MARGIN:
		dir.y = -1.0
	elif local.y > sz.y - EDGE_MARGIN:
		dir.y = 1.0
	if dir == Vector2.ZERO:
		return
	var offset := graph_edit.scroll_offset
	if dir.x != 0.0:
		offset.x += dir.x * EDGE_PAN_SPEED * delta
	if dir.y != 0.0:
		offset.y += dir.y * EDGE_PAN_SPEED * delta
	graph_edit.scroll_offset = offset


func _notification(_what: int) -> void:
	# 工作区内的对话编辑器不负责整个工具的退出确认。
	pass
