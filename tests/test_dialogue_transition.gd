extends RefCounted

const TEMP_DIALOGUE := "user://dialogue_transition_test.json"
const TEMP_SCENES := "user://dialogue_transition_scenes.json"


func run(t) -> void:
	JsonHelper.save_json_file(TEMP_SCENES, {
		"version": 1,
		"scenes": [
			{
				"scene_id": "B",
				"name": "B",
				"entry_dialogue_id": "B.001",
				"files": {"dialogue": TEMP_DIALOGUE, "interactions": "", "states": ""},
			},
		],
		"transitions": [
			{
				"transition_id": "go_b",
				"from": "A",
				"to": "B",
				"target_type": "chapter",
				"if": [],
			},
		],
	})
	JsonHelper.save_json_file(TEMP_DIALOGUE, [
		{"Scene": "A", "DialogueName": "A.001", "content": "走", "transition": "go_b"},
		{"Scene": "B", "DialogueName": "B.001", "content": "到了"},
	])
	TransitionController.reload(TEMP_SCENES)

	var panel = load("res://Scene/mainpanle.tscn").instantiate()
	panel.set("dialogue_path", TEMP_DIALOGUE)
	panel._ready()
	t.expect_true(panel.start_dialogue("A.001"), "启动节点转场对话")
	panel.call("_skip_typing")
	t.expect(panel.get("current_index"), 1, "节点 transition 跳到目标章节")
	var speak: RichTextLabel = panel.get_node("DialogueBox/Margin/VBox/Line/SpeakText")
	t.expect(speak.text, "到了", "显示目标入口文本")
	panel.free()

	# 选项转场
	JsonHelper.save_json_file(TEMP_DIALOGUE, [
		{"Scene": "A", "DialogueName": "A.001", "content": "", "choices": [
			{"text": "走", "transition": "go_b"},
		]},
		{"Scene": "B", "DialogueName": "B.001", "content": "到了"},
	])
	var panel2 = load("res://Scene/mainpanle.tscn").instantiate()
	panel2.set("dialogue_path", TEMP_DIALOGUE)
	panel2._ready()
	panel2.start_dialogue("A.001")
	panel2.call("_typing_finished")
	panel2.call("_on_choice_selected", {"text": "走", "transition": "go_b"})
	t.expect(panel2.get("current_index"), 1, "选项 transition 跳到目标章节")
	panel2.free()

	# 结局节点带 transition：结局横幅出现后直接进入目标章节
	JsonHelper.save_json_file(TEMP_DIALOGUE, [
		{"Scene": "A", "DialogueName": "A.001", "content": "终",
			"ending": {"id": "test_end", "title": "", "subtitle": "", "transition": "go_b"}},
		{"Scene": "B", "DialogueName": "B.001", "content": "到了"},
	])
	var panel3 = load("res://Scene/mainpanle.tscn").instantiate()
	panel3.set("dialogue_path", TEMP_DIALOGUE)
	panel3._ready()
	panel3.start_dialogue("A.001")
	panel3.call("_skip_typing")
	t.expect(panel3.get("current_index"), 1, "结局 transition 进入目标章节")
	t.expect_false(bool(panel3.get("_dialogue_over")), "结局跳转后复位")
	panel3.free()

	TransitionController.reload("res://Text/Scenes.json")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_SCENES))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_DIALOGUE))
