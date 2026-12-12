extends RefCounted

## explore 节点校验：出口链接、条件、wait 互斥；default_link 为可选兜底。


func run(t) -> void:
	var raw := [
		{
			"Scene": "E", "DialogueName": "A", "content": "", "links": null,
			"attributes": {"pid": 1},
			"wait": {"branches": [{"if": [["bool", "f", "==", true]], "links": "B"}]},
			"explore": {
				"default_link": "MissingDefault",
				"exits": [
					{"id": "x", "if": [["bool", "f", "==", true]], "links": "B"},
					{"id": "x", "if": [], "links": ""},
					{"id": "y", "if": "bad", "links": "MissingExit"},
				],
			},
		},
		{"Scene": "E", "DialogueName": "B", "content": "", "links": null, "attributes": {"pid": 1}},
	]
	var issues := DialogueValidator.validate(DialogueGraph.from_array(raw))
	t.expect_has_issue(issues, "explore_and_wait", "explore 与 wait 互斥")
	t.expect_has_issue(issues, "explore_duplicate_id", "探索出口 id 重复")
	t.expect_has_issue(issues, "explore_exit_no_condition", "探索出口缺少条件")
	t.expect_has_issue(issues, "explore_bad_if", "探索出口条件格式非法")
	t.expect_has_issue(issues, "explore_exit_no_link", "探索出口缺少 links")
	t.expect_has_issue(issues, "explore_exit_missing", "探索出口指向不存在的节点")
	t.expect_has_issue(issues, "explore_default_missing", "默认出口指向不存在的节点")

	var raw2 := [
		{
			"Scene": "E", "DialogueName": "A", "content": "", "links": null,
			"attributes": {"pid": 1},
			"explore": {
				"default_link": "",
				"exits": [{"id": "x", "if": [["bool", "f", "==", true]], "links": "B"}],
			},
		},
		{"Scene": "E", "DialogueName": "B", "content": "", "links": null, "attributes": {"pid": 1}},
	]
	var issues2 := DialogueValidator.validate(DialogueGraph.from_array(raw2))
	t.expect_false(_has_explore_error(issues2), "自动探索不要求默认剧情")

	# 合法 explore 不应产生 explore_* 错误。
	var raw3 := [
		{
			"Scene": "E", "DialogueName": "A", "content": "", "links": null,
			"attributes": {"pid": 1},
			"explore": {
				"default_link": "B",
				"exits": [{"id": "x", "if": [["bool", "f", "==", true]], "links": "B"}],
			},
		},
		{"Scene": "E", "DialogueName": "B", "content": "", "links": null, "attributes": {"pid": 1}},
	]
	var issues3 := DialogueValidator.validate(DialogueGraph.from_array(raw3))
	t.expect_false(_has_explore_error(issues3), "合法探索节点无 explore 错误")


func _has_explore_error(issues: Array) -> bool:
	for issue in issues:
		if str(issue.get("code", "")).begins_with("explore_"):
			return true
	return false
