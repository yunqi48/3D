extends RefCounted

## 运行时场景导演：开始节点 → 转场 → 结束节点。

const DIRECTOR := preload("res://Sctipt/SceneDirector.gd")
const TEMP_PATH := "user://scene_director_test.json"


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
	var data := {
		"start": {"scene_id": "__start__", "kind": "start"},
		"end": {"scene_id": "__end__", "kind": "end"},
		"scenes": [
			{"scene_id": "A", "entry_dialogue_id": "Bunker.001",
				"files": {"dialogue": "res://Text/Text.json"}},
			{"scene_id": "B", "entry_dialogue_id": "accidental_home.001",
				"files": {"dialogue": "res://Text/Accidental home.json"}},
			{"scene_id": "S", "path": "res://Scene/tutorial_home.tscn",
				"entry_dialogue_id": "accidental_home.001",
				"files": {"dialogue": "res://Text/Accidental home.json"}},
		],
		"transitions": [
			{"from": "__start__", "to": "A", "if": []},
			{"from": "A", "to": "B", "if": [["flag", "go", "==", true]]},
			{"from": "B", "to": "__end__", "if": []},
		],
	}
	t.expect_true(JsonHelper.save_json_file(TEMP_PATH, data), "写入测试场景图")

	var director = DIRECTOR.new()
	t.expect_true(director.load_scenes(TEMP_PATH), "读取场景图")
	t.expect(director.scene_count(), 3, "场景数量")

	var panel = MockPanel.new()
	var entered: Array = []
	var finished: Array = []
	director.scene_entered.connect(func(scene_id: String) -> void: entered.append(scene_id))
	director.flow_finished.connect(func() -> void: finished.append(true))

	t.expect_true(director.start(panel), "从开始节点启动")
	t.expect(director.current_scene_id, "A", "进入场景 A")
	t.expect(panel.loaded_path, "res://Text/Text.json", "加载 A 的对话文件")
	t.expect(panel.started_entry, "Bunker.001", "从 A 的入口开始")

	# 条件不满足：A → B 不生效
	var old_go = GameState.vars.get("go", null)
	GameState.vars.erase("go")
	t.expect_false(director.on_dialogue_finished(panel), "条件不满足时不跳转")
	t.expect(director.current_scene_id, "A", "仍停留在 A")

	# 条件满足：A → B
	GameState.vars["go"] = true
	t.expect_true(director.on_dialogue_finished(panel), "满足条件后跳到 B")
	t.expect(director.current_scene_id, "B", "进入场景 B")
	t.expect(panel.loaded_path, "res://Text/Accidental home.json", "加载 B 的对话文件")
	t.expect(panel.started_entry, "accidental_home.001", "从 B 的入口开始")

	# B → 结束
	t.expect_true(director.on_dialogue_finished(panel), "B 结束后进入结束节点")
	t.expect(director.current_scene_id, "", "流程结束清空当前场景")
	t.expect(finished.size(), 1, "发出流程结束信号")
	t.expect(entered, ["A", "B"], "场景进入顺序")

	# 带 Godot 场景路径的叙述场景：只记录待切换状态，不加载对话
	t.expect_true(director.call("_enter_scene", panel, "S"), "进入带 2D 场景的叙述场景")
	var pending: Dictionary = DIRECTOR.consume_pending()
	t.expect(pending.get("scene_id"), "S", "待切换场景 ID")
	t.expect(pending.get("entry"), "accidental_home.001", "待播放入口对话")

	# 恢复 GameState
	if old_go == null:
		GameState.vars.erase("go")
	else:
		GameState.vars["go"] = old_go

	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_PATH))
	panel.free()
	director.free()
