extends RefCounted

## 真实数据与玩法定义的一致性契约。
## Phase 1 负责变量声明与死数据清理；Phase 2 会在这里追加校验器断言。

const INTERACTIONS := "res://Text/tutorial_home_interactions.json"
const STATES := "res://Text/States/accidental_home.json"
const STATE_DB := preload("res://addons/narrative_editor/Core/StateDatabase.gd")
const STATE_VALIDATOR := preload("res://addons/narrative_editor/Core/StateValidator.gd")
const VALIDATOR := preload("res://addons/narrative_editor/Core/InteractionValidator.gd")


func run(t) -> void:
	var data = JsonHelper.read_json_file(INTERACTIONS)
	t.expect_true(data is Dictionary, "读取真实交互数据")
	var states = JsonHelper.read_json_file(STATES)
	t.expect_true(states is Dictionary, "读取真实状态数据")
	if not (data is Dictionary) or not (states is Dictionary):
		return

	var declared := {}
	for item in states.get("variables", []):
		declared[str(item.get("name", ""))] = true
	for name in ["home_investigated_spot", "home_investigated_listen"]:
		t.expect_true(declared.has(name), "声明运行变量: " + name)

	for id in data.get("hotspots", {}).keys():
		var hs: Dictionary = data["hotspots"][id]
		t.expect_false(hs.has("requires_skill"), "热点不再使用 requires_skill: " + str(id))
		t.expect_false(hs.has("skill_success_actions"), "热点不再使用 skill_success_actions: " + str(id))

	for id in data.get("hotspots", {}).keys():
		var hs: Dictionary = data["hotspots"][id]
		if str(hs.get("mode", "")) == "object":
			var graph = hs.get("graph", {})
			var nodes = graph.get("nodes", []) if graph is Dictionary else []
			t.expect(nodes.size(), 0, "object 热点没有遗留 graph: " + str(id))

	t.expect_false(data.has("state_tables"), "真实交互数据不再携带 state_tables")
	t.expect_false(data.has("functions"), "真实交互数据不再携带 functions")

	var db = STATE_DB.new()
	db.load_for_scene("accidental_home", STATES)
	db.scan_references("res://Text/Accidental home.json", INTERACTIONS)
	var state_issues: Array = STATE_VALIDATOR.validate(db, db.refs)
	for issue in state_issues:
		t.expect_false(str(issue.get("code", "")) == "undefined_variable",
			"真实数据没有未声明变量: " + str(issue.get("variable", "")))

	var issues: Array = VALIDATOR.validate(data)
	var errors: Array = []
	for item in issues:
		if str(item.get("level", "")) == "error":
			errors.append(item)
	t.expect(errors.size(), 0, "真实交互数据无错误: " + str(errors))
