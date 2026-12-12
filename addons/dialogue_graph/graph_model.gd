class_name DialogueGraph
extends RefCounted

const LAYOUT_KEY := "_editor"

var nodes: Array = []
var _index_by_name: Dictionary = {}

static func from_array(data: Array) -> DialogueGraph:
	var g := DialogueGraph.new()
	g.nodes = data.duplicate(true)
	g.rebuild_index()
	return g

static func empty() -> DialogueGraph:
	return from_array([])

func rebuild_index() -> void:
	_index_by_name.clear()
	for i in nodes.size():
		var n := get_name_at(i)
		if not n.is_empty():
			_index_by_name[n] = i

func get_name_at(i: int) -> String:
	if i < 0 or i >= nodes.size():
		return ""
	return str(nodes[i].get("DialogueName", ""))

func index_of(name: String) -> int:
	return int(_index_by_name.get(name, -1))

func get_node_by_name(name: String) -> Dictionary:
	var i := index_of(name)
	return nodes[i] if i >= 0 else {}

func has_choices(i: int) -> bool:
	if i < 0 or i >= nodes.size():
		return false
	var c = nodes[i].get("choices", [])
	return c is Array and not c.is_empty()

func links_of(i: int) -> String:
	if i < 0 or i >= nodes.size():
		return ""
	var l = nodes[i].get("links", "")
	return "" if l == null else str(l)


## 等待分支（只读视图）：旧 wait.if 视为一个分支，不在这里改写数据。
func wait_branches_of(i: int) -> Array:
	if i < 0 or i >= nodes.size():
		return []
	var wait = nodes[i].get("wait", {})
	if not (wait is Dictionary) or wait.is_empty():
		return []
	var branches = wait.get("branches", [])
	if branches is Array and not branches.is_empty():
		var out: Array = []
		for b in branches:
			if b is Dictionary:
				out.append(b)
		return out
	if wait.has("if"):
		return [{"if": wait.get("if", []), "links": wait.get("links", "")}]
	return []


## 分支的后续目标；留空时回退到节点 links（与运行时一致）。
func wait_branch_links(i: int, branch_index: int) -> String:
	var branches := wait_branches_of(i)
	if branch_index < 0 or branch_index >= branches.size():
		return ""
	var t = branches[branch_index].get("links", "")
	if t == null or str(t).is_empty():
		return links_of(i)
	return str(t)


## 连线 / 输入框写回：旧 wait.if 会迁移成 wait.branches。
func set_wait_branch_links(i: int, branch_index: int, target: String) -> void:
	if i < 0 or i >= nodes.size():
		return
	var wait = nodes[i].get("wait", {})
	if not (wait is Dictionary):
		wait = {}
	var branches = wait.get("branches", [])
	if not (branches is Array) or branches.is_empty():
		var legacy: Array = []
		if wait.has("if"):
			legacy.append({"if": wait.get("if", []), "links": wait.get("links", "")})
		branches = legacy
	if branch_index < 0 or branch_index >= branches.size():
		return
	var branch = branches[branch_index]
	if not (branch is Dictionary):
		return
	branch["links"] = null if target.is_empty() else target
	wait.erase("if")
	wait.erase("links")
	wait["branches"] = branches
	nodes[i]["wait"] = wait


## ---------- 探索等待（explore） ----------

func explore_of(i: int) -> Dictionary:
	if i < 0 or i >= nodes.size():
		return {}
	var explore = nodes[i].get("explore", {})
	return explore if explore is Dictionary else {}


func explore_exits_of(i: int) -> Array:
	var explore := explore_of(i)
	var exits = explore.get("exits", [])
	return exits if exits is Array else []


func explore_exit_links(i: int, exit_index: int) -> String:
	var exits := explore_exits_of(i)
	if exit_index < 0 or exit_index >= exits.size():
		return ""
	var exit = exits[exit_index]
	if not (exit is Dictionary):
		return ""
	var t = exit.get("links", "")
	return "" if t == null else str(t)


func set_explore_exit_links(i: int, exit_index: int, target: String) -> void:
	var exits := explore_exits_of(i)
	if exit_index < 0 or exit_index >= exits.size():
		return
	var exit = exits[exit_index]
	if not (exit is Dictionary):
		return
	exit["links"] = null if target.is_empty() else target
	var explore := explore_of(i)
	explore["exits"] = exits
	nodes[i]["explore"] = explore


