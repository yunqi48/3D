extends RefCounted

## M4：状态定义校验。

const DB := preload("res://addons/narrative_editor/Core/StateDatabase.gd")
const VALIDATOR := preload("res://addons/narrative_editor/Core/StateValidator.gd")


func run(t) -> void:
	var db = DB.new()
	db.load_for_scene("TestScene", "user://narrative_state_validator_test.json")
	db.scene_vars.clear()
	db.global_vars.clear()

	db.add_variable("scene", "dup", "flag", false, "")
	db.scene_vars.append({"name": "dup", "type": "flag", "default": false, "description": ""})
	db.add_variable("global", "dup", "flag", false, "")
	db.add_variable("scene", "bad", "num", "oops", "")
	db.scene_vars.append({"name": "conflict", "type": "num", "default": 0, "description": ""})

	var refs := {
		"dup": {"reads": ["x"], "writes": [], "types": {"flag": true}},
		"bad": {"reads": ["y"], "writes": [], "types": {"num": true}},
		"undefined": {"reads": ["z"], "writes": [], "types": {"flag": true}},
		"conflict": {"reads": ["w"], "writes": [], "types": {"str": true}},
	}
	var issues: Array = VALIDATOR.validate(db, refs)
	t.expect_has_issue(issues, "duplicate_variable", "同作用域重复变量")
	t.expect_has_issue(issues, "duplicate_variable_scope", "全局/场景同名变量")
	t.expect_has_issue(issues, "bad_default", "默认值类型不匹配")
	t.expect_has_issue(issues, "undefined_variable", "未定义变量")
	t.expect_has_issue(issues, "variable_type_conflict", "定义类型与使用类型冲突")

	for item in issues:
		t.expect_true(item.has("level") and item.has("code") and item.has("variable") and item.has("message"),
			"issue 字段完整: " + str(item.get("code", "")))
