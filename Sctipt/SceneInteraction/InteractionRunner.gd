class_name InteractionRunner
extends Node

## 场景交互图解释器。执行流走 exec 引脚；数据引脚按拉取方式求值。
## 对话/检定是异步节点：发出信号后等待 resume_* 再继续。

const GraphScript = preload("res://Sctipt/SceneInteraction/SceneInteractionGraph.gd")
const StateTableScript = preload("res://Sctipt/SceneInteraction/StateTable.gd")

signal show_text(text: String)
signal play_dialogue(entry: String)
signal skill_check(skill: String, difficulty: String)
signal unlock_hotspot(hotspot_id: String)
signal change_transition(transition_id: String)
signal leave_scene
signal finished

var data: Dictionary = {}
var context: Dictionary = {}

var _graph
var _hotspot_id := ""
var _running := false
var _waiting_node := ""
var _waiting_pin := ""
var _frame_args: Array = []
var _call_depth := 0
var _object_mode := false
var _object_actions: Array = []
var _object_index := 0
var _object_pending_action: Dictionary = {}


func setup(interaction_data: Dictionary, ctx: Dictionary) -> void:
	data = interaction_data
	context = ctx
	context["state_tables"] = data.get("state_tables", {})
	context["functions"] = data.get("functions", {})


func run(hotspot_id: String) -> bool:
	if _running:
		return false
	var hotspots: Dictionary = data.get("hotspots", {})
	var hotspot: Dictionary = hotspots.get(hotspot_id, {})
	var mode := str(hotspot.get("mode", ""))
	var states = hotspot.get("states", [])
	var graph_data: Dictionary = hotspot.get("graph", {})
	_hotspot_id = hotspot_id
	_running = true
	_call_depth = 0
	_object_mode = false
	_object_actions = []
	_object_index = 0
	_object_pending_action = {}
	if mode == "object" or (mode.is_empty() and states is Array and not states.is_empty()):
		_object_mode = true
		_run_object(hotspot)
		return true
	if graph_data.is_empty():
		_running = false
		return false
	_graph = GraphScript.from_dict(graph_data)
	var event_node: Dictionary = _find_type("hotspot_event")
	if event_node.is_empty():
		_finish()
		return false
	_exec(str(event_node.get("id", "")))
	return true


func _run_object(hotspot: Dictionary) -> void:
	var states: Array = hotspot.get("states", [])
	var row := StateTableScript.find_row(states, context)
	var text := str(row.get("text", ""))
	if text.is_empty():
		text = str(hotspot.get("content", hotspot.get("description", "")))
	if not text.is_empty():
		show_text.emit(text)
	var actions = row.get("actions", [])
	_object_actions = actions if actions is Array else []
	_object_index = 0
	_run_next_action()


func _run_next_action() -> void:
	while _object_index < _object_actions.size():
		var action = _object_actions[_object_index]
		if not (action is Dictionary):
			_object_index += 1
			continue
		var type := str(action.get("type", ""))
		match type:
			"set_flag":
				GameState.apply_effects([[
					str(action.get("kind", "flag")),
					str(action.get("name", "")),
					str(action.get("op", "set")),
					action.get("value", true),
				]])
				_object_index += 1
			"unlock_hotspot":
				unlock_hotspot.emit(str(action.get("hotspot", action.get("id", ""))))
				_object_index += 1
			"play_dialogue":
				play_dialogue.emit(str(action.get("entry", "")))
				return
			"skill_check":
				_object_pending_action = action
				skill_check.emit(str(action.get("skill", "")), str(action.get("difficulty", "regular")))
				return
			"change_transition":
				change_transition.emit(str(action.get("transition_id", "")))
				_finish()
				return
			"leave_scene":
				leave_scene.emit()
				_finish()
				return
			_:
				_object_index += 1
	_finish()


func resume_dialogue() -> void:
	if _object_mode:
		_object_index += 1
		_run_next_action()
		return
	_resume("exec")


func resume_check(success: bool) -> void:
	if _object_mode:
		_resume_object_check(success)
		return
	_resume("success" if success else "failure")


## 物件状态里的 skill_check 动作：把 success/failure 分支插回动作列表继续执行。
func _resume_object_check(success: bool) -> void:
	var action := _object_pending_action
	_object_pending_action = {}
	if action.is_empty():
		return
	var branch = action.get("success" if success else "failure", [])
	var kept: Array = _object_actions.slice(0, _object_index)
	if branch is Array:
		kept.append_array(branch)
	if _object_index + 1 < _object_actions.size():
		kept.append_array(_object_actions.slice(_object_index + 1))
	_object_actions = kept
	_run_next_action()


func _resume(pin: String) -> void:
	if _waiting_node.is_empty():
		return
	var node_id := _waiting_node
	_waiting_node = ""
	_waiting_pin = ""
	_advance(node_id, pin)