func explore_default_link(i: int) -> String:
	var t = explore_of(i).get("default_link", "")
	return "" if t == null else str(t)


func set_explore_default_link(i: int, target: String) -> void:
	var explore := explore_of(i)
	explore["default_link"] = null if target.is_empty() else target
	nodes[i]["explore"] = explore


func check_of(i: int) -> Dictionary:
	if i < 0 or i >= nodes.size():
		return {}
	var c = nodes[i].get("check", {})
	return c if c is Dictionary and not c.is_empty() else {}


func has_check(i: int) -> bool:
	return not check_of(i).is_empty()


func check_target(i: int, outcome: String) -> String:
	var c := check_of(i)
	if c.is_empty():
		return ""
	var t = c.get(outcome, "")
	return "" if t == null else str(t)


func set_check_target(i: int, outcome: String, target: String) -> void:
	if i < 0 or i >= nodes.size() or not nodes[i].get("check") is Dictionary:
		return
	var c: Dictionary = nodes[i]["check"]
	c[outcome] = null if target.is_empty() else target


func check_of_choice(i: int, choice_index: int) -> Dictionary:
	if i < 0 or i >= nodes.size() or not has_choices(i):
		return {}
	var choices: Array = nodes[i].get("choices", [])
	if choice_index < 0 or choice_index >= choices.size():
		return {}
	var c = choices[choice_index].get("check", {})
	return c if c is Dictionary and not c.is_empty() else {}


func check_target_of_choice(i: int, choice_index: int, outcome: String) -> String:
	var c := check_of_choice(i, choice_index)
	if c.is_empty():
		return ""
	var t = c.get(outcome, "")
	return "" if t == null else str(t)


func set_choice_check_target(i: int, choice_index: int, outcome: String, target: String) -> void:
	if i < 0 or i >= nodes.size() or not has_choices(i):
		return
	var choices: Array = nodes[i]["choices"]
	if choice_index < 0 or choice_index >= choices.size():
		return
	var c = choices[choice_index].get("check", {})
	if not (c is Dictionary):
		return
	c[outcome] = null if target.is_empty() else target


func choice_links_of(i: int, choice_index: int) -> String:
	if i < 0 or i >= nodes.size() or not has_choices(i):
		return ""
	var choices: Array = nodes[i].get("choices", [])
	if choice_index < 0 or choice_index >= choices.size():
		return ""
	var t = choices[choice_index].get("links", "")
	return "" if t == null else str(t)


## 按显示行取目标：outcome = 检定出口；choice_index = 选项出口；
## branch_index = 等待分支出口。
func target_for_row(i: int, row: Dictionary) -> String:
	if row.has("outcome"):
		var outcome := str(row["outcome"])
		if row.has("choice_index"):
			return check_target_of_choice(i, int(row["choice_index"]), outcome)
		return check_target(i, outcome)
	if row.has("choice_index"):
		return choice_links_of(i, int(row["choice_index"]))
	if row.has("branch_index"):
		return wait_branch_links(i, int(row["branch_index"]))
	if row.has("exit_index"):
		var exit_index := int(row["exit_index"])
		if exit_index < 0:
			return explore_default_link(i)
		return explore_exit_links(i, exit_index)
	return links_of(i)

func ending_of(i: int) -> Dictionary:
	if i < 0 or i >= nodes.size():
		return {}
	var e = nodes[i].get("ending", {})
	return e if e is Dictionary else {}

## 设为结局：结局节点不能有出口，也不能有选项（模板规则）。
func set_ending(i: int, ending: Dictionary) -> void:
	if i < 0 or i >= nodes.size():
		return
	nodes[i]["ending"] = ending.duplicate(true)
	nodes[i]["links"] = null
	nodes[i].erase("choices")

func clear_ending(i: int) -> void:
	if i < 0 or i >= nodes.size():
		return
	nodes[i].erase("ending")

