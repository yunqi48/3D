extends Control

signal history_changed

## 场景交互可视化编辑页签：
## 左侧热点/函数列表，中间 GraphEdit，右侧 Inspector，底部状态表。
## 数据文件默认 Text/tutorial_home_interactions.json。

const Graph = preload("res://Sctipt/SceneInteraction/SceneInteractionGraph.gd")
const NodeScript = preload("res://addons/dialogue_graph/scene_interaction_node.gd")
const CONDITION_EDITOR := preload("res://addons/narrative_editor/Shared/ConditionEditor.gd")
const JSON_SERVICE := preload("res://addons/narrative_editor/Core/JsonService.gd")
const HISTORY := preload("res://addons/narrative_editor/Core/HistoryManager.gd")
const VALIDATOR := preload("res://addons/narrative_editor/Core/InteractionValidator.gd")
const DEFAULT_PATH := "res://Text/tutorial_home_interactions.json"

const NODE_TYPES := [
	"hotspot_event", "show_text", "get_state_text", "branch", "skill_check",
	"play_dialogue", "set_flag", "unlock_hotspot", "leave_scene", "end",
	"function_call", "literal",
]

var data: Dictionary = {}
var current_kind := ""
var current_id := ""
var current_graph = null
var current_function: Dictionary = {}
var selected_node := ""
## 工作区可以关闭默认加载，改用 SceneContext 提供的场景文件。
var auto_load_default := true
var _saved_snapshot := ""
var _history
var _applying_history := false

var _path_edit: LineEdit
var _file_bar: HBoxContainer
var _status: Label
var _hotspot_list: ItemList
var _function_list: ItemList
var _graph_edit: GraphEdit
var _inspector: VBoxContainer
var _add_type: OptionButton
var _mode_opt: OptionButton
var _legend: Label
var _card_panel: PanelContainer
var _card_title: Label
var _card_desc: Label
var _card_content: Label
var _card_states: Label
var _table_opt: OptionButton
var _rows_box: VBoxContainer


func _ready() -> void:
	_build()
	_history = HISTORY.new()
	_history.changed.connect(func() -> void: history_changed.emit())
	_saved_snapshot = _snapshot()
	_history.reset(_saved_snapshot)
	if auto_load_default:
		_load(DEFAULT_PATH)
	else:
		_status.text = "未选择交互文件"


