extends RefCounted

const TEMP_SCENES := "user://transition_test_scenes.json"
const DIRECTOR := preload("res://Sctipt/SceneDirector.gd")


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
			{
				"transition_id": "go_scene",
				"from": "A",
				"to": "",
				"target_type": "scene",
				"target_scene_path": "res://Scene/main.tscn",
				"if": [],
			},
			{
				"transition_id": "go_both",
				"from": "A",
				"to": "B",
				"target_type": "both",
				"target_scene_path": "res://Scene/main.tscn",
				"entry_dialogue_id": "B.custom",
				"if": [],
			},
			{
				"transition_id": "go_bad_scene",
				"from": "A",
				"to": "",
				"target_type": "scene",
				"target_scene_path": "res://Scene/not_found.tscn",
				"if": [],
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

	# scene / both：切换 Godot 场景；both 额外写入跨场景 pending
	var changed: Array = []
	TransitionController.scene_changer = func(path: String) -> bool:
		changed.append(path)
		return true
	DIRECTOR.pending_scene_id = ""
	DIRECTOR.pending_entry = ""

	var scene_result: Dictionary = TransitionController.request("go_scene", mock)
	t.expect_true(bool(scene_result.get("ok", false)), "scene 类型跳转成功")
	t.expect(changed, ["res://Scene/main.tscn"], "scene 类型切换 Godot 场景")
	t.expect(mock.loaded_path, "res://Text/Accidental home.json", "scene 类型不加载对话")

	changed.clear()
	var both_result: Dictionary = TransitionController.request("go_both", mock)
	t.expect_true(bool(both_result.get("ok", false)), "both 类型跳转成功")
	var pending: Dictionary = DIRECTOR.consume_pending()
	t.expect(pending.get("scene_id"), "B", "both 写入 pending 场景")
	t.expect(pending.get("entry"), "B.custom", "both 写入 pending 入口")

	var bad_scene: Dictionary = TransitionController.request("go_bad_scene", mock)
	t.expect(bad_scene.get("error"), "target_scene_file_missing", "场景文件不存在")

	# NPC 组件也能触发转场
	var npc = load("res://Sctipt/NPCInteract.gd").new()
	var npc_panel := MockPanel.new()
	npc_panel.name = "Panel"
	npc.add_child(npc_panel)
	npc.panel_path = NodePath("Panel")
	npc.transition_id = "go_b"
	t.expect_true(npc.interact(), "NPC 转场执行")
	t.expect(npc_panel.loaded_path, "res://Text/Accidental home.json", "NPC 转场加载目标")
	npc.free()

	TransitionController.scene_changer = Callable()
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