## 出边列表：[{kind, choice_index, outcome?, target}]。
## 检定出口 kind = "check"（节点被动）/"choice_check"（选项主动）。
func edges_of(i: int) -> Array:
	var out: Array = []
	if has_check(i):
		var c := check_of(i)
		var has_exit := false
		for outcome in ["success", "failure"]:
			var t = c.get(outcome, "")
			if t != null and str(t) != "":
				out.append({"kind": "check", "choice_index": -1, "outcome": outcome, "target": str(t)})
				has_exit = true
		if not has_exit:
			var fb := links_of(i)
			if not fb.is_empty():
				out.append({"kind": "link", "choice_index": -1, "target": fb})
		return out
	if has_choices(i):
		var choices: Array = nodes[i].get("choices", [])
		for ci in choices.size():
			var cc := check_of_choice(i, ci)
			if not cc.is_empty():
				var check_exit := false
				for outcome in ["success", "failure"]:
					var ct = cc.get(outcome, "")
					if ct != null and str(ct) != "":
						out.append({"kind": "choice_check", "choice_index": ci, "outcome": outcome, "target": str(ct)})
						check_exit = true
				if not check_exit:
					var fb = choices[ci].get("links", "")
					if fb != null and str(fb) != "":
						out.append({"kind": "choice", "choice_index": ci, "target": str(fb)})
			else:
				var t = choices[ci].get("links", "")
				if t != null and str(t) != "":
					out.append({"kind": "choice", "choice_index": ci, "target": str(t)})
		return out
	var explore := explore_of(i)
	if not explore.is_empty():
		var exits := explore_exits_of(i)
		for ei in exits.size():
			var et := explore_exit_links(i, ei)
			if not et.is_empty():
				out.append({"kind": "explore", "exit_index": ei, "target": et})
		var default_link := explore_default_link(i)
		if not default_link.is_empty():
			out.append({"kind": "explore_default", "exit_index": -1, "target": default_link})
		return out
	var waits := wait_branches_of(i)
	if not waits.is_empty():
		for bi in waits.size():
			var wt := wait_branch_links(i, bi)
			if not wt.is_empty():
				out.append({"kind": "wait", "branch_index": bi, "target": wt})
		return out
	var t := links_of(i)
	if not t.is_empty():
		out.append({"kind": "link", "choice_index": -1, "target": t})
	return out

func set_links(i: int, target: String) -> void:
	if i < 0 or i >= nodes.size():
		return
	nodes[i]["links"] = null if target.is_empty() else target

func set_choice_links(i: int, choice_index: int, target: String) -> void:
	if i < 0 or i >= nodes.size() or not has_choices(i):
		return
	var choices: Array = nodes[i]["choices"]
	if choice_index < 0 or choice_index >= choices.size():
		return
	choices[choice_index]["links"] = null if target.is_empty() else target

func set_position(i: int, pos: Vector2) -> void:
	if i < 0 or i >= nodes.size():
		return
	if not nodes[i].has(LAYOUT_KEY) or not (nodes[i][LAYOUT_KEY] is Dictionary):
		nodes[i][LAYOUT_KEY] = {}
	nodes[i][LAYOUT_KEY]["pos"] = [int(pos.x), int(pos.y)]

func position_of(i: int) -> Vector2:
	if i < 0 or i >= nodes.size():
		return Vector2(NAN, NAN)
	var e = nodes[i].get(LAYOUT_KEY, {})
	if not (e is Dictionary):
		return Vector2(NAN, NAN)
	var p = e.get("pos", [])
	if p is Array and p.size() == 2:
		return Vector2(float(p[0]), float(p[1]))
	return Vector2(NAN, NAN)

## 生成新节点（只写必要键，空 choices/set/ending 不落盘）
func create_node(dialogue_name: String, scene_name: String, pos: Vector2) -> int:
	var d := {
		"Scene": scene_name,
		"DialogueName": dialogue_name,
		"attributes": {"name": "", "pid": 1},
		"content": "",
		"links": null
	}
	d[LAYOUT_KEY] = {"pos": [int(pos.x), int(pos.y)]}
	nodes.append(d)
	rebuild_index()
	return nodes.size() - 1

func remove_node(i: int) -> void:
	if i < 0 or i >= nodes.size():
		return
	nodes.remove_at(i)
	rebuild_index()

func ensure_choices(i: int) -> Array:
	if i < 0 or i >= nodes.size():
		return []
	if not nodes[i].has("choices") or not (nodes[i]["choices"] is Array):
		nodes[i]["choices"] = []
	# 模板规则：有 choices 的节点 links 必须是 null，否则空格推进会把选项跳过
	nodes[i]["links"] = null
	return nodes[i]["choices"]

func to_array() -> Array:
	return nodes.duplicate(true)
