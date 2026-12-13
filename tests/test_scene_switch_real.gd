extends RefCounted

## 真实 change_scene_to_file：不用注入 scene_changer。

const TARGET := "res://Scene/control.tscn"
const TEMP_SCENES := "user://scene_switch_real.json"


func run_async(t) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	tree.change_scene_to_file(TARGET)
	await tree.process_frame
	await tree.process_frame
	t.expect_true(tree.current_scene != null, "真实切换后存在当前场景")
	t.expect(tree.current_scene.scene_file_path, TARGET, "真实切换到目标场景")

	JsonHelper.save_json_file(TEMP_SCENES, {
		"version": 1,
		"scenes": [
			{"scene_id": "A", "path": "", "entry_dialogue_id": "", "files": {}},
			{"scene_id": "B", "path": "", "entry_dialogue_id": "", "files": {}},
		],
		"transitions": [{
			"transition_id": "to_control", "from": "A", "to": "B",
			"target_type": "scene", "target_scene_path": TARGET, "if": [],
		}],
	})
	TransitionController.scene_changer = Callable()
	TransitionController.reload(TEMP_SCENES)

	var target = SkillTarget.new()
	target.id = "switch_probe"
	target.kind = "hotspot"
	SkillManager.register_target(target)
	t.expect_true(SkillManager.get_detector().get("_targets").has("switch_probe"), "技能目标已注册")

	var panel := MockPanel.new()
	var result: Dictionary = TransitionController.request("to_control", panel)
	t.expect_true(bool(result.get("ok", false)), "scene 转场请求成功")
	await tree.process_frame
	await tree.process_frame
	t.expect(tree.current_scene.scene_file_path, TARGET, "TransitionController 真实切换")
	t.expect_false(SkillManager.get_detector().get("_targets").has("switch_probe"), "切场景清空技能目标")
	t.expect_false(SkillManager.is_busy(), "切场景后技能空闲")

	TransitionController.scene_changer = Callable()
	TransitionController.reload("res://Text/Scenes.json")
	panel.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_SCENES))


class MockPanel:
	extends Node
	signal dialogue_finished(entry: String)
	func load_dialogue_file(_path: String) -> bool: return true
	func start_dialogue(_entry: String) -> bool: return true