func _build() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	var top := HBoxContainer.new()
	_file_bar = top
	root.add_child(top)
	_path_edit = LineEdit.new()
	_path_edit.text = DEFAULT_PATH
	_path_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_path_edit)
	var load_btn := Button.new()
	load_btn.text = "读取"
	load_btn.pressed.connect(func() -> void: _load(_path_edit.text.strip_edges()))
	top.add_child(load_btn)
	var save_btn := Button.new()
	save_btn.text = "保存"
	save_btn.pressed.connect(_save)
	top.add_child(save_btn)
	_add_type = OptionButton.new()
	for t in NODE_TYPES:
		_add_type.add_item(t)
	top.add_child(_add_type)
	var add_btn := Button.new()
	add_btn.text = "添加节点"
	add_btn.pressed.connect(_add_node)
	top.add_child(add_btn)
	_mode_opt = OptionButton.new()
	_mode_opt.add_item("物件")
	_mode_opt.add_item("交互图")
	_mode_opt.item_selected.connect(_on_mode_selected)
	top.add_child(_mode_opt)
	_status = Label.new()
	_status.text = "就绪"
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_status)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(split)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(200, 0)
	split.add_child(left)
	var hotspots_label := Label.new()
	hotspots_label.text = "热点"
	left.add_child(hotspots_label)
	_hotspot_list = ItemList.new()
	_hotspot_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hotspot_list.item_selected.connect(_on_hotspot_selected)
	left.add_child(_hotspot_list)
	var functions_label := Label.new()
	functions_label.text = "函数"
	left.add_child(functions_label)
	_function_list = ItemList.new()
	_function_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_function_list.item_selected.connect(_on_function_selected)
	left.add_child(_function_list)

	var center := VBoxContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(center)
	_legend = Label.new()
	_legend.text = "白色：流程线（下一步 / 是 / 否 / 成功 / 失败）    蓝色：数据线（可在 Inspector 直接填）"
	_legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_legend.add_theme_color_override("font_color", Color("9a948a"))
	center.add_child(_legend)
	_graph_edit = GraphEdit.new()
	_graph_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_graph_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_graph_edit.connection_request.connect(_on_connection_request)
	_graph_edit.disconnection_request.connect(_on_disconnection_request)
	_graph_edit.node_selected.connect(_on_node_selected)
	_graph_edit.delete_nodes_request.connect(_on_delete_nodes)
	center.add_child(_graph_edit)

	_card_panel = PanelContainer.new()
	_card_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_panel.hide()
	center.add_child(_card_panel)
	var card_margin := MarginContainer.new()
	card_margin.add_theme_constant_override("margin_left", 18)
	card_margin.add_theme_constant_override("margin_top", 16)
	card_margin.add_theme_constant_override("margin_right", 18)
	card_margin.add_theme_constant_override("margin_bottom", 16)
	_card_panel.add_child(card_margin)
	var card_box := VBoxContainer.new()
	card_margin.add_child(card_box)
	_card_title = Label.new()
	_card_title.add_theme_font_size_override("font_size", 28)
	card_box.add_child(_card_title)
	_card_desc = Label.new()
	_card_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_desc.add_theme_color_override("font_color", Color("b8b2a8"))
	card_box.add_child(_card_desc)
	_card_content = Label.new()
	_card_content.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card_box.add_child(_card_content)
	_card_states = Label.new()
	_card_states.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_states.add_theme_color_override("font_color", Color("9a948a"))
	card_box.add_child(_card_states)

	var right_scroll := ScrollContainer.new()
	right_scroll.custom_minimum_size = Vector2(280, 0)
	split.add_child(right_scroll)
	_inspector = VBoxContainer.new()
	_inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.add_child(_inspector)

	var bottom := PanelContainer.new()
	bottom.custom_minimum_size = Vector2(0, 220)
	root.add_child(bottom)
	var bottom_margin := MarginContainer.new()
	bottom_margin.add_theme_constant_override("margin_left", 8)
	bottom_margin.add_theme_constant_override("margin_top", 6)
	bottom_margin.add_theme_constant_override("margin_right", 8)
	bottom_margin.add_theme_constant_override("margin_bottom", 6)
	bottom.add_child(bottom_margin)
	var bottom_box := VBoxContainer.new()
	bottom_margin.add_child(bottom_box)

	var table_bar := HBoxContainer.new()
	bottom_box.add_child(table_bar)
	var table_label := Label.new()
	table_label.text = "状态表"
	table_bar.add_child(table_label)
	_table_opt = OptionButton.new()
	_table_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_table_opt.item_selected.connect(func(_i: int) -> void: _show_table())
	table_bar.add_child(_table_opt)
	var add_table := Button.new()
	add_table.text = "新增表"
	add_table.pressed.connect(_add_table)
	table_bar.add_child(add_table)
	var add_row := Button.new()
	add_row.text = "新增行"
	add_row.pressed.connect(_add_row)
	table_bar.add_child(add_row)

	var rows_scroll := ScrollContainer.new()
	rows_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bottom_box.add_child(rows_scroll)
	_rows_box = VBoxContainer.new()
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows_scroll.add_child(_rows_box)


# ---------- 数据 ----------

func _load(path: String) -> void:
	var raw = JSON_SERVICE.read_file(path)
	if not (raw is Dictionary):
		_open_empty()
		_status.text = "读取失败: " + path
		return
	data = raw
	_saved_snapshot = _snapshot()
	_path_edit.text = path
	if _history != null:
		_history.reset(_saved_snapshot)
	_rebuild_ui_from_data()
	_status.text = "已读取: " + path


