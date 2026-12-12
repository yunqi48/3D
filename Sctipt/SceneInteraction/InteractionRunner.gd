class_name InteractionRunner
extends Node

## 场景交互图解释器。执行流走 exec 引脚；数据引脚按拉取方式求值。
## 对话/检定是异步节点：发出信号后等待 resume_* 再继续。

const GraphScript = preload("res://Sctipt/SceneInteraction/SceneInteractionGraph.gd")
const StateTableScript = preload("res://Sctipt/SceneInteraction/StateTable.gd")
## 物件 content 与状态文本之间的停顿（秒）。
## 只在实际场景树里生效；headless 测试里 runner 不在树中，会同步执行，便于断言。
const OBJECT_TEXT_HOLD := 1.0

signal show_text(text: String)
signal play_dialogue(entry: String)
## 带对话文件路径的独立对话（探索/多文件场景）。
signal play_dialogue_file(path: String, entry: String)
signal skill_check(skill: String, difficulty: String)
signal unlock_hotspot(hotspot_id: String)
signal change_transition(transition_id: String)
signal leave_scene
signal finished
## 运行终止（自然结束 / 取消 / 转场 / 启动失败）时发出，带本次 run_id 与原因。
signal terminated(run_id: int, reason: String)

var data: Dictionary = {}
var context: Dictionary = {}
var run_id := 0
var end_reason := ""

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
## 运行代次：run/cancel/finish 时递增，await 恢复后用于丢弃过期流程。
var _run_token := 0


func setup(interaction_data: Dictionary, ctx: Dictionary) -> void:
	data = interaction_data
	context = ctx
	context["state_tables"] = data.get("state_tables", {})
	context["functions"] = data.get("functions", {})


## 运行一张技能图。context 需要 target_id / skill / vars / sheet / unlocked。
func run_skill_graph(graph_data: Dictionary, ctx: Dictionary) -> bool:
	if _running:
		return false
	_graph = GraphScript.from_dict(graph_data)
	# 不能深拷贝：context.vars 必须继续指向 GameState.vars，context.sheet 也要保留引用。
	context = ctx
	_hotspot_id = str(context.get("target_id", "skill"))
	_running = true
	run_id += 1
	_run_token += 1
	_call_depth = 0
	_object_mode = false
	_object_actions = []
	_object_index = 0
	_object_pending_action = {}
	_waiting_node = ""
	_waiting_pin = ""
	_frame_args = []
	end_reason = ""
	var event_node: Dictionary = _find_type("hotspot_event")
	if event_node.is_empty():
		_finish("start_failed")
		return false
	_exec(str(event_node.get("id", "")))
	return true


func run(hotspot_id: String) -> bool:
	if _running:
		Debug.narrative("interaction", "run 忽略 %s：上一个交互仍在运行" % hotspot_id)
		return false
	var hotspots: Dictionary = data.get("hotspots", {})
	var hotspot: Dictionary = hotspots.get(hotspot_id, {})
	var mode := str(hotspot.get("mode", ""))
	var states = hotspot.get("states", [])
	var graph_data: Dictionary = hotspot.get("graph", {})
	Debug.narrative("interaction", "run %s mode=%s states=%s graph_nodes=%s" % [
		hotspot_id, mode, str(states.size() if states is Array else 0),
		str(graph_data.get("nodes", []).size() if graph_data.get("nodes", []) is Array else 0)])
	_hotspot_id = hotspot_id
	_running = true
	_run_token += 1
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
	# 固定顺序：先显示物件 content（通用交互文本），再显示命中的状态文本。
	# 两者相同时只显示一次，避免重复。
	var content := str(hotspot.get("content", "")).strip_edges()
	if content.is_empty():
		content = str(hotspot.get("description", "")).strip_edges()
	var state_text := str(row.get("text", row.get("default", ""))).strip_edges()
	var actions = row.get("actions", [])
	Debug.narrative("interaction", "object %s content=\"%s\" state=\"%s\" actions=%d" % [
		_hotspot_id, content.replace("\n", " ").left(50),
		state_text.replace("\n", " ").left(50), actions.size() if actions is Array else 0])
	_object_actions = actions if actions is Array else []
	_object_index = 0

	# 先显示物件 content，再显示命中的状态文本；两者相同则只显示一次。
	# 真实游戏里中间/动作前各停顿一段时间，让玩家能读到文本。
	var token := _run_token
	var shown := false
	if not content.is_empty():
		show_text.emit(content)
		shown = true
	if not state_text.is_empty() and state_text != content:
		if shown and is_inside_tree():
			await get_tree().create_timer(OBJECT_TEXT_HOLD).timeout
			if not _running or token != _run_token:
				return
		show_text.emit(state_text)
		shown = true
	if shown and is_inside_tree():
		await get_tree().create_timer(OBJECT_TEXT_HOLD).timeout
		if not _running or token != _run_token:
			return
	_run_next_action()


