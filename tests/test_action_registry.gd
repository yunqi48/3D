extends RefCounted

const REGISTRY := preload("res://addons/narrative_editor/Core/ActionRegistry.gd")


func run(t) -> void:
	t.expect(REGISTRY.ops_for("flag"), ["set", "toggle"], "flag 操作")
	t.expect(REGISTRY.ops_for("num"), ["set", "add"], "num 操作")
	t.expect(REGISTRY.ops_for("str"), ["set"], "str 操作")
	t.expect(REGISTRY.default_value("flag"), false, "flag 默认值")
	t.expect(REGISTRY.default_value("num"), 0, "num 默认值")
	t.expect(REGISTRY.default_value("str"), "", "str 默认值")

	var valid := {"type": "set_flag", "kind": "flag", "name": "cola_taken", "op": "set", "value": true}
	t.expect(REGISTRY.validate(valid).size(), 0, "合法动作无错误")

	var no_name := {"type": "set_flag", "kind": "flag", "name": "", "op": "set", "value": true}
	t.expect_true(_has_code(REGISTRY.validate(no_name), "action_no_variable"), "缺少变量名")

	var bad_op := {"type": "set_flag", "kind": "flag", "name": "x", "op": "add", "value": true}
	t.expect_true(_has_code(REGISTRY.validate(bad_op), "bad_action_op"), "非法操作")

	var transition := {"type": "change_transition", "transition_id": "leave_home"}
	t.expect(REGISTRY.validate(transition).size(), 0, "合法场景切换")
	var no_transition := {"type": "change_transition", "transition_id": ""}
	t.expect_true(_has_code(REGISTRY.validate(no_transition), "action_no_transition"), "切换缺少 transition_id")


func _has_code(issues: Array, code: String) -> bool:
	for issue in issues:
		if str(issue.get("code", "")) == code:
			return true
	return false
