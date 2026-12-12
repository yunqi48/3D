extends Control

signal history_changed

## 场景交互可视化编辑页签：
## 左侧热点/函数列表，中间 GraphEdit，右侧 Inspector，底部状态表。
## 数据文件默认 Text/tutorial_home_interactions.json。

const Graph = preload("res://Sctipt/SceneInteraction/SceneInteractionGraph.gd")
const NodeScript = preload("res://addons/dialogue_graph/scene_interaction_node.gd")
const CONDITION_EDITOR := preload("res://addons/narrative_editor/Shared/ConditionEditor.gd")
const STATE_SELECTOR := preload("res://addons/narrative_editor/Shared/StateSelector.gd")
const JSON_SERVICE := preload("res://addons/narrative_editor/Core/JsonService.gd")
const HISTORY := preload("res://addons/narrative_editor/Core/HistoryManager.gd")
const VALIDATOR := preload("res://addons/narrative_editor/Core/InteractionValidator.gd")
const COC_DATA := preload("res://Sctipt/CoC/CoCData.gd")
const DEFAULT_PATH := "res://Text/tutorial_home_interactions.json"
const SKILL_CHECK_DIFFICULTIES := [["regular", "常规"], ["hard", "困难"], ["extreme", "极难"]]
const SET_FLAG_KINDS := ["bool", "num", "str"]
## 旧数据的 "flag" 仍按 bool 处理。
const SET_FLAG_OPS := {
	"bool": ["set", "toggle"],
	"flag": ["set", "toggle"],
	"num": ["set", "add"],
	"str": ["set"],
}
## 技能检定成功/失败分支里可追加的动作类型（与运行时 InteractionRunner 对齐）。
const BRANCH_ACTION_TYPES := [
	"set_flag", "show_text", "play_dialogue", "unlock_hotspot", "change_transition", "leave_scene", "skill_check",
]
## 防止嵌套 skill_check 无限展开；超过层级时提示改用动作 JSON。
const MAX_BRANCH_ACTION_DEPTH := 3