func _rebuild_ui_from_data() -> void:
	_hotspot_list.clear()
	var hotspots: Dictionary = data.get("hotspots", {})
	var hotspot_ids: Array = hotspots.keys()
	hotspot_ids.sort()
	for id in hotspot_ids:
		_hotspot_list.add_item(str(id))
	_function_list.clear()
	var functions: Dictionary = data.get("functions", {})
	var function_ids: Array = functions.keys()
	function_ids.sort()
	for id in function_ids:
		_function_list.add_item(str(id))
	_refresh_tables()
	if _hotspot_list.item_count > 0:
		_hotspot_list.select(0)
		_on_hotspot_selected(0)
	elif _function_list.item_count > 0:
		_function_list.select(0)
		_on_function_selected(0)


func _on_hotspot_selected(index: int) -> void:
	current_kind = "hotspot"
	current_id = _hotspot_list.get_item_text(index)
	current_function = {}
	_load_graph()
	_apply_mode()


func _on_function_selected(index: int) -> void:
	current_kind = "function"
	current_id = _function_list.get_item_text(index)
	current_function = data.get("functions", {}).get(current_id, {})
	_load_graph()
	_apply_mode()


func _apply_mode() -> void:
	var object_mode := false
	if current_kind == "hotspot":
		var hs: Dictionary = data.get("hotspots", {}).get(current_id, {})
		var mode := str(hs.get("mode", ""))
		if mode.is_empty():
			mode = "object" if hs.has("states") and not hs.has("graph") else "graph"
		object_mode = mode == "object"
		_mode_opt.disabled = false
		_mode_opt.select(0 if object_mode else 1)
	else:
		_mode_opt.disabled = true
		_mode_opt.select(1)
	_legend.visible = not object_mode
	_graph_edit.visible = not object_mode
	_card_panel.visible = object_mode
	if object_mode:
		_refresh_card()
		_build_object_inspector()


func _on_mode_selected(index: int) -> void:
	if current_kind != "hotspot":
		return
	var hs: Dictionary = data.get("hotspots", {}).get(current_id, {})
	if index == 0:
		hs["mode"] = "object"
		if not (hs.get("states") is Array) or hs["states"].is_empty():
			hs["states"] = [{"default": true, "text": str(hs.get("content", ""))}]
	else:
		hs["mode"] = "graph"
		if not (hs.get("graph") is Dictionary) or hs["graph"].is_empty():
			hs["graph"] = {
				"nodes": [
					{"id": "evt", "type": "hotspot_event", "pos": [0, 0]},
					{"id": "end", "type": "end", "pos": [300, 0]},
				],
				"edges": [{"from": "evt", "from_pin": "exec", "to": "end", "to_pin": "exec"}],
			}
	data["hotspots"][current_id] = hs
	_load_graph()
	_apply_mode()
	_mark_changed()


func _refresh_card() -> void:
	var hs: Dictionary = data.get("hotspots", {}).get(current_id, {})
	_card_title.text = str(hs.get("label", current_id))
	_card_desc.text = "描述：" + str(hs.get("description", ""))
	_card_content.text = "内容：" + str(hs.get("content", ""))
	var states: Array = hs.get("states", [])
	var lines: Array = []
	for i in states.size():
		var row: Dictionary = states[i]
		lines.append("%d. %s" % [i + 1, str(row.get("text", row.get("default", "")))])
	_card_states.text = "状态：\n" + "\n".join(lines)


