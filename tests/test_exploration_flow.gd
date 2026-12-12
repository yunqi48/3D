extends RefCounted

## mainpanle 的 explore 入口/出口：不自动恢复、源会话以 exploration 结束、目标可启动。

const TEMP := "user://exploration_flow_test.json"


func run(t) -> void:
	JsonHelper.save_json_file(TEMP, [
		{
			"DialogueName": "Explore.001",
			"content": "",
			"links": "Explore.default",
			"explore": {
				"prompt": "调查房间",
				"end_label": "结束探索",
				"default_link": "Explore.default",
				"exits": [
					{"id": "cola", "label": "可乐", "if": [["bool", "test_explore_cola", "==", true]], "links": "Explore.cola"},
				],
			},
		},
		{"DialogueName": "Explore.default", "content": "默认剧情", "links": null},
		{"DialogueName": "Explore.cola", "content": "可乐剧情", "links": null},
	])

	GameState.vars["test_explore_cola"] = false
	var panel = load("res://Scene/mainpanle.tscn").instantiate()
	panel.set("dialogue_path", TEMP)
	var contexts: Array = []
	var terminated: Array = []
	var resumed: Array = []
	panel.exploration_requested.connect(func(context: Dictionary) -> void: contexts.append(context))
	panel.dialogue_terminated.connect(func(_sid: int, reason: String) -> void: terminated.append(reason))
	panel.dialogue_resumed.connect(func(_entry: String) -> void: resumed.append(_entry))
	panel._ready()
	t.expect_true(panel.start_dialogue("Explore.001"), "启动 explore 节点")
	t.expect(contexts.size(), 1, "发出 exploration_requested")
	t.expect(resumed.size(), 0, "explore 不自动恢复")
	t.expect_true(terminated.has("exploration"), "源会话以 exploration 结束")
	if contexts.is_empty():
		panel.free()
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP))
		return
	var context: Dictionary = contexts[0]
	t.expect(context.get("node_name"), "Explore.001", "context 记录节点")
	t.expect(context.get("dialogue_path"), TEMP, "context 记录对话文件")
	t.expect(context.get("default_link"), "Explore.default", "context 记录默认出口")
	t.expect(context.get("exits").size(), 1, "context 记录出口")
	t.expect_true(bool(context.get("auto_trigger", false)), "默认事件驱动触发")

	# 选择 cola 出口。
	t.expect_true(panel.start_exploration_outcome(context, "Explore.cola"), "启动选中出口")
	t.expect(panel.get("current_index"), 2, "进入 cola 节点")
	t.expect(panel.dialogues[panel.get("current_index")].get("dialogue_name"), "Explore.cola", "当前节点正确")

	# 目标不存在时回退默认。
	terminated.clear()
	t.expect_true(panel.start_dialogue("Explore.001"), "重新启动 explore")
	t.expect(contexts.size(), 2, "第二次 exploration_requested")
	var context2: Dictionary = contexts[1]
	t.expect_true(panel.start_exploration_outcome(context2, "Explore.missing"), "缺失目标回退默认")
	t.expect(panel.dialogues[panel.get("current_index")].get("dialogue_name"), "Explore.default", "回退到默认节点")

	panel.free()
	GameState.vars.erase("test_explore_cola")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP))
