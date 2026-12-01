class_name SceneInteractionGraph
extends RefCounted

## 场景交互图模型：节点 + 连线。
## 连线格式统一为 { from, from_pin, to, to_pin }。
## exec 引脚用 "exec" / "success" / "failure" / "true" / "false"；
## 数据引脚用节点自己的 pin 名。

var nodes: Array = []
var edges: Array = []


static func from_dict(data: Dictionary) -> SceneInteractionGraph:
	var graph := SceneInteractionGraph.new()
	graph.nodes = data.get("nodes", []).duplicate(true)
	graph.edges = data.get("edges", []).duplicate(true)
	return graph


func get_node(id: String) -> Dictionary:
	for node in nodes:
		if node is Dictionary and str(node.get("id", "")) == id:
			return node
	return {}


func has_node(id: String) -> bool:
	return not get_node(id).is_empty()


func add_node(node: Dictionary) -> void:
	if str(node.get("id", "")).is_empty():
		return
	nodes.append(node.duplicate(true))


func add_edge(edge: Dictionary) -> void:
	if not has_node(str(edge.get("from", ""))) or not has_node(str(edge.get("to", ""))):
		return
	var from_id := str(edge.get("from", ""))
	var from_pin := str(edge.get("from_pin", ""))
	var to_id := str(edge.get("to", ""))
	var to_pin := str(edge.get("to_pin", ""))
	var kept: Array = []
	for old in edges:
		if not (old is Dictionary):
			continue
		if to_pin == "exec":
			# 一个执行输出口只能接一个目标
			if str(old.get("from", "")) == from_id and str(old.get("from_pin", "")) == from_pin:
				continue
		else:
			# 一个数据输入口只能接一个源
			if str(old.get("to", "")) == to_id and str(old.get("to_pin", "")) == to_pin:
				continue
		kept.append(old)
	kept.append(edge.duplicate(true))
	edges = kept


func remove_node(id: String) -> void:
	var kept: Array = []
	for node in nodes:
		if str(node.get("id", "")) != id:
			kept.append(node)
	nodes = kept
	var kept_edges: Array = []
	for edge in edges:
		if str(edge.get("from", "")) != id and str(edge.get("to", "")) != id:
			kept_edges.append(edge)
	edges = kept_edges


func exec_target(node_id: String, pin: String) -> String:
	for edge in edges:
		if not (edge is Dictionary):
			continue
		if str(edge.get("from", "")) == node_id and str(edge.get("from_pin", "")) == pin \
				and str(edge.get("to_pin", "")) == "exec":
			return str(edge.get("to", ""))
	return ""


func data_edge(node_id: String, pin: String) -> Dictionary:
	for edge in edges:
		if not (edge is Dictionary):
			continue
		if str(edge.get("to", "")) == node_id and str(edge.get("to_pin", "")) == pin:
			return edge
	return {}


func data_source(node_id: String, pin: String) -> Dictionary:
	var edge := data_edge(node_id, pin)
	if edge.is_empty():
		return {}
	return get_node(str(edge.get("from", "")))


func data_source_pin(node_id: String, pin: String) -> String:
	var edge := data_edge(node_id, pin)
	return str(edge.get("from_pin", "")) if not edge.is_empty() else ""


func set_node_field(node_id: String, key: String, value) -> void:
	var node := get_node(node_id)
	if node.is_empty():
		return
	node[key] = value


func set_position(node_id: String, pos: Vector2) -> void:
	var node := get_node(node_id)
	if node.is_empty():
		return
	node["pos"] = [int(pos.x), int(pos.y)]


func remove_edge(from_id: String, from_pin: String, to_id: String, to_pin: String) -> void:
	var kept: Array = []
	for edge in edges:
		if not (edge is Dictionary):
			continue
		if str(edge.get("from", "")) == from_id and str(edge.get("from_pin", "")) == from_pin \
				and str(edge.get("to", "")) == to_id and str(edge.get("to_pin", "")) == to_pin:
			continue
		kept.append(edge)
	edges = kept


func to_dict() -> Dictionary:
	return {"nodes": nodes.duplicate(true), "edges": edges.duplicate(true)}