const NODE_TYPES := [
	"hotspot_event", "show_text", "get_state_text", "branch", "skill_check",
	"play_dialogue", "set_flag", "unlock_hotspot", "change_transition", "leave_scene", "end",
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
var _state_variables: Array = []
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


func _runtime_text_note(hs: Dictionary) -> String:
	var fallback := str(hs.get("content", hs.get("description", "")))
	if fallback.strip_edges().is_empty():
		fallback = "（空）"
	return "运行时点击：先显示「内容」：%s；再显示命中的状态文本（相同则不重复），最后执行状态动作。" % fallback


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


## 由 SceneWorkspace 注入当前场景可用的变量定义。
func set_state_variables(list: Array) -> void:
	_state_variables = list.duplicate(true)
	if current_kind == "hotspot":
		var hs: Dictionary = data.get("hotspots", {}).get(current_id, {})
		if str(hs.get("mode", "")) == "object":
			_build_object_inspector()


## 工作区接入：加载指定场景的交互文件；空路径显示未配置状态。
func open_file(path: String) -> void:
	var target := path.strip_edges()
	if target.is_empty():
		_open_empty()
	else:
		_load(target)


## 工作区统一保存入口，与对话/状态编辑器保持一致。
func save_file() -> bool:
	return _save()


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
			node["kind"] = "bool"
			node["name"] = "new_bool"
			node["op"] = "set"
			node["value"] = true
		"unlock_hotspot":
			node["hotspot"] = ""
		"change_transition":
			node["transition_id"] = _default_transition_id()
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
			cond_editor.setup(node.get("condition", []), [], _state_variables)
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
			var kind := _normalize_kind(str(node.get("kind", "bool")))
			var kind_row := HBoxContainer.new()
			_inspector.add_child(kind_row)
			var kind_label := Label.new()
			kind_label.text = "类型"
			kind_label.custom_minimum_size = Vector2(110, 0)
			kind_row.add_child(kind_label)
			var kind_opt := OptionButton.new()
			kind_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			for k in SET_FLAG_KINDS:
				kind_opt.add_item(k)
			kind_opt.select(maxi(0, SET_FLAG_KINDS.find(kind)))
			kind_opt.item_selected.connect(func(idx: int) -> void:
				node["kind"] = SET_FLAG_KINDS[idx]
				_mark_changed()
				_build_inspector())
			kind_row.add_child(kind_opt)
			var selector = STATE_SELECTOR.new()
			selector.set_variables(_state_variables, str(node.get("name", "")))
			selector.variable_selected.connect(func(var_name: String, var_type: String) -> void:
				node["name"] = var_name
				if SET_FLAG_KINDS.has(var_type):
					node["kind"] = var_type
				_mark_changed()
				_build_inspector())
			_inspector.add_child(selector)
			_line_field("op", str(node.get("op", "set")), func(v: String) -> void: _set_field(node, "op", v))
			_line_field("value", str(node.get("value", true)), func(v: String) -> void: _set_field(node, "value", v))
		"change_transition":
			var tr_options := _transition_options()
			var tr_opt := OptionButton.new()
			if tr_options.is_empty():
				tr_opt.add_item("（Scenes.json 无转场）")
				tr_opt.disabled = true
			else:
				for item in tr_options:
					tr_opt.add_item("%s → %s (%s)" % [item["id"], item["to"], item["type"]])
				var current_tr := str(node.get("transition_id", ""))
				for j in tr_options.size():
					if str(tr_options[j]["id"]) == current_tr:
						tr_opt.select(j)
						break
				tr_opt.item_selected.connect(func(idx: int) -> void:
					node["transition_id"] = str(tr_options[idx]["id"])
					_mark_changed())
			_inspector.add_child(tr_opt)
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
	var runtime_note := Label.new()
	runtime_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	runtime_note.add_theme_color_override("font_color", Color("9a948a"))
	_text_field("内容（点击后正文）", str(hs.get("content", "")), func(v: String) -> void:
		hs["content"] = v
		runtime_note.text = _runtime_text_note(hs)
		_refresh_card())
	runtime_note.text = _runtime_text_note(hs)
	_inspector.add_child(runtime_note)

	# 技能解锁：与运行时 tutorial_home.gd 的 requires_skill / initially_hidden / unlocked_text 对应。
	_line_field("需要技能", str(hs.get("requires_skill", "")), func(v: String) -> void:
		var skill := v.strip_edges()
		if skill.is_empty():
			hs.erase("requires_skill")
		else:
			hs["requires_skill"] = skill
		_refresh_card())
	var hidden_row := HBoxContainer.new()
	var hidden_label := Label.new()
	hidden_label.text = "技能成功前隐藏"
	hidden_label.custom_minimum_size = Vector2(110, 0)
	hidden_label.tooltip_text = "勾选后，玩家通过主动检定（需要技能）成功前不显示该物件。"
	hidden_row.add_child(hidden_label)
	var hidden_check := CheckBox.new()
	hidden_check.button_pressed = bool(hs.get("initially_hidden", false))
	hidden_check.toggled.connect(func(on: bool) -> void:
		hs["initially_hidden"] = on
		_mark_changed())
	hidden_row.add_child(hidden_check)
	_inspector.add_child(hidden_row)
	_line_field("解锁后按钮文字", str(hs.get("unlocked_text", "")), func(v: String) -> void:
		hs["unlocked_text"] = v
		_refresh_card())

	# 主动检定成功动作：玩家主动使用「需要技能」成功时执行。
	var skill_success: Array = hs.get("skill_success_actions", [])
	if not (skill_success is Array):
		skill_success = []
		hs["skill_success_actions"] = skill_success
	var success_header := Label.new()
	success_header.text = "主动检定成功动作"
	success_header.add_theme_color_override("font_color", Color("8fd8a8"))
	_inspector.add_child(success_header)
	var success_hint := Label.new()
	success_hint.text = "玩家主动使用「需要技能」成功时执行；如果还没点击过物件，会等首次点击、显示描述后再执行。"
	success_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	success_hint.add_theme_color_override("font_color", Color("9a948a"))
	_inspector.add_child(success_hint)
	var on_success_change := func() -> void:
		_mark_changed()
	var on_success_rebuild := func() -> void:
		_mark_changed()
		_build_object_inspector()
	_build_branch_action_list(_inspector, skill_success, on_success_change, on_success_rebuild, 1, "检定成功",
		["show_text", "set_flag", "play_dialogue", "unlock_hotspot", "change_transition", "leave_scene"])

	var states: Array = hs.get("states", [])
	if not (states is Array):
		states = []
		hs["states"] = states
	var header := Label.new()
	header.text = "物件状态（点击物件时从上到下匹配；底部状态表仅供交互图节点使用）"
	_inspector.add_child(header)

	for i in states.size():
		var row: Dictionary = states[i]
		# 每个状态包进独立面板，删除时整块移除，避免看起来只删掉了标题行。
		var block := PanelContainer.new()
		var style := StyleBoxFlat.new()
		style.bg_color = Color("26292d")
		style.border_color = Color("3d4249")
		style.set_border_width_all(1)
		style.content_margin_left = 8
		style.content_margin_right = 8
		style.content_margin_top = 6
		style.content_margin_bottom = 6
		block.add_theme_stylebox_override("panel", style)
		_inspector.add_child(block)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 4)
		block.add_child(box)

		var head := HBoxContainer.new()
		box.add_child(head)
		var row_label := Label.new()
		row_label.text = "— 状态 %d —" % (i + 1)
		row_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(row_label)
		var del := Button.new()
		del.text = "删除状态"
		del.tooltip_text = "删除整个状态：条件、文本、动作和技能检定一起移除。"
		del.pressed.connect(func() -> void:
			states.remove_at(i)
			_build_object_inspector()
			_refresh_card()
			_mark_changed())
		head.add_child(del)

		var is_default := row.has("default")
		if is_default:
			var default_edit := LineEdit.new()
			default_edit.text = "default"
			default_edit.editable = false
			box.add_child(default_edit)
		else:
			var cond_editor := CONDITION_EDITOR.new()
			cond_editor.setup(row.get("if", []), [], _state_variables)
			cond_editor.changed.connect(func(conds: Array) -> void:
				row["if"] = conds
				_mark_changed())
			box.add_child(cond_editor)
		var value_text := str(row.get("default", "")) if is_default else str(row.get("text", ""))
		var on_text := func(v: String) -> void:
			if is_default:
				row["default"] = v
			else:
				row["text"] = v
			_refresh_card()
		_text_field("文本", value_text, on_text, box)
		var on_actions := func(v: String) -> void:
			_set_state_actions(row, v)
		var actions_edit := _text_field("动作 JSON", JSON.stringify(row.get("actions", [])), on_actions, box)
		_build_skill_check_editors(row, actions_edit, box)
		_build_set_flag_editors(row, actions_edit, box)
		_build_change_transition_editors(row, actions_edit, box)
		var add_set := Button.new()
		add_set.text = "＋ 追加状态修改动作"
		add_set.tooltip_text = "向该状态的动作列表追加一次变量修改，然后用下方的类型/变量/操作/值设置。"
		add_set.pressed.connect(func() -> void:
			var actions: Array = row.get("actions", [])
			if not (actions is Array):
				actions = []
			actions.append({
				"type": "set_flag",
				"kind": "bool",
				"name": "",
				"op": "set",
				"value": false,
			})
			row["actions"] = actions
			_build_object_inspector()
			_refresh_card()
			_mark_changed())
		box.add_child(add_set)
		var add_check := Button.new()
		add_check.text = "＋ 追加技能检定动作"
		add_check.tooltip_text = "向该状态的动作列表追加一次技能检定，然后用下方的技能下拉选择具体技能。"
		add_check.pressed.connect(func() -> void:
			var actions: Array = row.get("actions", [])
			if not (actions is Array):
				actions = []
			actions.append({
				"type": "skill_check",
				"skill": "侦查",
				"difficulty": "regular",
				"success": [],
				"failure": [],
			})
			row["actions"] = actions
			_build_object_inspector()
			_refresh_card()
			_mark_changed())
		box.add_child(add_check)
		var add_transition := Button.new()
		add_transition.text = "＋ 追加场景切换动作"
		add_transition.tooltip_text = "向该状态的动作列表追加一次场景跳转；转场在 Scenes.json 里配置。"
		add_transition.pressed.connect(func() -> void:
			var actions: Array = row.get("actions", [])
			if not (actions is Array):
				actions = []
			actions.append({
				"type": "change_transition",
				"transition_id": _default_transition_id(),
			})
			row["actions"] = actions
			_build_object_inspector()
			_refresh_card()
			_mark_changed())
		box.add_child(add_transition)

	var add := Button.new()
	add.text = "＋ 状态"
	add.pressed.connect(func() -> void:
		states.append({"if": [["bool", "new_bool", "==", true]], "text": ""})
		_build_object_inspector()
		_refresh_card()
		_mark_changed())
	_inspector.add_child(add)

	var hint := Label.new()
	hint.text = "动作示例：\n[{\"type\":\"play_dialogue\",\"entry\":\"...\"}]\n[{\"type\":\"set_flag\",\"kind\":\"bool\",\"name\":\"x\",\"op\":\"set\",\"value\":true}]\n[{\"type\":\"unlock_hotspot\",\"hotspot\":\"drawer\"}]\n[{\"type\":\"skill_check\",\"skill\":\"侦查\",\"difficulty\":\"regular\",\"success\":[...],\"failure\":[...]}]\n[{\"type\":\"change_transition\",\"transition_id\":\"leave_home\"}]\n[{\"type\":\"leave_scene\"}]\n\n技能检定的「成功时动作 / 失败时动作」可直接在下方选择类型并追加，不需要手写分支 JSON。\n变量只能从「状态」标签页定义的状态表里选择；旧数据里的 flag 会自动按 bool 显示。"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", Color("9a948a"))
	_inspector.add_child(hint)