func _load_graph() -> void:
	for child in _graph_edit.get_children():
		if child is GraphNode:
			_graph_edit.remove_child(child)
			child.queue_free()
	_graph_edit.clear_connections()
	_inspector.get_children().map(func(c: Node) -> void: c.queue_free())
	selected_node = ""
	var graph_data := {}
	if current_kind == "hotspot":
		var hotspot: Dictionary = data.get("hotspots", {}).get(current_id, {})
		graph_data = hotspot.get("graph", {})
	else:
		graph_data = current_function.get("graph", {})
	current_graph = Graph.from_dict(graph_data)

	for node in current_graph.nodes:
		var id := str(node.get("id", ""))
		var graph_node: SceneInteractionNode = NodeScript.new()
		graph_node.name = id
		var node_function: Dictionary = current_function
		if str(node.get("type", "")) == "function_call":
			node_function = data.get("functions", {}).get(str(node.get("function", "")), {})
		graph_node.setup(current_graph, id, node_function)
		var pos = node.get("pos", [0, 0])
		if pos is Array and pos.size() == 2:
			graph_node.position_offset = Vector2(float(pos[0]), float(pos[1]))
		_graph_edit.add_child(graph_node)

	for edge in current_graph.edges:
		var from_id := str(edge.get("from", ""))
		var to_id := str(edge.get("to", ""))
		var src: SceneInteractionNode = _graph_edit.get_node_or_null(NodePath(from_id)) as SceneInteractionNode
		var dst: SceneInteractionNode = _graph_edit.get_node_or_null(NodePath(to_id)) as SceneInteractionNode
		if src == null or dst == null:
			continue
		var from_row := src.row_for_pin(str(edge.get("from_pin", "")), "out")
		var to_row := dst.row_for_pin(str(edge.get("to_pin", "")), "in")
		if from_row < 0 or to_row < 0:
			continue
		_graph_edit.connect_node(from_id, src.out_port_for_row(from_row), to_id, dst.in_port_for_row(to_row))


func _save() -> bool:
	if current_kind == "hotspot":
		var hotspot: Dictionary = data.get("hotspots", {}).get(current_id, {})
		if str(hotspot.get("mode", "")) != "object" and current_graph != null:
			for child in _graph_edit.get_children():
				if child is SceneInteractionNode:
					current_graph.set_position(child.node_id, child.position_offset)
			hotspot["graph"] = current_graph.to_dict()
			data["hotspots"][current_id] = hotspot
	elif current_kind == "function":
		if current_graph == null:
			return false
		for child in _graph_edit.get_children():
			if child is SceneInteractionNode:
				current_graph.set_position(child.node_id, child.position_offset)
		var function: Dictionary = data.get("functions", {}).get(current_id, {})
		function["graph"] = current_graph.to_dict()
		data["functions"][current_id] = function
	var target := _path_edit.text.strip_edges()
	if target.is_empty():
		_status.text = "没有可保存的交互文件"
		return false
	if JSON_SERVICE.save_file(target, data):
		_saved_snapshot = _snapshot()
		_status.text = "已保存: " + target
		return true
	_status.text = "保存失败"
	return false


## 工作区接入：加载指定场景的交互文件；空路径显示未配置状态。
func open_file(path: String) -> void:
	var target := path.strip_edges()
	if target.is_empty():
		_open_empty()
	else:
		_load(target)


func reload() -> void:
	var target := _path_edit.text.strip_edges()
	if target.is_empty():
		_open_empty()
	else:
		_load(target)


func has_unsaved_changes() -> bool:
	return _snapshot() != _saved_snapshot


func current_file_path() -> String:
	return _path_edit.text.strip_edges()


## 工作区模式下隐藏面板自带的路径/读取/保存栏，避免绕过 SceneContext 打开别的文件。
func set_file_bar_visible(visible: bool) -> void:
	if _file_bar != null:
		_file_bar.visible = visible


func _open_empty() -> void:
	data = {}
	_saved_snapshot = _snapshot()
	if _history != null:
		_history.reset(_saved_snapshot)
	_path_edit.text = ""
	current_kind = ""
	current_id = ""
	current_function = {}
	selected_node = ""
	_hotspot_list.clear()
	_function_list.clear()
	_graph_edit.clear_connections()
	for child in _graph_edit.get_children():
		if child is GraphNode:
			_graph_edit.remove_child(child)
			child.queue_free()
	_clear_inspector()
	_card_panel.hide()
	_graph_edit.visible = true
	_legend.visible = true
	_mode_opt.disabled = true
	_table_opt.clear()
	_show_table()
	_status.text = "该场景未配置交互文件"


