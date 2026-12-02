extends RefCounted

const TEMP_SCENES := "user://transition_test_scenes.json"


class MockPanel extends Node:
	var loaded_path := ""
	var started_entry := ""

	func load_dialogue_file(path: String) -> bool:
		loaded_path = path
		return true

	func start_dialogue(entry: String) -> bool:
		started_entry = entry
		return true


func run(t) -> void:
	JsonHelper.save_json_file(TEMP_SCENES, {
		"version": 1,
		"scenes": [
			{
				"scene_id": "A",
				"name": "A",
				"entry_dialogue_id": "A.001",
				"files": {"dialogue": "res://Text/Text.json", "interactions": "", "states": ""},
			},
			{
				"scene_id": "B",
				"name": "B",
				"entry_dialogue_id": "B.001",
				"files": {"dialogue": "res://Text/Accidental home.json", "interactions": "", "states": ""},
			},
		],
		"transitions": [
			{
				"transition_id": "go_b",
				"from": "A",
				"to": "B",
				"target_type": "chapter",
				"entry_dialogue_id": "",
				"transition_text": "",
				"if": [],
			},
			{
				"transition_id": "blocked",
				"from": "A",
				"to": "B",
				"target_type": "chapter",
				"if": [["flag", "no_way", "==", true]],
			},
		],
	})
	TransitionController.reload(TEMP_SCENES)

	var mock := MockPanel.new()
	t.expect_true(TransitionController.transition_exists("go_b"), "识别转场 ID")
	t.expect(TransitionController.get_transition("go_b").get("to"), "B", "解析转场目标")
	t.expect(TransitionController.fallback_id({"from": "A", "to": "B"}), "A->B", "回退 ID")

	var result: Dictionary = TransitionController.request("go_b", mock)
	t.expect_true(bool(result.get("ok", false)), "章节跳转成功")
	t.expect(mock.loaded_path, "res://Text/Accidental home.json", "加载目标对话")
	t.expect(mock.started_entry, "B.001", "使用目标默认入口")

	GameState.vars["no_way"] = false
	var blocked: Dictionary = TransitionController.request("blocked", mock)
	t.expect_false(bool(blocked.get("ok", true)), "条件不满足时失败")
	t.expect(blocked.get("error"), "condition_failed", "失败原因")

	var missing: Dictionary = TransitionController.request("not_exists", mock)
	t.expect(missing.get("error"), "unknown_transition", "未知转场")

	GameState.vars.erase("no_way")
	mock.free()
	TransitionController.reload("res://Text/Scenes.json")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_SCENES))

	# 真实 Scenes.json：门的 leave_home → Accidental
	var door_mock := MockPanel.new()
	var door_result: Dictionary = TransitionController.request("leave_home", door_mock)
	t.expect_true(bool(door_result.get("ok", false)), "真实 leave_home 转场")
	t.expect(door_mock.loaded_path, "res://Text/Accidental discharge of firearms.json", "leave_home 加载剧情文件")
	t.expect(door_mock.started_entry, "Accidental.001", "leave_home 使用入口")
	door_mock.free()
