class_name DialogueValidator
extends RefCounted

const VAR_TYPES := ["bool", "flag", "num", "str"]
const CONDITION_TYPES := ["bool", "flag", "num", "str", "unlocked", "skill", "stat"]


static func _normalize_var_type(type: String) -> String:
	return "bool" if type == "flag" else type
const COMPARE_OPS := ["==", "!=", ">", "<", ">=", "<="]
const MUTATE_OPS := ["set", "add", "toggle"]
const CHECK_DIFFICULTIES := ["regular", "hard", "extreme"]

static func validate(g: DialogueGraph) -> Array:
	var issues: Array = []
	var seen_names: Dictionary = {}
	var seen_endings: Dictionary = {}
	var var_types: Dictionary = {}
	var refs: Dictionary = {}   # 被引用的 DialogueName -> true

	# 1) 名字/结局 id 唯一性 + 状态表达式
	for i in g.nodes.size():
		var n: String = g.get_name_at(i)
		if n.is_empty():
			_add(issues, "error", "empty_name", i, "DialogueName 为空")
		elif seen_names.has(n):
			_add(issues, "error", "duplicate_name", i, "DialogueName 重复: " + n)
		else:
			seen_names[n] = i

		var ending: Dictionary = g.ending_of(i)
		if not ending.is_empty():
			var eid := str(ending.get("id", ""))
			if eid.is_empty():
				_add(issues, "warning", "ending_no_id", i, "结局缺少 id")
			elif seen_endings.has(eid):
				_add(issues, "warning", "duplicate_ending_id", i, "结局 id 重复: " + eid)
			else:
				seen_endings[eid] = i

		if g.has_choices(i) and not g.links_of(i).is_empty():
			_add(issues, "error", "links_and_choices", i, "分支节点同时设置了 links，会被跳过")

		if g.has_check(i):
			_check_check(g, i, g.check_of(i), issues)
			if g.has_choices(i):
				_add(issues, "warning", "check_and_choices", i, "节点检定会先执行，选项不会显示")
			if not g.ending_of(i).is_empty():
				_add(issues, "warning", "check_and_ending", i, "结局节点上的检定不会执行")

		_check_state_exprs(g.nodes[i].get("set", []), "set", i, issues, var_types)
		_check_choices(g, i, issues, var_types)
		var explore = g.nodes[i].get("explore", {})
		if explore is Dictionary and not explore.is_empty():
			_check_explore_conditions(g, i, explore, issues, var_types)

	# 2) 悬空链接 + 引用收集
	for i in g.nodes.size():
		var n := g.get_name_at(i)
		for e in g.edges_of(i):
			refs[e.target] = true
			if str(e.get("kind", "")) in ["explore", "explore_default"]:
				continue
			if g.index_of(e.target) == -1:
				_add(issues, "error", "dangling_link", i,
					"%s 指向不存在的节点 %s" % [n, e.target])
		_check_explore_links(g, i, issues, refs)

	# 3) 结局节点不该有出口
	for i in g.nodes.size():
		if not g.ending_of(i).is_empty() and not g.edges_of(i).is_empty():
			_add(issues, "error", "ending_has_exit", i, "结局节点仍挂着出口")
		if not g.ending_of(i).is_empty() and g.has_choices(i):
			_add(issues, "error", "ending_has_choices", i, "结局节点不能有选项")

	# 4) 从入口（第 0 个节点）可达性
	var reachable := {}
	if g.nodes.size() > 0:
		var queue: Array[int] = [0]
		while not queue.is_empty():
			var cur: int = queue.pop_front()
			if reachable.has(cur):
				continue
			reachable[cur] = true
			for e in g.edges_of(cur):
				var to := g.index_of(e.target)
				if to >= 0 and not reachable.has(to):
					queue.append(to)
	for i in g.nodes.size():
		if not reachable.has(i):
			_add(issues, "warning", "unreachable", i,
				"从入口不可达: " + g.get_name_at(i))

	return issues

static func _check_choices(g: DialogueGraph, i: int, issues: Array, var_types: Dictionary) -> void:
	if not g.has_choices(i):
		return
	var choices: Array = g.nodes[i]["choices"]
	var all_gated := true
	var all_dead := true
	for ci in choices.size():
		var c: Dictionary = choices[ci]
		if str(c.get("text", "")).strip_edges().is_empty():
			_add(issues, "error", "choice_no_text", i, "选项 %d 缺少文案" % (ci + 1))
		if c.has("if") and c["if"] is Array and not c["if"].is_empty():
			_check_if(c["if"], i, issues, var_types)
		else:
			all_gated = false
		var cc := g.check_of_choice(i, ci)
		if not cc.is_empty():
			_check_check(g, i, cc, issues)
			if not g.check_target_of_choice(i, ci, "success").is_empty() \
					or not g.check_target_of_choice(i, ci, "failure").is_empty():
				all_dead = false
		else:
			var t = c.get("links", "")
			if t != null and str(t) != "":
				all_dead = false
		_check_state_exprs(c.get("set", []), "set", i, issues, var_types)
	if all_gated and all_dead:
		_add(issues, "warning", "softlock_choices", i,
			"所有选项都带 if 且没有回退 links，可能软锁")

