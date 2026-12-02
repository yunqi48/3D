extends RefCounted

const DIRECTOR := preload("res://Sctipt/SceneDirector.gd")
const TEMP_PATH := "user://dialogue_wait_test.json"
const TEMP_INTERACTIONS := "user://dialogue_wait_interactions.json"


func run(t) -> void:
	var data := [
		{
			"Scene": "WaitTest",
			"DialogueName": "Wait.001",
			"content": "",
			"links": "Wait.002",
			"wait": {"if": [["flag", "cola_taken", "==", true]]},
		},
		{
			"Scene": "WaitTest",
			"DialogueName": "Wait.002",
			"content": "继续",
		},
	]
	JsonHelper.save_json_file(TEMP_PATH, data)

	var panel = load("res://Scene/mainpanle.tscn").instantiate()
	panel.set("dialogue_path", TEMP_PATH)
	var paused: Array = []
	var ready: Array = []
	var resumed: Array = []
	panel.dialogue_paused.connect(func(entry: String) -> void: paused.append(entry))
	panel.dialogue_wait_ready.connect(func(entry: String) -> void: ready.append(entry))
	panel.dialogue_resumed.connect(func(entry: String) -> void: resumed.append(entry))
	panel._ready()

	GameState.vars["cola_taken"] = false
	t.expect_true(panel.start_dialogue("Wait.001"), "开始等待对话")
	t.expect(paused, ["Wait.001"], "条件不满足时暂停")
	t.expect_false(panel.is_active(), "暂停后不是 active")
	t.expect_true(panel.is_waiting(), "记录等待状态")

	GameState.apply_effects([["flag", "cola_taken", "set", true]])
	t.expect(ready, ["Wait.001"], "条件满足后进入可继续状态")
	t.expect(resumed, [], "不自动恢复，等待玩家按继续")
	t.expect_false(panel.is_active(), "等待继续时仍不是 active")

	panel.call("_resume_from_wait")
	t.expect(resumed, ["Wait.001"], "玩家继续后恢复")
	t.expect_true(panel.is_active(), "恢复后 active")
	t.expect(panel.get("current_index"), 1, "跳到 links 目标")
	var speak: RichTextLabel = panel.get_node("DialogueBox/Margin/VBox/Line/SpeakText")
	t.expect(speak.text, "继续", "显示恢复后的文本")

	panel.free()
	GameState.vars.erase("cola_taken")

	# 集成：教程场景里等待期间解锁热点，拿到可乐后恢复对话
	DIRECTOR.pending_scene_id = ""
	DIRECTOR.pending_entry = ""
	var home = load("res://Scene/tutorial_home.tscn").instantiate()
	home.set("interaction_path", "res://tests/fixtures/tutorial_home_interactions.json")
	home._ready()
	var home_panel = home.get("_panel")
	home_panel._ready()
	home_panel.load_dialogue_file(TEMP_PATH)
	GameState.vars["cola_taken"] = false
	home.set("_locked", true)
	home_panel.start_dialogue("Wait.001")
	t.expect_false(home.get("_locked"), "等待状态时解锁场景操作")
	home.call("_on_hotspot", "desk")
	t.expect_true(home.get("_locked"), "条件满足后锁定场景等待继续")
	t.expect_true(home_panel.is_waiting(), "此时对话仍在等待玩家继续")
	var home_speak: RichTextLabel = home_panel.get_node("DialogueBox/Margin/VBox/Line/SpeakText")
	t.expect(home_speak.text, "一张桌子，上面有你昨天买的可乐", "先显示书桌描述")
	home_panel.call("_resume_from_wait")
	t.expect(home_speak.text, "继续", "教程场景继续后显示下一句")
	home.free()
	GameState.vars.erase("cola_taken")

	# 集成：由热点动作触发的等待对话，暂停后仍能用新 runner 与场景互动
	var interactions: Dictionary = JsonHelper.read_json_file("res://tests/fixtures/tutorial_home_interactions.json")
	interactions["meta"]["home_dialogue_path"] = TEMP_PATH
	interactions["hotspots"]["machine"] = {
		"label": "答录机",
		"mode": "object",
		"description": "",
		"content": "",
		"states": [{
			"default": true,
			"text": "",
			"actions": [{"type": "play_dialogue", "entry": "Wait.001"}],
		}],
	}
	JsonHelper.save_json_file(TEMP_INTERACTIONS, interactions)

	DIRECTOR.pending_scene_id = ""
	DIRECTOR.pending_entry = ""
	var runner_home = load("res://Scene/tutorial_home.tscn").instantiate()
	runner_home.set("interaction_path", TEMP_INTERACTIONS)
	runner_home._ready()
	var runner_panel = runner_home.get("_panel")
	runner_panel._ready()
	GameState.vars["cola_taken"] = false
	runner_home.call("_on_hotspot", "machine")
	t.expect_false(runner_home.get("_locked"), "runner 触发的等待也解锁场景")
	runner_home.call("_on_hotspot", "desk")
	t.expect_true(runner_home.get("_locked"), "runner 触发的等待条件满足后锁定")
	t.expect_true(runner_panel.is_waiting(), "runner 触发的等待仍在等继续")
	var runner_speak: RichTextLabel = runner_panel.get_node("DialogueBox/Margin/VBox/Line/SpeakText")
	t.expect(runner_speak.text, "一张桌子，上面有你昨天买的可乐", "runner 触发时先显示书桌描述")
	runner_panel.call("_resume_from_wait")
	t.expect(runner_speak.text, "继续", "runner 触发的等待继续后显示下一句")
	runner_home.free()
	GameState.vars.erase("cola_taken")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_INTERACTIONS))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_PATH))