# ---------- 历史 / 校验 ----------

func _snapshot() -> String:
	return JSON_SERVICE.stringify(data)


func _mark_changed() -> void:
	_status.text = "未保存"
	if _history != null and not _applying_history:
		_history.record(_snapshot())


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
	data = parsed
	_rebuild_ui_from_data()
	_applying_history = false
	_status.text = "未保存" if has_unsaved_changes() else "已保存"


func validate_current() -> Array:
	return VALIDATOR.validate(data)


func focus_hotspot(hotspot_id: String) -> bool:
	for i in _hotspot_list.item_count:
		if _hotspot_list.get_item_text(i) == hotspot_id:
			_hotspot_list.select(i)
			_on_hotspot_selected(i)
			return true
	return false


# ---------- 连线 ----------

func _on_connection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	var src: SceneInteractionNode = _graph_edit.get_node_or_null(NodePath(from_node)) as SceneInteractionNode
	var dst: SceneInteractionNode = _graph_edit.get_node_or_null(NodePath(to_node)) as SceneInteractionNode
	if src == null or dst == null:
		return
	var from_row := src.row_for_out_port(from_port)
	var to_row := dst.row_for_in_port(to_port)
	if from_row < 0 or to_row < 0:
		return
	var from_pin := src.pin_name_at_row(from_row)
	var to_pin := dst.pin_name_at_row(to_row)
	for c in _graph_edit.get_connection_list():
		if StringName(c.from_node) == from_node and int(c.from_port) == from_port:
			_graph_edit.disconnect_node(StringName(c.from_node), int(c.from_port), StringName(c.to_node), int(c.to_port))
		if StringName(c.to_node) == to_node and int(c.to_port) == to_port:
			_graph_edit.disconnect_node(StringName(c.from_node), int(c.from_port), StringName(c.to_node), int(c.to_port))
	current_graph.add_edge({
		"from": src.node_id, "from_pin": from_pin,
		"to": dst.node_id, "to_pin": to_pin,
	})
	_graph_edit.connect_node(from_node, from_port, to_node, to_port)
	_mark_changed()


func _on_disconnection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	var src: SceneInteractionNode = _graph_edit.get_node_or_null(NodePath(from_node)) as SceneInteractionNode
	var dst: SceneInteractionNode = _graph_edit.get_node_or_null(NodePath(to_node)) as SceneInteractionNode
	if src == null or dst == null:
		return
	var from_row := src.row_for_out_port(from_port)
	var to_row := dst.row_for_in_port(to_port)
	if from_row < 0 or to_row < 0:
		return
	current_graph.remove_edge(src.node_id, src.pin_name_at_row(from_row), dst.node_id, dst.pin_name_at_row(to_row))
	_graph_edit.disconnect_node(from_node, from_port, to_node, to_port)
	_mark_changed()


func _on_delete_nodes(nodes: Array) -> void:
	for node_name in nodes:
		var node: SceneInteractionNode = _graph_edit.get_node_or_null(NodePath(node_name)) as SceneInteractionNode
		if node != null:
			current_graph.remove_node(node.node_id)
	_load_graph()
	_mark_changed()


func _on_node_selected(node: Node) -> void:
	if node is SceneInteractionNode:
		selected_node = node.node_id
		_build_inspector()


# ---------- 添加节点 ----------

