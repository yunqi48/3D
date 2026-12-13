class_name NarrativeInteractionValidator
extends RefCounted

## 物品/交互数据的基础结构校验：节点 ID、节点类型、连线目标、事件节点、条件格式。
## 不做运行时语义模拟，只保证图能稳定编辑和被解释器加载。

const ACTIONS := preload("res://addons/narrative_editor/Core/ActionRegistry.gd")
const CONDITION_TYPES := ["bool", "flag", "num", "str", "unlocked", "skill", "stat"]
const OPS := ["==", "!=", ">", "<", ">=", "<="]


static func validate(data: Dictionary) -> Array:
	var issues: Array = []
	if data.is_empty():
		_add(issues, "warning", "no_interaction_data", "", "没有交互数据")
		return issues

	var hotspots = data.get("hotspots", {})
	if hotspots is Dictionary:
		for hotspot_id in hotspots.keys():
			var hotspot = hotspots[hotspot_id]
			if not (hotspot is Dictionary):
				continue
			var target := "hotspot:" + str(hotspot_id)
			if hotspot.has("graph"):
				_validate_graph(hotspot.get("graph", {}), target, true, issues)
			var skill_graphs = hotspot.get("skill_graphs", {})
			if skill_graphs is Dictionary:
				for skill_id in skill_graphs.keys():
					_validate_graph(skill_graphs[skill_id],
						"%s/skill:%s" % [target, str(skill_id)], true, issues)

			var mode := str(hotspot.get("mode", ""))
			if mode == "object" and _node_count(hotspot.get("graph", {})) > 0:
				_add(issues, "warning", "mode_object_with_graph", target,
					"物件模式热点仍带有非空 graph，运行时不会执行")
			if mode == "graph" and _array_size(hotspot.get("states", [])) > 0:
				_add(issues, "warning", "mode_graph_with_states", target,
					"交互图模式热点仍带有非空 states，运行时不会执行")
			var states = hotspot.get("states", [])
			if states is Array:
				for i in states.size():
					var row = states[i]
					if row is Dictionary:
						_validate_conditions(row.get("if", []), "%s/state%d" % [target, i + 1], issues)
						var actions = row.get("actions", [])
						if actions is Array:
							for action in actions:
								for issue in ACTIONS.validate(action):
									_add(issues, str(issue.get("level", "error")),
										str(issue.get("code", "bad_action")),
										"%s/state%d" % [target, i + 1],
										str(issue.get("message", "")))

	var functions = data.get("functions", {})
	if functions is Dictionary:
		for function_id in functions.keys():
			var function = functions[function_id]
			if function is Dictionary and function.has("graph"):
				_validate_graph(function.get("graph", {}), "function:" + str(function_id), false, issues)

	var tables = data.get("state_tables", {})
	if tables is Dictionary:
		for table_id in tables.keys():
			var rows = tables[table_id]
			if not (rows is Array):
				_add(issues, "error", "bad_state_table", "table:" + str(table_id), "状态表必须是数组")
				continue
			for i in rows.size():
				var row = rows[i]
				if row is Dictionary:
					_validate_conditions(row.get("if", []), "table:%s/row%d" % [str(table_id), i + 1], issues)

	var top_skill_graphs = data.get("skill_graphs", {})
	if top_skill_graphs is Dictionary:
		for graph_id in top_skill_graphs.keys():
			_validate_graph(top_skill_graphs[graph_id],
				"skill_graph:" + str(graph_id), true, issues)

	return issues


static func _validate_graph(graph, target: String, require_event: bool, issues: Array) -> void:
	if not (graph is Dictionary):
		_add(issues, "error", "bad_graph", target, "graph 必须是对象")
		return
	var nodes = graph.get("nodes", [])
	if not (nodes is Array):
		_add(issues, "error", "bad_graph_nodes", target, "nodes 必须是数组")
		return
	var ids: Dictionary = {}
	var has_event := false
	for node in nodes:
		if not (node is Dictionary):
			_add(issues, "error", "bad_node", target, "节点必须是对象")
			continue
		var node_id := str(node.get("id", ""))
		var node_type := str(node.get("type", ""))
		if node_id.is_empty():
			_add(issues, "error", "empty_node_id", target, "节点缺少 id")
		elif ids.has(node_id):
			_add(issues, "error", "duplicate_node_id", target, "节点 id 重复: " + node_id)
		else:
			ids[node_id] = true
		if node_type.is_empty():
			_add(issues, "error", "empty_node_type", target + "/" + node_id, "节点缺少 type")
		if node_type == "hotspot_event":
			has_event = true
		if node_type == "function_call" and str(node.get("function", "")).is_empty():
			_add(issues, "warning", "function_call_no_target", target + "/" + node_id, "function_call 没有指定函数")
		if node_type == "change_transition" and str(node.get("transition_id", "")).strip_edges().is_empty():
			_add(issues, "warning", "transition_node_no_id", target + "/" + node_id,
				"场景切换节点没有指定 transition_id")
		match node_type:
			"set_flag":
				for item in ACTIONS.validate(node):
					_add(issues, str(item.get("level", "error")),
						str(item.get("code", "bad_action")),
						target + "/" + node_id, str(item.get("message", "")))
			"show_text":
				if str(node.get("text", "")).strip_edges().is_empty() \
						and str(node.get("table", "")).strip_edges().is_empty():
					_add(issues, "warning", "show_text_no_content",
						target + "/" + node_id, "show_text 没有 text 或 table")
			"skill_check":
				if str(node.get("skill", "")).strip_edges().is_empty():
					_add(issues, "error", "skill_check_no_skill",
						target + "/" + node_id, "skill_check 缺少 skill")
			"play_dialogue":
				if str(node.get("entry", "")).strip_edges().is_empty():
					_add(issues, "warning", "play_dialogue_no_entry",
						target + "/" + node_id, "play_dialogue 缺少 entry")
			"branch":
				var cond = node.get("condition", [])
				if not (cond is Array) or cond.is_empty():
					_add(issues, "warning", "branch_no_condition",
						target + "/" + node_id, "branch 缺少 condition")

	var edges = graph.get("edges", [])
	if not (edges is Array):
		_add(issues, "error", "bad_graph_edges", target, "edges 必须是数组")
		return
	for edge in edges:
		if not (edge is Dictionary):
			_add(issues, "error", "bad_edge", target, "连线必须是对象")
			continue
		var from_id := str(edge.get("from", ""))
		var to_id := str(edge.get("to", ""))
		if not ids.has(from_id):
			_add(issues, "error", "dangling_edge_from", target, "连线起点不存在: " + from_id)
		if not ids.has(to_id):
			_add(issues, "error", "dangling_edge_to", target, "连线终点不存在: " + to_id)

	if require_event and not has_event:
		_add(issues, "warning", "no_event_node", target, "热点交互图没有 hotspot_event 节点")