## 为状态动作里的每个 skill_check 生成技能/难度下拉，避免手写 JSON。
func _build_skill_check_editors(row: Dictionary, actions_edit: TextEdit, parent: Control = null) -> void:
	var host: Control = parent if parent != null else _inspector
	var actions = row.get("actions", [])
	if not (actions is Array):
		return
	for i in actions.size():
		var action = actions[i]
		if not (action is Dictionary) or str(action.get("type", "")) != "skill_check":
			continue
		_build_skill_check_editor(row, i, action, actions_edit, host)


func _build_skill_check_editor(row: Dictionary, index: int, action: Dictionary, actions_edit: TextEdit, host: Control) -> void:
	var box := VBoxContainer.new()
	host.add_child(box)
	var title := Label.new()
	title.text = "技能检定（动作 %d）" % (index + 1)
	title.add_theme_color_override("font_color", Color("d9c27a"))
	box.add_child(title)

	var skill_row := HBoxContainer.new()
	box.add_child(skill_row)
	var skill_label := Label.new()
	skill_label.text = "技能"
	skill_label.custom_minimum_size = Vector2(110, 0)
	skill_row.add_child(skill_label)
	var skill_opt := OptionButton.new()
	skill_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var skills := _skill_options()
	var current_skill := str(action.get("skill", "侦查"))
	var skill_index := skills.find(current_skill)
	if skill_index < 0:
		skills.append(current_skill)
		skill_index = skills.size() - 1
	for skill in skills:
		skill_opt.add_item(str(skill))
	skill_opt.select(maxi(skill_index, 0))
	skill_opt.item_selected.connect(func(idx: int) -> void:
		_update_skill_check(row, index, "skill", skill_opt.get_item_text(idx), actions_edit))
	skill_row.add_child(skill_opt)

	var diff_row := HBoxContainer.new()
	box.add_child(diff_row)
	var diff_label := Label.new()
	diff_label.text = "难度"
	diff_label.custom_minimum_size = Vector2(110, 0)
	diff_row.add_child(diff_label)
	var diff_opt := OptionButton.new()
	diff_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var current_diff := str(action.get("difficulty", "regular"))
	var diff_index := 0
	for di in SKILL_CHECK_DIFFICULTIES.size():
		diff_opt.add_item(SKILL_CHECK_DIFFICULTIES[di][1], di)
		if SKILL_CHECK_DIFFICULTIES[di][0] == current_diff:
			diff_index = di
	diff_opt.select(diff_index)
	diff_opt.item_selected.connect(func(idx: int) -> void:
		_update_skill_check(row, index, "difficulty", SKILL_CHECK_DIFFICULTIES[idx][0], actions_edit))
	diff_row.add_child(diff_opt)

	var success_actions = action.get("success", [])
	if not (success_actions is Array):
		success_actions = []
		action["success"] = success_actions
	var failure_actions = action.get("failure", [])
	if not (failure_actions is Array):
		failure_actions = []
		action["failure"] = failure_actions

	var on_branch_change := func() -> void:
		_sync_actions_text(row.get("actions", []), actions_edit)
		_mark_changed()
	var on_branch_rebuild := func() -> void:
		_sync_actions_text(row.get("actions", []), actions_edit)
		_mark_changed()
		_build_object_inspector()

	var success_title := Label.new()
	success_title.text = "成功时动作"
	success_title.add_theme_color_override("font_color", Color("8fd8a8"))
	box.add_child(success_title)
	_build_branch_action_list(box, success_actions, on_branch_change, on_branch_rebuild, 1, "成功时")

	var failure_title := Label.new()
	failure_title.text = "失败时动作"
	failure_title.add_theme_color_override("font_color", Color("d89a8f"))
	box.add_child(failure_title)
	_build_branch_action_list(box, failure_actions, on_branch_change, on_branch_rebuild, 1, "失败时")

	var hint := Label.new()
	hint.text = "成功 / 失败动作留空时，检定结束后只继续执行状态里剩下的动作。"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", Color("9a948a"))
	box.add_child(hint)

	var del := Button.new()
	del.text = "删除此技能检定"
	del.pressed.connect(func() -> void:
		var actions = row.get("actions", [])
		if actions is Array and index < actions.size() and actions[index] is Dictionary and str(actions[index].get("type", "")) == "skill_check":
			actions.remove_at(index)
			_sync_actions_text(actions, actions_edit)
			_mark_changed()
		_build_object_inspector())
	box.add_child(del)


