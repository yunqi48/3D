extends RefCounted

const TRIGGER := preload("res://Sctipt/Transition/TransitionTrigger.gd")
const TEMP_SCENES := "user://transition_trigger_scenes.json"


func run(t) -> void:
	JsonHelper.save_json_file(TEMP_SCENES, {
		"version": 1,
		"scenes": [],
		"transitions": [
			{
				"transition_id": "area_go",
				"from": "A",
				"to": "",
				"target_type": "scene",
				"target_scene_path": "res://Scene/main.tscn",
				"if": [],
			},
			{
				"transition_id": "missing_area",
				"from": "A",
				"to": "",
				"target_type": "scene",
				"target_scene_path": "res://Scene/not_found.tscn",
				"if": [],
			},
		],
	})
	TransitionController.reload(TEMP_SCENES)

	var changed: Array = []
	TransitionController.scene_changer = func(path: String) -> bool:
		changed.append(path)
		return true

	var trigger = TRIGGER.new()
	trigger.transition_id = "area_go"
	t.expect_true(trigger.trigger(), "区域触发转场成功")
	t.expect(changed, ["res://Scene/main.tscn"], "区域触发切换场景")
	t.expect_false(trigger.trigger(), "one_shot 只触发一次")

	var failing = TRIGGER.new()
	failing.transition_id = "missing_area"
	t.expect_false(failing.trigger(), "目标场景不存在时失败")
	failing.free()
	trigger.free()

	TransitionController.scene_changer = Callable()
	TransitionController.reload("res://Text/Scenes.json")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_SCENES))