func _add_node() -> void:
	if current_graph == null:
		return
	var type := _add_type.get_item_text(_add_type.selected)
	var id := "n_%d" % (current_graph.nodes.size() + 1)
	while current_graph.has_node(id):
		id += "_"
	var node := {"id": id, "type": type, "pos": [320, 200]}
	match type:
		"show_text":
			node["table"] = ""
			node["text"] = ""
		"get_state_text":
			node["table"] = ""
		"branch":
			node["condition"] = []
		"skill_check":
			node["skill"] = "侦查"
			node["difficulty"] = "regular"
		"play_dialogue":
			node["entry"] = ""
		"set_flag":
			node["kind"] = "flag"
			node["name"] = "new_flag"
			node["op"] = "set"
			node["value"] = true
		"unlock_hotspot":
			node["hotspot"] = ""
		"function_call":
			node["function"] = ""
		"literal":
			node["value"] = ""
	current_graph.add_node(node)
	_load_graph()
	_mark_changed()


# ---------- Inspector ----------

func _clear_inspector() -> void:
	for child in _inspector.get_children():
		_inspector.remove_child(child)
		child.queue_free()


func _build_inspector() -> void:
	_clear_inspector()
	var node: Dictionary = current_graph.get_node(selected_node)
	if node.is_empty():
		return
	var title := Label.new()
	title.text = "%s  ·  %s" % [selected_node, str(node.get("type", ""))]
	_inspector.add_child(title)
	var type := str(node.get("type", ""))
	match type:
		"show_text":
			_table_field("状态表", node)
			_line_field("直接文本", str(node.get("text", "")), func(v: String) -> void: _set_field(node, "text", v))
		"get_state_text":
			_table_field("状态表", node)
		"branch":
			var cond_editor := CONDITION_EDITOR.new()
			cond_editor.setup(node.get("condition", []))
			cond_editor.changed.connect(func(conds: Array) -> void:
				node["condition"] = conds
				_mark_changed())
			_inspector.add_child(cond_editor)
		"skill_check":
			_line_field("skill", str(node.get("skill", "侦查")), func(v: String) -> void: _set_field(node, "skill", v))
			_line_field("difficulty", str(node.get("difficulty", "regular")), func(v: String) -> void: _set_field(node, "difficulty", v))
		"play_dialogue":
			_line_field("entry", str(node.get("entry", "")), func(v: String) -> void: _set_field(node, "entry", v))
		"set_flag":
			_line_field("kind", str(node.get("kind", "flag")), func(v: String) -> void: _set_field(node, "kind", v))
			_line_field("name", str(node.get("name", "")), func(v: String) -> void: _set_field(node, "name", v))
			_line_field("op", str(node.get("op", "set")), func(v: String) -> void: _set_field(node, "op", v))
			_line_field("value", str(node.get("value", true)), func(v: String) -> void: _set_field(node, "value", v))
		"unlock_hotspot":
			_line_field("hotspot", str(node.get("hotspot", "")), func(v: String) -> void: _set_field(node, "hotspot", v))
		"function_call":
			_line_field("function", str(node.get("function", "")), func(v: String) -> void: _set_field(node, "function", v))
		"literal":
			_line_field("value", str(node.get("value", "")), func(v: String) -> void: _set_field(node, "value", v))