## 下拉框修改：优先改当前数组里的同一位置，手动改过 JSON 时重建 Inspector 重新同步。
func _update_skill_check(row: Dictionary, index: int, key: String, value, actions_edit: TextEdit) -> void:
	var actions = row.get("actions", [])
	if actions is Array and index < actions.size():
		var target = actions[index]
		if target is Dictionary and str(target.get("type", "")) == "skill_check":
			target[key] = value
			_sync_actions_text(actions, actions_edit)
			_mark_changed()
			return
	# 手动改过 JSON 后位置可能变化：重建 UI 重新同步，避免覆盖手动修改。
	_build_object_inspector()


# ---------- 技能检定分支的结构化动作编辑 ----------

## 渲染一个动作数组（skill_check 的 success/failure，可递归嵌套 skill_check）。
## on_change：只改值，写回顶层动作 JSON 即可；
## on_rebuild：增删动作或改变类型，需要重建整个物件 Inspector。
func _build_branch_action_list(parent: Control, actions: Array, on_change: Callable, on_rebuild: Callable, depth: int, branch_name: String, allowed_types: Array = []) -> void:
	if depth > MAX_BRANCH_ACTION_DEPTH:
		_add_branch_hint(parent, "嵌套层级过深，请在「动作 JSON」里手动编辑这一层。")
		return
	if actions.is_empty():
		_add_branch_hint(parent, "（暂无动作，在下方选择类型后点「追加」）")
	for i in actions.size():
		var action = actions[i]
		if not (action is Dictionary):
			continue
		_build_branch_action_editor(parent, actions, i, action, on_change, on_rebuild, depth, branch_name)
	var types: Array = allowed_types if not allowed_types.is_empty() else BRANCH_ACTION_TYPES
	_build_branch_add_row(parent, actions, on_rebuild, branch_name, types)


