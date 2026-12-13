extends RefCounted

## 真实数据与玩法定义的一致性契约。
## Phase 1 负责变量声明与死数据清理；Phase 2 会在这里追加校验器断言。

const INTERACTIONS := "res://Text/tutorial_home_interactions.json"
const STATES := "res://Text/States/accidental_home.json"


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