func _build_object_inspector() -> void:
	_clear_inspector()
	var hs: Dictionary = data.get("hotspots", {}).get(current_id, {})
	var title := Label.new()
	title.text = "物件：" + str(hs.get("label", current_id))
	title.add_theme_font_size_override("font_size", 20)
	_inspector.add_child(title)

	_line_field("名称", str(hs.get("label", "")), func(v: String) -> void:
		hs["label"] = v
		_refresh_card())
	_text_field("描述（观察/悬停）", str(hs.get("description", "")), func(v: String) -> void:
		hs["description"] = v
		_refresh_card())
	_text_field("内容（点击后正文）", str(hs.get("content", "")), func(v: String) -> void:
		hs["content"] = v
		_refresh_card())

	var states: Array = hs.get("states", [])
	if not (states is Array):
		states = []
		hs["states"] = states
	var header := Label.new()
	header.text = "状态（从上到下匹配）"
	_inspector.add_child(header)

	for i in states.size():
		var row: Dictionary = states[i]
		var row_label := Label.new()
		row_label.text = "— 状态 %d —" % (i + 1)
		_inspector.add_child(row_label)
		var is_default := row.has("default")
		if is_default:
			var default_edit := LineEdit.new()
			default_edit.text = "default"
			default_edit.editable = false
			_inspector.add_child(default_edit)
		else:
			var cond_editor := CONDITION_EDITOR.new()
			cond_editor.setup(row.get("if", []))
			cond_editor.changed.connect(func(conds: Array) -> void:
				row["if"] = conds
				_mark_changed())
			_inspector.add_child(cond_editor)
		var value_text := str(row.get("default", "")) if is_default else str(row.get("text", ""))
		_text_field("文本", value_text, func(v: String) -> void:
			if is_default:
				row["default"] = v
			else:
				row["text"] = v
			_refresh_card())
		_text_field("动作 JSON", JSON.stringify(row.get("actions", [])), func(v: String) -> void:
			_set_state_actions(row, v))
		var del := Button.new()
		del.text = "删除状态"
		del.pressed.connect(func() -> void:
			states.remove_at(i)
			_build_object_inspector()
			_refresh_card()
			_mark_changed())
		_inspector.add_child(del)

	var add := Button.new()
	add.text = "＋ 状态"
	add.pressed.connect(func() -> void:
		states.append({"if": [["flag", "new_flag", "==", true]], "text": ""})
		_build_object_inspector()
		_refresh_card()
		_mark_changed())
	_inspector.add_child(add)

	var hint := Label.new()
	hint.text = "动作示例：\n[{\"type\":\"play_dialogue\",\"entry\":\"...\"}]\n[{\"type\":\"set_flag\",\"kind\":\"flag\",\"name\":\"x\",\"op\":\"set\",\"value\":true}]\n[{\"type\":\"unlock_hotspot\",\"hotspot\":\"drawer\"}]\n[{\"type\":\"leave_scene\"}]"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", Color("9a948a"))
	_inspector.add_child(hint)


func _set_state_if(row: Dictionary, text: String) -> void:
	if text.strip_edges() == "default":
		var current := str(row.get("text", ""))
		row.clear()
		row["default"] = current
		_build_object_inspector()
		_refresh_card()
		return
	var parsed = JSON.parse_string(text)
	if parsed is Array:
		row["if"] = parsed
		_mark_changed()
	else:
		_status.text = "条件必须是 JSON 数组"


func _set_state_actions(row: Dictionary, text: String) -> void:
	var parsed = JSON.parse_string(text)
	if parsed is Array:
		row["actions"] = parsed
		_mark_changed()
	else:
		_status.text = "动作必须是 JSON 数组"


func _table_field(label_text: String, node: Dictionary) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size = Vector2(110, 0)
	row.add_child(label)
	var opt := OptionButton.new()
	opt.add_item("（直接文本）", 0)
	var tables: Dictionary = data.get("state_tables", {})
	var ids: Array = tables.keys()
	ids.sort()
	var current := str(node.get("table", ""))
	var selected := 0
	for i in ids.size():
		opt.add_item(str(ids[i]), i + 1)
		if str(ids[i]) == current:
			selected = i + 1
	opt.select(selected)
	opt.item_selected.connect(func(idx: int) -> void:
		node["table"] = "" if idx == 0 else opt.get_item_text(idx)
		_mark_changed())
	row.add_child(opt)
	_inspector.add_child(row)


func _line_field(label_text: String, value: String, on_change: Callable) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size = Vector2(110, 0)
	row.add_child(label)
	var edit := LineEdit.new()
	edit.text = value
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.text_changed.connect(func(t: String) -> void:
		on_change.call(t)
		_mark_changed())
	row.add_child(edit)
	_inspector.add_child(row)


func _text_field(label_text: String, value: String, on_change: Callable) -> void:
	var label := Label.new()
	label.text = label_text
	_inspector.add_child(label)
	var edit := TextEdit.new()
	edit.text = value
	edit.custom_minimum_size = Vector2(0, 90)
	edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	edit.text_changed.connect(func() -> void:
		on_change.call(edit.text)
		_mark_changed())
	_inspector.add_child(edit)


