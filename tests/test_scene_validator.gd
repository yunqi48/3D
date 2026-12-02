extends RefCounted

## M2：场景校验器测试。

const DB := preload("res://addons/narrative_editor/Core/SceneDatabase.gd")
const VALIDATOR := preload("res://addons/narrative_editor/Core/SceneValidator.gd")


func run(t) -> void:
	var db = DB.empty()
	db.add_scene("A", "A", "res://Text/Text.json", "Bunker.001")
	db.add_scene("B", "B", "res://Text/Text.json", "Bunker.002")
	db.add_scene("C", "C", "res://Text/Text.json", "不存在的入口")
	db.add_scene("D", "D", "", "")

	# 直接追加非法数据，模拟手改 JSON / 旧数据
	db.transitions.append({"from": "A", "to": "Missing", "label": "", "if": []})
	db.transitions.append({"from": "A", "to": "A", "label": "", "if": []})
	db.transitions.append({"from": "__end__", "to": "A", "label": "", "if": []})
	db.transitions.append({"from": "A", "to": "__start__", "label": "", "if": []})
	db.scenes.append(db.scenes[0].duplicate(true))

	var issues: Array = VALIDATOR.validate(db)
	t.expect_has_issue(issues, "entry_missing", "入口对话不存在")
	t.expect_has_issue(issues, "no_dialogue_file", "场景未关联对话文件")
	t.expect_has_issue(issues, "transition_to_missing", "转场目标不存在")
	t.expect_has_issue(issues, "self_transition", "自环转场")
	t.expect_has_issue(issues, "duplicate_scene_id", "scene_id 重复")
	t.expect_has_issue(issues, "end_has_exit", "结束节点有出口")
	t.expect_has_issue(issues, "start_has_entrance", "开始节点有入口")

	for item in issues:
		t.expect_true(item.has("level") and item.has("code") and item.has("scene_id") and item.has("message"),
			"issue 字段完整: " + str(item.get("code", "")))

	# 非法 target_type
	var bad = DB.empty()
	bad.add_scene("A", "A", "res://Text/Text.json", "Bunker.001")
	bad.add_scene("B", "B", "res://Text/Accidental home.json", "accidental_home.001")
	bad.add_transition("A", "B")
	bad.transitions[0]["target_type"] = "teleport"
	issues = VALIDATOR.validate(bad)
	t.expect_true(_has_code(issues, "bad_target_type"), "非法 target_type")

	# scene / both 缺少 target_scene_path
	bad.transitions[0]["target_type"] = "scene"
	issues = VALIDATOR.validate(bad)
	t.expect_true(_has_code(issues, "missing_target_scene"), "scene 缺少路径")


func _has_code(issues: Array, code: String) -> bool:
	for issue in issues:
		if str(issue.get("code", "")) == code:
			return true
	return false
