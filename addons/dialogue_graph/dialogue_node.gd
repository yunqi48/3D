class_name DialogueGraphNode
extends GraphNode

const DEF_COLOR := Color("9aa0a6")
const CHOICE_COLOR := Color("e0a44c")
const DEAD_COLOR := Color("c05050")
const OK_COLOR := Color("7fd88f")
const FAIL_COLOR := Color("ff6b6b")
const WAIT_COLOR := Color("b48cff")

var graph: DialogueGraph
var node_index := -1

func setup(g: DialogueGraph, idx: int) -> void:
	graph = g
	node_index = idx
	name = "N_%d" % idx
	refresh()

func refresh() -> void:
	var d: Dictionary = graph.nodes[node_index]
	var attrs: Dictionary = d.get("attributes", {})
	var pid := int(attrs.get("pid", -1))
	var speaker := str(attrs.get("name", "")).strip_edges()
	if speaker.is_empty():
		speaker = CharacterDB.name_for(pid).strip_edges()
	if speaker.is_empty():
		speaker = "旁白"
	title = "%s  ·  %s" % [graph.get_name_at(node_index), speaker]
	add_theme_color_override("title_color", CharacterDB.color_for(pid))

	for c in get_children():
		remove_child(c)
		c.queue_free()

	# 第 0 行 = 正文行，左侧输入口
	var body := Label.new()
	body.text = _preview(str(d.get("content", "")))
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(280, 0)
	add_child(body)

	# 第 1..n 行 = 输出口；终点行有标签但没有右侧端口
	var rows := _output_rows()
	for r in rows:
		var l := Label.new()
		l.text = r.label
		l.add_theme_color_override("font_color", r.color)
		add_child(l)

	clear_all_slots()
	set_slot(0, true, 0, DEF_COLOR, false, 0, Color())
	for i in rows.size():
		set_slot(i + 1, false, 0, Color(), rows[i].port, 0, rows[i].color)

func _output_rows() -> Array:
	var d: Dictionary = graph.nodes[node_index]
	# 节点级检定（被动）：两个出口
	if graph.has_check(node_index):
		var s := graph.check_target(node_index, "success")
		var f := graph.check_target(node_index, "failure")
		return [
			{"label": "✓ 成功→ " + ("未连接" if s.is_empty() else s), "color": OK_COLOR, "port": true, "outcome": "success"},
			{"label": "✗ 失败→ " + ("未连接" if f.is_empty() else f), "color": FAIL_COLOR, "port": true, "outcome": "failure"},
		]
	if graph.has_choices(node_index):
		var rows: Array = []
		var choices: Array = d.get("choices", [])
		for ci in choices.size():
			var t := str(choices[ci].get("text", ""))
			var cc := graph.check_of_choice(node_index, ci)
			if not cc.is_empty():
				var cs := graph.check_target_of_choice(node_index, ci, "success")
				var cf := graph.check_target_of_choice(node_index, ci, "failure")
				rows.append({"label": "选项%d ✓→ %s" % [ci + 1, "未连接" if cs.is_empty() else cs],
					"color": OK_COLOR, "port": true, "choice_index": ci, "outcome": "success"})
				rows.append({"label": "选项%d ✗→ %s" % [ci + 1, "未连接" if cf.is_empty() else cf],
					"color": FAIL_COLOR, "port": true, "choice_index": ci, "outcome": "failure"})
			else:
				rows.append({"label": "选项%d：%s" % [ci + 1, _short(t, 12)],
					"color": CHOICE_COLOR, "port": true, "choice_index": ci})
		return rows
	# 结局节点是真正的终点；其余节点即使是新建/未连接，也保留「下一条」输出口，
	# 否则新建节点只有输入口，没法继续连线。
	var is_ending := not graph.ending_of(node_index).is_empty()
	if is_ending:
		return [{"label": "■ 结局", "color": DEAD_COLOR, "port": false}]
	# 自动探索：每个条件出口一个输出口；兜底出口只显示，不可拖线。
	var explore := graph.explore_of(node_index)
	if not explore.is_empty():
		var explore_rows: Array = []
		var exits := graph.explore_exits_of(node_index)
		for ei in exits.size():
			var ex = exits[ei]
			var cond := ""
			if ex is Dictionary:
				cond = _short(_cond_summary(ex.get("if", [])), 24)
			var target := graph.explore_exit_links(node_index, ei)
			explore_rows.append({
				"label": "探索%d [%s] → %s" % [ei + 1, cond, "未连接（拖线）" if target.is_empty() else target],
				"color": WAIT_COLOR,
				"port": true,
				"exit_index": ei,
			})
		var dflt := graph.explore_default_link(node_index)
		explore_rows.append({
			"label": "兜底 → " + ("未配置" if dflt.is_empty() else dflt),
			"color": DEF_COLOR,
			"port": false,
			"exit_index": -1,
		})
		return explore_rows
	# 等待分支：每个分支一个输出口，可直接拖线到后续对话。
	var waits := graph.wait_branches_of(node_index)
	if not waits.is_empty():
		var wait_rows: Array = []
		for bi in waits.size():
			var wt := graph.wait_branch_links(node_index, bi)
			var cond := _short(_cond_summary(waits[bi].get("if", [])), 28)
			wait_rows.append({
				"label": "等待%d [%s] → %s" % [bi + 1, cond, "未连接（拖线）" if wt.is_empty() else wt],
				"color": WAIT_COLOR,
				"port": true,
				"branch_index": bi,
			})
		return wait_rows
	var target := graph.links_of(node_index)
	if target.is_empty():
		return [{"label": "→ 未连接（拖线到这里）", "color": DEF_COLOR, "port": true}]
	return [{"label": "→ " + target, "color": DEF_COLOR, "port": true}]

func _preview(s: String, max_len := 48) -> String:
	s = s.replace("\n", " ")
	if s.length() <= max_len:
		return s
	return s.substr(0, max_len) + "…"

func _short(s: String, n: int) -> String:
	return s if s.length() <= n else s.substr(0, n) + "…"

func _cond_summary(conds) -> String:
	if not (conds is Array) or conds.is_empty():
		return "无条件"
	var parts: Array = []
	for c in conds:
		if c is Array and c.size() >= 4:
			parts.append("%s %s %s" % [str(c[1]), str(c[2]), str(c[3])])
	if parts.is_empty():
		return "无条件"
	return " 且 ".join(parts)
