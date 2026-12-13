extends RefCounted

## Main 只走场景流；失败时不回退 Bunker。

const MAIN := preload("res://Sctipt/Main.gd")
const DIRECTOR := preload("res://Sctipt/SceneDirector.gd")
const TEMP_SCENES := "user://main_boot_scenes.json"
const TEMP_BAD := "user://main_boot_bad_scenes.json"


func run(t) -> void:
	DIRECTOR.pending_scene_id = ""
	DIRECTOR.pending_entry = ""

	JsonHelper.save_json_file(TEMP_SCENES, {
		"version": 1,
		"start": {"scene_id": "__start__", "kind": "start"},
		"end": {"scene_id": "__end__", "kind": "end"},
		"scenes": [{
			"scene_id": "S", "name": "S", "path": "",
			"entry_dialogue_id": "Boot.001",
			"files": {"dialogue": "res://Text/Accidental home.json", "interactions": "", "states": ""},
		}],
		"transitions": [{"from": "__start__", "to": "S", "label": "", "if": []}],
	})
	var main = MAIN.new()
	main.director = DIRECTOR.new()
	main.director.scenes_path = TEMP_SCENES
	main.scenes_path = TEMP_SCENES
	var panel := MockPanel.new()
	t.expect_true(main._boot(panel), "场景流启动成功")
	t.expect(panel.started_entry, "Boot.001", "从场景入口开始")
	t.expect_false(main.has_method("_pick_entry"), "不再有 Bunker 入口选择")
	main.director.free()
	main.free()
	panel.free()

	JsonHelper.save_json_file(TEMP_BAD, {
		"version": 1,
		"start": {"scene_id": "__start__", "kind": "start"},
		"end": {"scene_id": "__end__", "kind": "end"},
		"scenes": [{
			"scene_id": "S", "name": "S", "path": "",
			"entry_dialogue_id": "",
			"files": {"dialogue": "", "interactions": "", "states": ""},
		}],
		"transitions": [{"from": "__start__", "to": "S", "label": "", "if": []}],
	})
	var bad_main = MAIN.new()
	bad_main.director = DIRECTOR.new()
	bad_main.director.scenes_path = TEMP_BAD
	bad_main.scenes_path = TEMP_BAD
	var bad_panel := MockPanel.new()
	t.expect_false(bad_main._boot(bad_panel), "配置错误时启动失败")
	t.expect(bad_panel.started_entry, "", "失败时不播放旧剧情")
	bad_main.director.free()
	bad_main.free()
	bad_panel.free()

	var panel_scene = load("res://Scene/mainpanle.tscn").instantiate()
	panel_scene._ready()
	t.expect(panel_scene.get("dialogue_path"), "", "对话面板不再默认加载 Text.json")
	t.expect_false(panel_scene.is_active(), "空默认路径不启动对话")
	panel_scene.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_SCENES))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_BAD))


class MockPanel:
	extends Node
	signal dialogue_finished(entry: String)
	var started_entry := ""
	func load_dialogue_file(_path: String) -> bool: return true
	func start_dialogue(entry: String) -> bool:
		started_entry = entry
		return true