static func _validate_conditions(conds, target: String, issues: Array) -> void:
	if not (conds is Array):
		_add(issues, "error", "bad_condition", target, "条件必须是数组")
		return
	for cond in conds:
		if not (cond is Array) or cond.size() < 4:
			_add(issues, "error", "bad_condition", target, "条件格式非法: " + str(cond))
			continue
		if not CONDITION_TYPES.has(str(cond[0])):
			_add(issues, "error", "bad_condition_type", target, "条件类型非法: " + str(cond[0]))
		if not OPS.has(str(cond[2])):
			_add(issues, "error", "bad_condition_op", target, "条件运算符非法: " + str(cond[2]))


static func _node_count(graph) -> int:
	if graph is Dictionary:
		var nodes = graph.get("nodes", [])
		if nodes is Array:
			return nodes.size()
	return 0


static func _array_size(value) -> int:
	return value.size() if value is Array else 0


## 校验交互数据里引用的 transition_id 是否都存在于场景转场表。
## 覆盖：状态动作、热点图、热点技能图、顶层技能图。
static func validate_transition_refs(data: Dictionary, known_ids: Array) -> Array:
	var issues: Array = []
	if not (data is Dictionary):
		return issues
	var known := {}
	for id in known_ids:
		known[str(id)] = true

	var hotspots = data.get("hotspots", {})
	if hotspots is Dictionary:
		for hotspot_id in hotspots.keys():
			var hs = hotspots[hotspot_id]
			if not (hs is Dictionary):
				continue
			var states = hs.get("states", [])
			if states is Array:
				for row in states:
					if not (row is Dictionary):
						continue
					var actions = row.get("actions", [])
					if not (actions is Array):
						continue
					for action in actions:
						if action is Dictionary and str(action.get("type", "")) == "change_transition":
							_check_transition(str(action.get("transition_id", "")),
								"hotspot:%s/action" % hotspot_id, "action", known, issues)
			_collect_graph_transitions(hs.get("graph", {}),
				"hotspot:%s/graph" % hotspot_id, known, issues)
			var skill_graphs = hs.get("skill_graphs", {})
			if skill_graphs is Dictionary:
				for skill_id in skill_graphs.keys():
					_collect_graph_transitions(skill_graphs[skill_id],
						"hotspot:%s/skill:%s" % [hotspot_id, str(skill_id)], known, issues)

	var top = data.get("skill_graphs", {})
	if top is Dictionary:
		for graph_id in top.keys():
			_collect_graph_transitions(top[graph_id],
				"skill_graph:" + str(graph_id), known, issues)
	return issues


static func _collect_graph_transitions(graph, target: String, known: Dictionary, issues: Array) -> void:
	if not (graph is Dictionary):
		return
	var nodes = graph.get("nodes", [])
	if not (nodes is Array):
		return
	for node in nodes:
		if node is Dictionary and str(node.get("type", "")) == "change_transition":
			_check_transition(str(node.get("transition_id", "")),
				target, "node", known, issues)


static func _check_transition(transition_id: String, target: String, kind: String,
		known: Dictionary, issues: Array) -> void:
	var id := transition_id.strip_edges()
	if id.is_empty():
		return
	if known.has(id):
		return
	var code := "unknown_transition_node" if kind == "node" else "unknown_transition_action"
	_add(issues, "error", code, target, "引用了不存在的转场: " + id)


static func _add(issues: Array, level: String, code: String, target: String, message: String) -> void:
	issues.append({
		"level": level,
		"code": code,
		"domain": "interaction",
		"target": target,
		"message": message,
	})
