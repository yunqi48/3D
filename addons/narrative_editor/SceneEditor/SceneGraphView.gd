class_name NarrativeSceneGraphView
extends GraphEdit

## 第一层场景关系图：渲染场景节点和转场连线。
## 视图只发信号，不直接改 SceneDatabase；所有数据修改交给 SceneEditor。

signal scene_activated(scene_id: String)
signal scene_selected(scene_id: String)
signal transition_created(from_id: String, to_id: String)
signal transition_deleted(from_id: String, to_id: String)
signal node_moved(scene_id: String, pos: Vector2)
signal scene_delete_requested(scene_id: String)

const NODE_SCRIPT := preload("res://addons/narrative_editor/SceneEditor/SceneNode.gd")

var _db
var _scene_nodes: Dictionary = {}
var _node_to_scene: Dictionary = {}
var _selected_scene_id := ""
var _signals_ready := false


func _ready() -> void:
	build()


## 幂等初始化：场景树内外都能连接信号。
func build() -> void:
	if _signals_ready:
		return
	_signals_ready = true
	connection_request.connect(_on_connection_request)
	disconnection_request.connect(_on_disconnection_request)
	node_selected.connect(_on_node_selected)
	end_node_move.connect(_on_end_node_move)
	delete_nodes_request.connect(_on_delete_nodes_request)
	minimap_enabled = true


func render(db) -> void:
	_db = db
	clear_connections()
	var old_nodes: Array = []
	for child in get_children():
		if child is GraphNode:
			old_nodes.append(child)
	for child in old_nodes:
		remove_child(child)
		child.queue_free()
	_scene_nodes.clear()
	_node_to_scene.clear()

	var nodes: Array = db.graph_nodes()
	for i in nodes.size():
		var scene: Dictionary = nodes[i]
		var node = NODE_SCRIPT.new()
		var scene_id := str(scene.get("scene_id", ""))
		node.name = _node_name(scene, i)
		add_child(node)
		node.setup(scene)
		node.position_offset = _position_for(scene, i)
		_scene_nodes[scene_id] = node
		_node_to_scene[String(node.name)] = scene_id
		node.activated.connect(_on_node_activated)

	for item in db.transitions:
		if not (item is Dictionary):
			continue
		var from_id := str(item.get("from", ""))
		var to_id := str(item.get("to", ""))
		var from_node = _scene_nodes.get(from_id)
		var to_node = _scene_nodes.get(to_id)
		if from_node == null or to_node == null:
			continue
		connect_node(from_node.name, 0, to_node.name, 0)


## 比 GraphEdit 的 GUI 处理更早捕获双击；即使节点标题栏吃掉事件也能进入。
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed or not mb.double_click:
		return
	var local := get_local_mouse_position()
	if not get_rect().has_point(local):
		return
	var node := _node_at_local(local)
	var scene_id := node.scene_id if node != null else _selected_scene_id
	if not scene_id.is_empty():
		scene_activated.emit(scene_id)
		get_viewport().set_input_as_handled()


## GraphNode 标题栏/拖拽可能吃掉双击，这里在画布层再兜底一次。
func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed or not mb.double_click:
		return
	var node := _node_at_local(get_local_mouse_position())
	var scene_id := node.scene_id if node != null else _selected_scene_id
	if not scene_id.is_empty():
		scene_activated.emit(scene_id)
		accept_event()


func _node_at_local(local_pos: Vector2) -> NarrativeSceneNode:
	for i in range(get_child_count() - 1, -1, -1):
		var child := get_child(i) as NarrativeSceneNode
		if child == null or not child.visible:
			continue
		var local: Vector2 = (local_pos - child.position) / zoom
		if Rect2(Vector2.ZERO, child.size).has_point(local):
			return child
	return null


func focus_scene(scene_id: String, center := false) -> void:
	var node = _scene_nodes.get(scene_id)
	if node == null:
		return
	for child in get_children():
		if child is GraphNode:
			child.set_selected(false)
	_selected_scene_id = scene_id
	node.set_selected(true)
	if center:
		var target: Vector2 = node.position_offset - size * 0.5
		set_scroll_offset(Vector2(maxf(0.0, target.x), maxf(0.0, target.y)))


func refresh_titles() -> void:
	if _db == null:
		return
	for scene_id in _scene_nodes.keys():
		var node = _scene_nodes[scene_id]
		var scene: Dictionary = _db.graph_node(str(scene_id))
		if not scene.is_empty():
			node.update_title(scene)


func _node_name(scene: Dictionary, index: int) -> String:
	match str(scene.get("kind", "scene")):
		"start":
			return "StartNode"
		"end":
			return "EndNode"
	return "SceneNode_%d" % index


func _position_for(scene: Dictionary, index: int) -> Vector2:
	var pos = scene.get("pos", [])
	if pos is Array and pos.size() == 2:
		return Vector2(float(pos[0]), float(pos[1]))
	return Vector2(index * 360, 0)


func _on_connection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	if from_port != 0 or to_port != 0:
		return
	var from_id := str(_node_to_scene.get(str(from_node), ""))
	var to_id := str(_node_to_scene.get(str(to_node), ""))
	if from_id.is_empty() or to_id.is_empty():
		return
	transition_created.emit(from_id, to_id)


func _on_disconnection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	if from_port != 0 or to_port != 0:
		return
	var from_id := str(_node_to_scene.get(str(from_node), ""))
	var to_id := str(_node_to_scene.get(str(to_node), ""))
	if from_id.is_empty() or to_id.is_empty():
		return
	transition_deleted.emit(from_id, to_id)


func _on_node_selected(node: Node) -> void:
	if node is NarrativeSceneNode:
		_selected_scene_id = node.scene_id
		scene_selected.emit(node.scene_id)


func _on_node_activated(scene_id: String) -> void:
	scene_activated.emit(scene_id)


func _on_end_node_move() -> void:
	for child in get_children():
		if child is NarrativeSceneNode:
			node_moved.emit(child.scene_id, child.position_offset)


func _on_delete_nodes_request(node_names: Array[StringName]) -> void:
	for node_name in node_names:
		var scene_id := str(_node_to_scene.get(str(node_name), ""))
		if not scene_id.is_empty():
			scene_delete_requested.emit(scene_id)