static func _check_explore_conditions(g: DialogueGraph, i: int, explore: Dictionary, issues: Array, var_types: Dictionary) -> void:
	if g.nodes[i].has("wait"):
		_add(issues, "error", "explore_and_wait", i, "节点同时配置了 wait 和 explore")
	if g.has_choices(i):
		_add(issues, "error", "explore_and_choices", i, "explore 节点不能同时配置 choices")
	if not g.ending_of(i).is_empty():
		_add(issues, "error", "explore_and_ending", i, "explore 节点不能同时配置 ending")
	if g.has_check(i):
		_add(issues, "warning", "explore_and_check", i, "节点检定会先执行，explore 可能不会触发")
	var exits = explore.get("exits", [])
	if not (exits is Array):
		_add(issues, "error", "explore_bad_exits", i, "explore.exits 必须是数组")
		return
	var ids: Dictionary = {}
	for ei in exits.size():
		var ex = exits[ei]
		if not (ex is Dictionary):
			_add(issues, "error", "explore_bad_exit", i, "探索出口 %d 必须是对象" % (ei + 1))
			continue
		var eid := str(ex.get("id", "")).strip_edges()
		if not eid.is_empty():
			if ids.has(eid):
				_add(issues, "warning", "explore_duplicate_id", i, "探索出口 id 重复: " + eid)
			ids[eid] = true
		var conds = ex.get("if", [])
		if not (conds is Array):
			_add(issues, "error", "explore_bad_if", i, "探索出口 %d 的 if 必须是数组" % (ei + 1))
		elif conds.is_empty():
			_add(issues, "warning", "explore_exit_no_condition", i,
				"探索出口 %d 没有条件，进入探索时会立即触发" % (ei + 1))
		else:
			_check_if(conds, i, issues, var_types)


static func _check_explore_links(g: DialogueGraph, i: int, issues: Array, refs: Dictionary) -> void:
	var explore = g.nodes[i].get("explore", {})
	if not (explore is Dictionary) or explore.is_empty():
		return
	var exits = explore.get("exits", [])
	if exits is Array:
		for ei in exits.size():
			var ex = exits[ei]
			if not (ex is Dictionary):
				continue
			var link := str(ex.get("links", "")).strip_edges()
			if link.is_empty():
				_add(issues, "error", "explore_exit_no_link", i,
					"探索出口 %d 缺少 links" % (ei + 1))
				continue
			refs[link] = true
			if g.index_of(link) == -1:
				_add(issues, "error", "explore_exit_missing", i,
					"探索出口 %d 指向不存在的节点 %s" % [ei + 1, link])
	var default_link := str(explore.get("default_link", "")).strip_edges()
	if not default_link.is_empty():
		refs[default_link] = true
		if g.index_of(default_link) == -1:
			_add(issues, "error", "explore_default_missing", i,
				"默认出口指向不存在的节点 " + default_link)


static func _check_check(g: DialogueGraph, i: int, check: Dictionary, issues: Array) -> void:
	if str(check.get("skill", "")).strip_edges().is_empty():
		_add(issues, "error", "check_no_skill", i, "检定缺少技能名")
	if not CHECK_DIFFICULTIES.has(str(check.get("difficulty", "regular"))):
		_add(issues, "error", "check_bad_difficulty", i, "检定难度非法: " + str(check.get("difficulty")))
	if g.check_target(i, "success").is_empty() and g.check_target(i, "failure").is_empty():
		if g.has_check(i) and g.links_of(i).is_empty():
			_add(issues, "warning", "check_no_exit", i, "节点检定没有成功/失败目标，也没有 links 回退")


static func _check_state_exprs(exprs, ctx: String, node_index: int, issues: Array, var_types: Dictionary) -> void:
	if exprs == null:
		return
	if not (exprs is Array):
		_add(issues, "error", "bad_state_expr", node_index, ctx + " 必须是数组")
		return
	for ex in exprs:
		if not (ex is Array) or ex.size() < 3 or not VAR_TYPES.has(str(ex[0])) or not MUTATE_OPS.has(str(ex[2])):
			_add(issues, "error", "bad_state_expr", node_index, ctx + " 表达式非法: " + str(ex))
			continue
		if str(ex[2]) != "toggle" and ex.size() < 4:
			_add(issues, "error", "bad_state_expr", node_index, ctx + " 缺少值: " + str(ex))
		var vn := str(ex[1])
		var vt := _normalize_var_type(str(ex[0]))
		if var_types.has(vn) and var_types[vn] != vt:
			_add(issues, "warning", "var_type_conflict", node_index,
				"变量 %s 类型不一致: %s vs %s" % [vn, var_types[vn], vt])
		var_types[vn] = vt

static func _check_if(conds, node_index: int, issues: Array, var_types: Dictionary) -> void:
	if not (conds is Array):
		_add(issues, "error", "bad_if", node_index, "if 必须是数组")
		return
	for c in conds:
		if not (c is Array) or c.size() < 4 or not CONDITION_TYPES.has(str(c[0])) or not COMPARE_OPS.has(str(c[2])):
			_add(issues, "error", "bad_if", node_index, "if 条件非法: " + str(c))
			continue
		var vn := str(c[1])
		var vt := _normalize_var_type(str(c[0]))
		if not VAR_TYPES.has(vt):
			continue  # skill/stat 读角色卡，不参与 GameState 变量类型表
		if var_types.has(vn) and var_types[vn] != vt:
			_add(issues, "warning", "var_type_conflict", node_index,
				"变量 %s 类型不一致: %s vs %s" % [vn, var_types[vn], vt])
		var_types[vn] = vt

static func _add(issues: Array, level: String, code: String, idx: int, msg: String) -> void:
	issues.append({"level": level, "code": code, "node_index": idx, "message": msg})