func _exec(node_id: String) -> void:
	if not _running:
		return
	var node: Dictionary = _graph.get_node(node_id)
	if node.is_empty():
		_finish()
		return
	var type := str(node.get("type", ""))
	match type:
		"show_text":
			show_text.emit(_text_for(node))
			_advance(node_id, "exec")
		"set_flag":
			_apply_effects(node)
			_advance(node_id, "exec")
		"unlock_hotspot":
			unlock_hotspot.emit(str(_node_field(node, "hotspot", "")))
			_advance(node_id, "exec")
		"branch":
			var cond = _input_value(node, "condition")
			if not (cond is Array):
				cond = _node_field(node, "condition", [])
			var ok := StateTableScript.conditions_ok(cond, context)
			_advance(node_id, "true" if ok else "false")
		"play_dialogue":
			_waiting_node = node_id
			_waiting_pin = "exec"
			play_dialogue.emit(str(_node_field(node, "entry", "")))
		"skill_check":
			_waiting_node = node_id
			_waiting_pin = "success"
			skill_check.emit(str(_node_field(node, "skill", "")), str(_node_field(node, "difficulty", "regular")))
		"change_transition":
			change_transition.emit(str(_node_field(node, "transition_id", "")))
			_finish()
		"leave_scene":
			leave_scene.emit()
			_finish()
		"end":
			_finish()
		_:
			_advance(node_id, "exec")


func _advance(node_id: String, pin: String) -> void:
	var next: String = _graph.exec_target(node_id, pin)
	if next.is_empty():
		_finish()
		return
	_exec(next)


func _finish() -> void:
	_running = false
	_waiting_node = ""
	_waiting_pin = ""
	_object_mode = false
	_object_actions = []
	_object_index = 0
	_object_pending_action = {}
	finished.emit()


func _find_type(type: String) -> Dictionary:
	for node in _graph.nodes:
		if node is Dictionary and str(node.get("type", "")) == type:
			return node
	return {}


func _node_field(node: Dictionary, key: String, fallback):
	if node.has(key):
		return node[key]
	var nested = node.get("data", {})
	if nested is Dictionary and nested.has(key):
		return nested[key]
	return fallback


func _text_for(node: Dictionary) -> String:
	var edge: Dictionary = _graph.data_edge(str(node.get("id", "")), "text")
	if not edge.is_empty():
		return str(_input_value(node, "text"))
	var table_id := str(_node_field(node, "table", ""))
	if not table_id.is_empty():
		return _eval_table(table_id)
	return str(_node_field(node, "text", ""))


func _apply_effects(node: Dictionary) -> void:
	var effects = _node_field(node, "effects", [])
	if effects is Array and not effects.is_empty():
		GameState.apply_effects(effects)
		return
	GameState.apply_effects([[
		str(_node_field(node, "kind", "flag")),
		str(_node_field(node, "name", "")),
		str(_node_field(node, "op", "set")),
		_node_field(node, "value", true),
	]])


func _eval_table(table_id: String) -> String:
	var tables: Dictionary = context.get("state_tables", {})
	var rows: Array = tables.get(table_id, [])
	return StateTableScript.evaluate(rows, context)


# ---------- 数据引脚 ----------

func _input_value(node: Dictionary, pin: String):
	var edge: Dictionary = _graph.data_edge(str(node.get("id", "")), pin)
	if edge.is_empty():
		return _node_field(node, pin, "")
	var source: Dictionary = _graph.get_node(str(edge.get("from", "")))
	if source.is_empty():
		return ""
	return _eval_output(source, str(edge.get("from_pin", "")))


func _eval_output(node: Dictionary, pin: String):
	var type := str(node.get("type", ""))
	match type:
		"get_state_text":
			var table_id := str(_input_value(node, "table"))
			if table_id.is_empty():
				table_id = str(_node_field(node, "table", ""))
			return _eval_table(table_id)
		"literal":
			return _node_field(node, "value", "")
		"function_entry":
			if not _frame_args.is_empty():
				return _frame_args[-1].get(pin, "")
			return ""
		"function_call":
			return _call_function(node, pin)
		_:
			return _node_field(node, pin, "")


func _call_function(node: Dictionary, pin: String) -> String:
	var function_id := str(_node_field(node, "function", ""))
	var functions: Dictionary = context.get("functions", {})
	if not functions.has(function_id):
		return ""
	var function: Dictionary = functions[function_id]
	var args := {}
	for input_def in function.get("inputs", []):
		var input_name := str(input_def.get("name", ""))
		args[input_name] = _input_value(node, input_name)
	var result := _eval_function(function_id, args)
	return str(result.get(pin, ""))


func _eval_function(function_id: String, args: Dictionary) -> Dictionary:
	if _call_depth > 16:
		return {}
	var functions: Dictionary = context.get("functions", {})
	if not functions.has(function_id):
		return {}
	var function: Dictionary = functions[function_id]
	var old_graph = _graph
	_graph = GraphScript.from_dict(function.get("graph", {}))
	_frame_args.append(args)
	_call_depth += 1

	var return_node: Dictionary = _find_type("function_return")
	var out := {}
	for output_def in function.get("outputs", []):
		var output_name := str(output_def.get("name", ""))
		out[output_name] = _input_value(return_node, output_name) if not return_node.is_empty() else ""

	_call_depth -= 1
	_frame_args.pop_back()
	_graph = old_graph
	return out
