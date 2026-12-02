class_name SceneInteractionNode
extends GraphNode

## 场景交互图节点：可拖拽，带流程（白）和数据（蓝）引脚。

const EXEC_COLOR := Color("e8e6e3")
const DATA_COLOR := Color("7fb3ff")

var graph: SceneInteractionGraph
var node_id := ""
var row_pins: Array = []


func setup(g: SceneInteractionGraph, id: String, function_def: Dictionary = {}) -> void:
	graph = g
	node_id = id
	refresh(function_def)


func refresh(function_def: Dictionary = {}) -> void:
	var node := graph.get_node(node_id)
	title = "%s · %s" % [node_id, str(node.get("type", ""))]
	for child in get_children():
		remove_child(child)
		child.queue_free()
	row_pins.clear()

	var specs := _specs(str(node.get("type", "")), function_def)
	if specs.is_empty():
		var label := Label.new()
		label.text = str(node.get("type", ""))
		add_child(label)
		return

	for spec in specs:
		var label := Label.new()
		label.text = str(spec.get("label", spec.get("name", "")))
		add_child(label)
		var row := get_child_count() - 1
		row_pins.append(spec)
		var color: Color = EXEC_COLOR if str(spec.get("kind", "")) == "exec" else DATA_COLOR
		var has_in := bool(spec.get("in", false))
		var has_out := bool(spec.get("out", false))
		set_slot(row, has_in, 0, color, has_out, 0, color)


func row_for_in_port(port: int) -> int:
	var count := 0
	for i in row_pins.size():
		if bool(row_pins[i].get("in", false)):
			if count == port:
				return i
			count += 1
	return -1


func row_for_out_port(port: int) -> int:
	var count := 0
	for i in row_pins.size():
		if bool(row_pins[i].get("out", false)):
			if count == port:
				return i
			count += 1
	return -1


func in_port_for_row(row: int) -> int:
	var count := 0
	for i in row:
		if bool(row_pins[i].get("in", false)):
			count += 1
	return count


func out_port_for_row(row: int) -> int:
	var count := 0
	for i in row:
		if bool(row_pins[i].get("out", false)):
			count += 1
	return count


func pin_name_at_row(row: int) -> String:
	if row < 0 or row >= row_pins.size():
		return ""
	return str(row_pins[row].get("name", ""))


func row_for_pin(pin_name: String, direction: String) -> int:
	for i in row_pins.size():
		var spec: Dictionary = row_pins[i]
		if str(spec.get("name", "")) != pin_name:
			continue
		if direction == "in" and bool(spec.get("in", false)):
			return i
		if direction == "out" and bool(spec.get("out", false)):
			return i
	return -1


func _specs(type: String, function_def: Dictionary) -> Array:
	match type:
		"hotspot_event":
			return [{"name": "exec", "label": "下一步", "out": true, "kind": "exec"}]
		"show_text":
			return [
				{"name": "exec", "label": "进入", "in": true, "kind": "exec"},
				{"name": "exec", "label": "下一步", "out": true, "kind": "exec"},
				{"name": "text", "label": "文本", "in": true, "kind": "data"},
			]
		"get_state_text":
			return [
				{"name": "table", "label": "状态表", "in": true, "kind": "data"},
				{"name": "text", "label": "文本", "out": true, "kind": "data"},
			]
		"branch":
			return [
				{"name": "exec", "label": "进入", "in": true, "kind": "exec"},
				{"name": "condition", "label": "条件", "in": true, "kind": "data"},
				{"name": "true", "label": "是", "out": true, "kind": "exec"},
				{"name": "false", "label": "否", "out": true, "kind": "exec"},
			]
		"skill_check":
			return [
				{"name": "exec", "label": "进入", "in": true, "kind": "exec"},
				{"name": "success", "label": "成功", "out": true, "kind": "exec"},
				{"name": "failure", "label": "失败", "out": true, "kind": "exec"},
			]
		"play_dialogue":
			return [
				{"name": "exec", "label": "进入", "in": true, "kind": "exec"},
				{"name": "exec", "label": "继续", "out": true, "kind": "exec"},
			]
		"set_flag":
			return [
				{"name": "exec", "label": "进入", "in": true, "kind": "exec"},
				{"name": "exec", "label": "下一步", "out": true, "kind": "exec"},
			]
		"unlock_hotspot":
			return [
				{"name": "exec", "label": "进入", "in": true, "kind": "exec"},
				{"name": "exec", "label": "下一步", "out": true, "kind": "exec"},
			]
		"change_transition":
			return [{"name": "exec", "label": "进入", "in": true, "kind": "exec"}]
		"leave_scene":
			return [{"name": "exec", "label": "进入", "in": true, "kind": "exec"}]
		"end":
			return [{"name": "exec", "label": "结束", "in": true, "kind": "exec"}]
		"literal":
			return [{"name": "value", "label": "值", "out": true, "kind": "data"}]
		"function_call":
			var specs: Array = []
			for input_def in function_def.get("inputs", []):
				specs.append({"name": str(input_def.get("name", "")), "label": str(input_def.get("name", "")), "in": true, "kind": "data"})
			for output_def in function_def.get("outputs", []):
				specs.append({"name": str(output_def.get("name", "")), "label": str(output_def.get("name", "")), "out": true, "kind": "data"})
			return specs
		"function_entry":
			var specs: Array = []
			for input_def in function_def.get("inputs", []):
				specs.append({"name": str(input_def.get("name", "")), "label": str(input_def.get("name", "")), "out": true, "kind": "data"})
			return specs
		"function_return":
			var specs: Array = []
			for output_def in function_def.get("outputs", []):
				specs.append({"name": str(output_def.get("name", "")), "label": str(output_def.get("name", "")), "in": true, "kind": "data"})
			return specs
		_:
			return [
				{"name": "exec", "label": "进入", "in": true, "kind": "exec"},
				{"name": "exec", "label": "下一步", "out": true, "kind": "exec"},
			]