func _run_next_action() -> void:
	if not _running:
		return
	while _object_index < _object_actions.size():
		var action = _object_actions[_object_index]
		if not (action is Dictionary):
			_object_index += 1
			continue
		var type := str(action.get("type", ""))
		Debug.narrative("interaction", "action %s %s" % [type, JSON.stringify(action)])
		match type:
			"show_text":
				var shown_text := str(action.get("text", ""))
				if not shown_text.is_empty():
					show_text.emit(shown_text)
				_object_index += 1
			"set_flag":
				var var_name := str(action.get("name", "")).strip_edges()
				if var_name.is_empty():
					Debug.narrative("interaction", "set_flag 变量名为空，已跳过 %s" % JSON.stringify(action))
					push_warning("[InteractionRunner] set_flag 变量名为空，已跳过: " + JSON.stringify(action))
				else:
					GameState.apply_effects([[
						str(action.get("kind", "bool")),
						var_name,
						str(action.get("op", "set")),
						action.get("value", true),
					]])
				_object_index += 1
			"unlock_hotspot":
				unlock_hotspot.emit(str(action.get("hotspot", action.get("id", ""))))
				_object_index += 1
			"play_dialogue":
				var entry := str(action.get("entry", ""))
				var path := str(action.get("path", "")).strip_edges()
				if path.is_empty():
					play_dialogue.emit(entry)
				else:
					play_dialogue_file.emit(path, entry)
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
	Debug.narrative("interaction", "resume_dialogue %s object_mode=%s" % [_hotspot_id, str(_object_mode)])
	if _object_mode:
		_object_index += 1
		_run_next_action()
		return
	_resume("exec")


## 外部取消：对话被结局/转场/新对话中断时，由桥接层调用。
## 与自然结束共用 _finish()，保证图模式和物件模式的生命周期一致。
func cancel(reason := "cancelled") -> void:
	Debug.narrative("interaction", "cancel %s reason=%s" % [_hotspot_id, reason])
	_finish(reason)


func resume_check(success: bool) -> void:
	Debug.narrative("interaction", "resume_check %s success=%s" % [_hotspot_id, str(success)])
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
	Debug.narrative("interaction", "exec %s type=%s" % [node_id, type])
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
			var entry := str(_node_field(node, "entry", ""))
			var path := str(_node_field(node, "path", "")).strip_edges()
			if path.is_empty():
				play_dialogue.emit(entry)
			else:
				play_dialogue_file.emit(path, entry)
		"skill_check":
			_waiting_node = node_id
			_waiting_pin = "success"
			skill_check.emit(str(_node_field(node, "skill", "")), str(_node_field(node, "difficulty", "regular")))
		"change_transition":
			change_transition.emit(str(_node_field(node, "transition_id", "")))
			_finish("transition")
		"leave_scene":
			leave_scene.emit()
			_finish("transition")
		"end":
			_finish()
		_:
			_advance(node_id, "exec")


func _advance(node_id: String, pin: String) -> void:
	var next: String = _graph.exec_target(node_id, pin)
	Debug.narrative("interaction", "advance %s pin=%s -> %s" % [
		node_id, pin, "(结束)" if next.is_empty() else next])
	if next.is_empty():
		_finish()
		return
	_exec(next)


func _finish(reason := "completed") -> void:
	# 幂等：自然结束、取消、切图失败可能重复调用，不能重复发 finished/terminated。
	if not _running and _waiting_node.is_empty() and not _object_mode and _object_actions.is_empty():
		return
	_running = false
	_run_token += 1
	_waiting_node = ""
	_waiting_pin = ""
	_object_mode = false
	_object_actions = []
	_object_index = 0
	_object_pending_action = {}
	end_reason = reason
	var rid := run_id
	Debug.narrative("interaction", "finish %s reason=%s" % [_hotspot_id, reason])
	terminated.emit(rid, reason)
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
	var var_name := str(_node_field(node, "name", "")).strip_edges()
	if var_name.is_empty():
		Debug.narrative("interaction", "set_flag 节点变量名为空，已跳过 %s" % str(node.get("id", "")))
		push_warning("[InteractionRunner] set_flag 节点变量名为空，已跳过")
		return
	GameState.apply_effects([[
		str(_node_field(node, "kind", "bool")),
		var_name,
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