func _set_field(node: Dictionary, key: String, value) -> void:
	node[key] = value


func _set_condition(node: Dictionary, text: String) -> void:
	var parsed = JSON.parse_string(text)
	if parsed is Array:
		node["condition"] = parsed
	else:
		_status.text = "condition 必须是 JSON 数组"


# ---------- 状态表 ----------

func _refresh_tables() -> void:
	_table_opt.clear()
	var tables: Dictionary = data.get("state_tables", {})
	var ids: Array = tables.keys()
	ids.sort()
	for id in ids:
		_table_opt.add_item(str(id))
	if _table_opt.item_count > 0:
		_table_opt.select(0)
	_show_table()


func _current_table() -> Array:
	var tables: Dictionary = data.get("state_tables", {})
	var id := _table_opt.get_item_text(_table_opt.selected) if _table_opt.item_count > 0 else ""
	return tables.get(id, [])


func _show_table() -> void:
	for child in _rows_box.get_children():
		_rows_box.remove_child(child)
		child.queue_free()
	if _table_opt.item_count == 0:
		return
	var rows := _current_table()
	for i in rows.size():
		var row: Dictionary = rows[i]
		var line := HBoxContainer.new()
		_rows_box.add_child(line)
		var cond_btn := Button.new()
		cond_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if row.has("default"):
			cond_btn.text = "default"
			cond_btn.disabled = true
		else:
			cond_btn.text = _cond_summary(row)
			cond_btn.pressed.connect(func() -> void: _edit_table_condition(row, cond_btn))
		line.add_child(cond_btn)
		var text := LineEdit.new()
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.text = str(row.get("text", row.get("default", "")))
		text.text_changed.connect(func(t: String) -> void:
			if row.has("default"):
				row["default"] = t
			else:
				row["text"] = t
			_mark_changed())
		line.add_child(text)
		var del := Button.new()
		del.text = "×"
		del.pressed.connect(func() -> void:
			rows.remove_at(i)
			_show_table()
			_mark_changed())
		line.add_child(del)


func _cond_summary(row: Dictionary) -> String:
	var conds = row.get("if", [])
	if not (conds is Array) or conds.is_empty():
		return "（总是）"
	var first: Array = conds[0]
	var text := "%s %s %s %s" % [str(first[0]), str(first[1]), str(first[2]), str(first[3])]
	if conds.size() > 1:
		text += " +%d" % (conds.size() - 1)
	return text


func _edit_table_condition(row: Dictionary, button: Button) -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "编辑条件"
	dialog.min_size = Vector2i(700, 360)
	add_child(dialog)
	var editor := CONDITION_EDITOR.new()
	editor.setup(row.get("if", []))
	editor.changed.connect(func(conds: Array) -> void:
		row["if"] = conds
		button.text = _cond_summary(row)
		_mark_changed())
	dialog.add_child(editor)
	dialog.confirmed.connect(func() -> void:
		dialog.queue_free())
	dialog.popup_centered(Vector2i(700, 360))


func _add_row() -> void:
	if _table_opt.item_count == 0:
		return
	var id := _table_opt.get_item_text(_table_opt.selected)
	var tables: Dictionary = data.get("state_tables", {})
	var rows: Array = tables.get(id, [])
	rows.append({"if": [["flag", "new_flag", "==", true]], "text": ""})
	tables[id] = rows
	data["state_tables"] = tables
	_show_table()
	_mark_changed()


func _add_table() -> void:
	var tables: Dictionary = data.get("state_tables", {})
	var name := "new_table"
	var i := 2
	while tables.has(name):
		name = "new_table_%d" % i
		i += 1
	tables[name] = [{"default": ""}]
	data["state_tables"] = tables
	_refresh_tables()
	_mark_changed()