## 单个分支动作：标题 + 类型专属控件 + 删除。
func _build_branch_action_editor(parent: Control, actions: Array, index: int, action: Dictionary, on_change: Callable, on_rebuild: Callable, depth: int, branch_name: String) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	parent.add_child(box)

	var header := HBoxContainer.new()
	box.add_child(header)
	var title := Label.new()
	title.text = "%s · 动作 %d · %s" % [branch_name, index + 1, str(action.get("type", ""))]
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", Color("d9c27a"))
	header.add_child(title)
	var del := Button.new()
	del.text = "×"
	del.tooltip_text = "删除这个分支动作"
	del.pressed.connect(func() -> void:
		actions.remove_at(index)
		on_rebuild.call())
	header.add_child(del)

	match str(action.get("type", "")):
		"show_text":
			_build_branch_show_text(box, action, on_change)
		"set_flag":
			_build_branch_set_flag(box, action, on_change, on_rebuild)
		"play_dialogue":
			_build_branch_play_dialogue(box, action, on_change)
		"unlock_hotspot":
			_build_branch_unlock_hotspot(box, action, on_change)
		"change_transition":
			_build_branch_change_transition(box, action, on_change)
		"leave_scene":
			_add_branch_hint(box, "离开当前场景，无需参数。")
		"skill_check":
			_build_branch_skill_check(box, action, on_change, on_rebuild, depth + 1)
		_:
			_add_branch_hint(box, "未知动作类型：%s（请在「动作 JSON」里编辑）" % str(action.get("type", "")))
	box.add_child(HSeparator.new())


## 每个分支底部的「选择类型 + 追加」行。
func _build_branch_add_row(parent: Control, actions: Array, on_rebuild: Callable, branch_name: String, types: Array) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var type_opt := OptionButton.new()
	type_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	type_opt.tooltip_text = "选择要追加到「%s」分支的动作类型" % branch_name
	for action_type in types:
		type_opt.add_item(str(action_type))
	row.add_child(type_opt)
	var add := Button.new()
	add.text = "＋ 追加"
	add.tooltip_text = "向「%s」分支追加一个动作" % branch_name
	add.pressed.connect(func() -> void:
		actions.append(_default_branch_action(str(type_opt.get_item_text(type_opt.selected))))
		on_rebuild.call())
	row.add_child(add)


func _default_branch_action(action_type: String) -> Dictionary:
	match action_type:
		"show_text":
			return {"type": "show_text", "text": ""}
		"play_dialogue":
			return {"type": "play_dialogue", "entry": "", "path": ""}
		"unlock_hotspot":
			var hotspots = data.get("hotspots", {})
			var first := ""
			if hotspots is Dictionary and not hotspots.is_empty():
				first = str(hotspots.keys()[0])
			return {"type": "unlock_hotspot", "hotspot": first}
		"change_transition":
			return {"type": "change_transition", "transition_id": _default_transition_id()}
		"leave_scene":
			return {"type": "leave_scene"}
		"skill_check":
			return {
				"type": "skill_check",
				"skill": "侦查",
				"difficulty": "regular",
				"success": [],
				"failure": [],
			}
		_:
			return {
				"type": "set_flag",
				"kind": "bool",
				"name": "",
				"op": "set",
				"value": false,
			}


func _branch_row(parent: Control, label_text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size = Vector2(110, 0)
	row.add_child(label)
	return row


func _add_branch_hint(parent: Control, text: String) -> void:
	var hint := Label.new()
	hint.text = text
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", Color("9a948a"))
	parent.add_child(hint)


func _build_branch_set_flag(box: Control, action: Dictionary, on_change: Callable, on_rebuild: Callable) -> void:
	var kind := _normalize_kind(str(action.get("kind", "bool")))
	if not SET_FLAG_KINDS.has(kind):
		kind = "bool"

	var kind_row := _branch_row(box, "类型")
	var kind_opt := OptionButton.new()
	kind_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for k in SET_FLAG_KINDS:
		kind_opt.add_item(k)
	kind_opt.select(maxi(0, SET_FLAG_KINDS.find(kind)))
	kind_opt.item_selected.connect(func(idx: int) -> void:
		var new_kind: String = SET_FLAG_KINDS[idx]
		action["kind"] = new_kind
		action["op"] = "set"
		action["value"] = _set_flag_default_value(new_kind)
		on_rebuild.call())
	kind_row.add_child(kind_opt)

	# 分支上的变量同样只能从状态表选择，带搜索下拉。
	var selector = STATE_SELECTOR.new()
	selector.set_variables(_state_variables, str(action.get("name", "")))
	selector.variable_selected.connect(func(var_name: String, var_type: String) -> void:
		action["name"] = var_name
		if SET_FLAG_KINDS.has(var_type):
			action["kind"] = var_type
			action["op"] = "set"
			action["value"] = _set_flag_default_value(var_type)
		on_rebuild.call())
	box.add_child(selector)

	var op := str(action.get("op", "set"))
	var ops: Array = SET_FLAG_OPS.get(kind, ["set"])
	if not ops.has(op):
		op = ops[0]
	var op_row := _branch_row(box, "操作")
	var op_opt := OptionButton.new()
	op_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for o in ops:
		op_opt.add_item(str(o))
	op_opt.select(maxi(0, ops.find(op)))
	op_opt.item_selected.connect(func(idx: int) -> void:
		action["op"] = ops[idx]
		on_rebuild.call())
	op_row.add_child(op_opt)

	var value_row := _branch_row(box, "值")
	if kind == "bool":
		var check := CheckBox.new()
		check.button_pressed = bool(action.get("value", false))
		check.disabled = op == "toggle"
		check.tooltip_text = "toggle 操作会取反，不需要设置值。"
		check.toggled.connect(func(on: bool) -> void:
			action["value"] = on
			on_change.call())
		value_row.add_child(check)
	else:
		var value_edit := LineEdit.new()
		value_edit.text = str(action.get("value", ""))
		value_edit.placeholder_text = "0" if kind == "num" else "文本"
		value_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		value_edit.text_changed.connect(func(t: String) -> void:
			var parsed = _parse_set_flag_value(kind, t)
			if parsed != null:
				action["value"] = parsed
				on_change.call()
			else:
				_status.text = "值必须是数字")
		value_row.add_child(value_edit)


func _build_branch_show_text(box: Control, action: Dictionary, on_change: Callable) -> void:
	var label := Label.new()
	label.text = "文本"
	box.add_child(label)
	var edit := TextEdit.new()
	edit.text = str(action.get("text", ""))
	edit.custom_minimum_size = Vector2(0, 56)
	edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	edit.text_changed.connect(func() -> void:
		action["text"] = edit.text
		on_change.call())
	box.add_child(edit)


func _build_branch_play_dialogue(box: Control, action: Dictionary, on_change: Callable) -> void:
	var row := _branch_row(box, "对话入口")
	var edit := LineEdit.new()
	edit.text = str(action.get("entry", ""))
	edit.placeholder_text = "例如 accidental_home.001"
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.text_changed.connect(func(t: String) -> void:
		action["entry"] = t.strip_edges()
		on_change.call())
	row.add_child(edit)
	var path_row := _branch_row(box, "对话文件")
	var path_edit := LineEdit.new()
	path_edit.text = str(action.get("path", ""))
	path_edit.placeholder_text = "留空=房间默认对话文件"
	path_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	path_edit.text_changed.connect(func(t: String) -> void:
		action["path"] = t.strip_edges()
		on_change.call())
	path_row.add_child(path_edit)


func _build_branch_unlock_hotspot(box: Control, action: Dictionary, on_change: Callable) -> void:
	var hotspots = data.get("hotspots", {})
	var ids: Array = []
	if hotspots is Dictionary:
		ids = hotspots.keys()
		ids.sort()
	var current := str(action.get("hotspot", ""))
	if not current.is_empty() and not ids.has(current):
		ids.append(current)
	if ids.is_empty():
		_add_branch_hint(box, "还没有热点可解锁。")
		return
	var row := _branch_row(box, "热点")
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for id in ids:
		opt.add_item(str(id))
	var selected := ids.find(current)
	if selected >= 0:
		opt.select(selected)
	opt.item_selected.connect(func(idx: int) -> void:
		action["hotspot"] = str(ids[idx])
		on_change.call())
	row.add_child(opt)


func _build_branch_change_transition(box: Control, action: Dictionary, on_change: Callable) -> void:
	var options := _transition_options()
	if options.is_empty():
		_add_branch_hint(box, "Scenes.json 里还没有转场。")
		return
	var row := _branch_row(box, "转场")
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for item in options:
		opt.add_item("%s → %s (%s)" % [item["id"], item["to"], item["type"]])
	var current := str(action.get("transition_id", ""))
	for j in options.size():
		if str(options[j]["id"]) == current:
			opt.select(j)
			break
	opt.item_selected.connect(func(idx: int) -> void:
		action["transition_id"] = str(options[idx]["id"])
		on_change.call())
	row.add_child(opt)


func _build_branch_skill_check(box: Control, action: Dictionary, on_change: Callable, on_rebuild: Callable, depth: int) -> void:
	var skill_row := _branch_row(box, "技能")
	var skills := _skill_options()
	var current_skill := str(action.get("skill", "侦查"))
	if not skills.has(current_skill):
		skills.append(current_skill)
	var skill_opt := OptionButton.new()
	skill_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for skill in skills:
		skill_opt.add_item(str(skill))
	skill_opt.select(maxi(0, skills.find(current_skill)))
	skill_opt.item_selected.connect(func(idx: int) -> void:
		action["skill"] = skill_opt.get_item_text(idx)
		on_change.call())
	skill_row.add_child(skill_opt)

	var diff_row := _branch_row(box, "难度")
	var diff_opt := OptionButton.new()
	diff_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var current_diff := str(action.get("difficulty", "regular"))
	var diff_index := 0
	for di in SKILL_CHECK_DIFFICULTIES.size():
		diff_opt.add_item(SKILL_CHECK_DIFFICULTIES[di][1], di)
		if SKILL_CHECK_DIFFICULTIES[di][0] == current_diff:
			diff_index = di
	diff_opt.select(diff_index)
	diff_opt.item_selected.connect(func(idx: int) -> void:
		action["difficulty"] = SKILL_CHECK_DIFFICULTIES[idx][0]
		on_change.call())
	diff_row.add_child(diff_opt)

	var success_actions = action.get("success", [])
	if not (success_actions is Array):
		success_actions = []
		action["success"] = success_actions
	var failure_actions = action.get("failure", [])
	if not (failure_actions is Array):
		failure_actions = []
		action["failure"] = failure_actions

	var success_title := Label.new()
	success_title.text = "↳ 成功时"
	success_title.add_theme_color_override("font_color", Color("8fd8a8"))
	box.add_child(success_title)
	_build_branch_action_list(box, success_actions, on_change, on_rebuild, depth, "成功时")

	var failure_title := Label.new()
	failure_title.text = "↳ 失败时"
	failure_title.add_theme_color_override("font_color", Color("d89a8f"))
	box.add_child(failure_title)
	_build_branch_action_list(box, failure_actions, on_change, on_rebuild, depth, "失败时")


func _sync_actions_text(actions: Array, actions_edit: TextEdit) -> void:
	actions_edit.set_block_signals(true)
	actions_edit.text = JSON.stringify(actions)
	actions_edit.set_block_signals(false)


func _skill_options() -> Array:
	var skills: Array = []
	for key in COC_DATA.skills().keys():
		skills.append(str(key))
	skills.sort()
	if skills.is_empty():
		skills = ["侦查", "聆听"]
	return skills


## 为动作里的每个 set_flag 生成类型/变量/操作/值控件，避免手写 JSON。
func _build_set_flag_editors(row: Dictionary, actions_edit: TextEdit, parent: Control = null) -> void:
	var host: Control = parent if parent != null else _inspector
	var actions = row.get("actions", [])
	if not (actions is Array):
		return
	for i in actions.size():
		var action = actions[i]
		if not (action is Dictionary) or str(action.get("type", "")) != "set_flag":
			continue
		if not SET_FLAG_KINDS.has(_normalize_kind(str(action.get("kind", "bool")))):
			continue
		_build_set_flag_editor(row, i, action, actions_edit, host)


func _build_set_flag_editor(row: Dictionary, index: int, action: Dictionary, actions_edit: TextEdit, host: Control) -> void:
	var box := VBoxContainer.new()
	host.add_child(box)
	var title := Label.new()
	title.text = "状态修改（动作 %d）" % (index + 1)
	title.add_theme_color_override("font_color", Color("8fd8a8"))
	box.add_child(title)

	var kind := _normalize_kind(str(action.get("kind", "bool")))
	if not SET_FLAG_KINDS.has(kind):
		kind = "bool"

	var kind_row := HBoxContainer.new()
	box.add_child(kind_row)
	var kind_label := Label.new()
	kind_label.text = "类型"
	kind_label.custom_minimum_size = Vector2(110, 0)
	kind_row.add_child(kind_label)
	var kind_opt := OptionButton.new()
	kind_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for k in SET_FLAG_KINDS:
		kind_opt.add_item(k)
	kind_opt.select(maxi(0, SET_FLAG_KINDS.find(kind)))
	kind_opt.item_selected.connect(func(idx: int) -> void:
		var new_kind: String = SET_FLAG_KINDS[idx]
		action["kind"] = new_kind
		action["op"] = "set"
		action["value"] = _set_flag_default_value(new_kind)
		_mark_changed()
		_build_object_inspector())
	kind_row.add_child(kind_opt)

	# 变量只能从状态表选择（带搜索），不再提供自由输入的变量名。
	var selector = STATE_SELECTOR.new()
	selector.set_variables(_state_variables, str(action.get("name", "")))
	selector.variable_selected.connect(func(var_name: String, var_type: String) -> void:
		action["name"] = var_name
		if SET_FLAG_KINDS.has(var_type):
			action["kind"] = var_type
			action["op"] = "set"
			action["value"] = _set_flag_default_value(var_type)
		var acts = row.get("actions", [])
		if acts is Array:
			_sync_actions_text(acts, actions_edit)
		_mark_changed()
		_build_object_inspector())
	box.add_child(selector)

	var op := str(action.get("op", "set"))
	var ops: Array = SET_FLAG_OPS.get(kind, ["set"])
	if not ops.has(op):
		op = ops[0]
	var op_row := HBoxContainer.new()
	box.add_child(op_row)
	var op_label := Label.new()
	op_label.text = "操作"
	op_label.custom_minimum_size = Vector2(110, 0)
	op_row.add_child(op_label)
	var op_opt := OptionButton.new()
	op_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for o in ops:
		op_opt.add_item(str(o))
	op_opt.select(maxi(0, ops.find(op)))
	op_opt.item_selected.connect(func(idx: int) -> void:
		action["op"] = ops[idx]
		_mark_changed()
		_build_object_inspector())
	op_row.add_child(op_opt)

	var value_row := HBoxContainer.new()
	box.add_child(value_row)
	var value_label := Label.new()
	value_label.text = "值"
	value_label.custom_minimum_size = Vector2(110, 0)
	value_row.add_child(value_label)
	if kind == "bool":
		var check := CheckBox.new()
		check.button_pressed = bool(action.get("value", false))
		check.disabled = op == "toggle"
		check.tooltip_text = "toggle 操作会取反，不需要设置值。"
		check.toggled.connect(func(on: bool) -> void:
			_update_set_flag(row, index, "value", on, actions_edit))
		value_row.add_child(check)
	else:
		var value_edit := LineEdit.new()
		value_edit.text = str(action.get("value", ""))
		value_edit.placeholder_text = "0" if kind == "num" else "文本"
		value_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		value_edit.text_changed.connect(func(t: String) -> void:
			var parsed = _parse_set_flag_value(kind, t)
			if parsed != null:
				_update_set_flag(row, index, "value", parsed, actions_edit)
			else:
				_status.text = "值必须是数字")
		value_row.add_child(value_edit)

	var hint := Label.new()
	hint.text = "运行时直接修改 GameState.vars；bool 的 toggle 不需要值。"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", Color("9a948a"))
	box.add_child(hint)

	var del := Button.new()
	del.text = "删除此状态修改"
	del.pressed.connect(func() -> void:
		var actions = row.get("actions", [])
		if actions is Array and index < actions.size() and actions[index] is Dictionary and str(actions[index].get("type", "")) == "set_flag":
			actions.remove_at(index)
			_sync_actions_text(actions, actions_edit)
			_mark_changed()
		_build_object_inspector())
	box.add_child(del)


func _update_set_flag(row: Dictionary, index: int, key: String, value, actions_edit: TextEdit) -> void:
	var actions = row.get("actions", [])
	if actions is Array and index < actions.size():
		var target = actions[index]
		if target is Dictionary and str(target.get("type", "")) == "set_flag":
			target[key] = value
			_sync_actions_text(actions, actions_edit)
			_mark_changed()
			return
	# 手动改过 JSON 后位置可能变化：重建 UI 重新同步。
	_build_object_inspector()


func _set_flag_default_value(kind: String):
	match _normalize_kind(kind):
		"bool":
			return false
		"num":
			return 0
		_:
			return ""


func _normalize_kind(kind: String) -> String:
	return "bool" if kind == "flag" else kind


func _parse_set_flag_value(kind: String, text: String):
	var t := text.strip_edges()
	if kind == "num":
		if t.is_valid_int():
			return int(t)
		if t.is_valid_float():
			return t.to_float()
		return null
	return text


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


func _line_field(label_text: String, value: String, on_change: Callable, parent: Control = null) -> void:
	var host: Control = parent if parent != null else _inspector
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
	host.add_child(row)


func _text_field(label_text: String, value: String, on_change: Callable, parent: Control = null) -> TextEdit:
	var host: Control = parent if parent != null else _inspector
	var label := Label.new()
	label.text = label_text
	host.add_child(label)
	var edit := TextEdit.new()
	edit.text = value
	edit.custom_minimum_size = Vector2(0, 90)
	edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	edit.text_changed.connect(func() -> void:
		on_change.call(edit.text)
		_mark_changed())
	host.add_child(edit)
	return edit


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
	editor.setup(row.get("if", []), [], _state_variables)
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
	rows.append({"if": [["bool", "new_bool", "==", true]], "text": ""})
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


# ---------- 场景切换动作（change_transition） ----------

## 从 Scenes.json 读取可选转场；旧转场用 from->to 回退 ID。
func _transition_options() -> Array:
	var out: Array = []
	var raw = JSON_SERVICE.read_file("res://Text/Scenes.json")
	if not (raw is Dictionary):
		return out
	var list = raw.get("transitions", [])
	if not (list is Array):
		return out
	for item in list:
		if not (item is Dictionary):
			continue
		var id := str(item.get("transition_id", "")).strip_edges()
		if id.is_empty():
			var from_id := str(item.get("from", "")).strip_edges()
			var to_id := str(item.get("to", "")).strip_edges()
			if not from_id.is_empty() and not to_id.is_empty():
				id = "%s->%s" % [from_id, to_id]
		if id.is_empty():
			continue
		out.append({
			"id": id,
			"to": str(item.get("to", "")),
			"type": str(item.get("target_type", "chapter")),
		})
	return out


func _default_transition_id() -> String:
	var options := _transition_options()
	return str(options[0]["id"]) if not options.is_empty() else ""


func _build_change_transition_editors(row: Dictionary, actions_edit: TextEdit, parent: Control = null) -> void:
	var host: Control = parent if parent != null else _inspector
	var actions = row.get("actions", [])
	if not (actions is Array):
		return
	for i in actions.size():
		var action = actions[i]
		if action is Dictionary and str(action.get("type", "")) == "change_transition":
			_build_change_transition_editor(row, i, action, actions_edit, host)


## 为每个 change_transition 动作生成转场下拉，避免手写 transition_id。
func _build_change_transition_editor(row: Dictionary, index: int, action: Dictionary, actions_edit: TextEdit, host: Control) -> void:
	var box := VBoxContainer.new()
	host.add_child(box)
	var header := Label.new()
	header.text = "场景切换"
	box.add_child(header)
	var options := _transition_options()
	if options.is_empty():
		var empty := Label.new()
		empty.text = "  Scenes.json 里还没有转场"
		empty.add_theme_color_override("font_color", Color("9a948a"))
		box.add_child(empty)
	else:
		var opt := OptionButton.new()
		for item in options:
			opt.add_item("%s → %s (%s)" % [item["id"], item["to"], item["type"]])
		var current := str(action.get("transition_id", ""))
		for j in options.size():
			if str(options[j]["id"]) == current:
				opt.select(j)
				break
		opt.item_selected.connect(func(idx: int) -> void:
			action["transition_id"] = str(options[idx]["id"])
			_sync_actions_text(row["actions"], actions_edit)
			_build_object_inspector()
			_refresh_card()
			_mark_changed())
		box.add_child(opt)
	var remove := Button.new()
	remove.text = "移除场景切换"
	remove.pressed.connect(func() -> void:
		var actions = row.get("actions", [])
		if actions is Array and index < actions.size():
			actions.remove_at(index)
			_sync_actions_text(actions, actions_edit)
			_build_object_inspector()
			_refresh_card()
			_mark_changed())
	box.add_child(remove)
