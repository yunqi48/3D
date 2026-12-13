extends RefCounted

## 房间级自动探索集成：条件满足立即播出口对话、播完回到探索、消费不重播、
## 独立对话挂起/恢复、不同 JSON 后仍能从源文件触发。

const FIXTURE := "res://tests/fixtures/tutorial_home_interactions.json"
const TEMP_DIALOGUE := "user://room_exploration_dialogue.json"
const TEMP_INTERACTIONS := "user://room_exploration_interactions.json"
const TEMP_OTHER := "user://room_exploration_other.json"
const VAR := "room_explore_cola"
const VAR_GUN := "room_explore_gun"

const EXPLORING := 1
const DIALOGUE := 2


func run(t) -> void:
	_build_temp_files()
	var room = load("res://Scene/tutorial_home.tscn").instantiate()
	room.set("interaction_path", TEMP_INTERACTIONS)
	room._ready()
	var panel = room.get("_panel")
	panel._ready()

	# 启动 explore 节点：没有结束探索 UI，房间保持可交互。
	panel.load_dialogue_file(TEMP_DIALOGUE)
	t.expect_true(panel.start_dialogue("Explore.001"), "启动房间探索节点")
	var session = room.get("_exploration_session")
	t.expect_true(session != null, "房间创建探索 session")
	t.expect_false(bool(room.get("_locked")), "探索中房间解锁")
	t.expect_false(panel.is_active(), "探索开始时没有对话")

	# 条件满足 -> 立即播放对应出口，而不是等“结束探索”。
	GameState.apply_effects([["bool", VAR, "set", true]])
	t.expect(panel.dialogues[panel.get("current_index")].get("dialogue_name"), "Explore.cola", "条件满足立即播放出口对话")
	t.expect(session.state, DIALOGUE, "播放出口时 session 进入 DIALOGUE")
	t.expect_true(bool(room.get("_locked")), "出口对话期间锁定房间")

	# 对话自然结束 -> 回到探索，不结束 session。
	panel.stop_dialogue()
	t.expect(session.state, EXPLORING, "出口对话结束后回到 EXPLORING")
	t.expect_false(bool(room.get("_locked")), "回到探索后解锁")

	# 已消费出口不重复播放。
	GameState.apply_effects([["bool", VAR, "set", false]])
	GameState.apply_effects([["bool", VAR, "set", true]])
	t.expect_false(panel.is_active(), "已消费出口不会重复播放")
	t.expect(session.state, EXPLORING, "不重复播放时仍在探索")

	# 转场失败：保留 session，回到探索。
	room.call("_restore_after_transition_failure")
	t.expect_true(room.get("_exploration_session") == session, "转场失败保留 session")
	t.expect_false(bool(room.get("_locked")), "转场失败后解锁")
	t.expect_true(bool(room.get("_room").visible), "转场失败恢复房间")

	# 独立对话：开始 -> 锁定 -> 自然结束 -> 回到探索。
	room.call("_play_dialogue", "Side.001", Callable(), Callable())
	t.expect_true(session != null, "独立对话期间 session 保留")
	t.expect(session.state, DIALOGUE, "session 进入 DIALOGUE")
	t.expect_true(bool(room.get("_locked")), "独立对话期间房间锁定")
	panel.stop_dialogue()
	t.expect(session.state, EXPLORING, "独立对话自然结束后回到 EXPLORING")
	t.expect_false(bool(room.get("_locked")), "回到探索后解锁")

	# 不同 JSON 文件的独立对话，结束后仍能回到源探索文件并触发出口。
	room.call("_play_dialogue", "Side.001", Callable(), Callable(), TEMP_OTHER)
	t.expect(session.state, DIALOGUE, "不同文件独立对话进入 DIALOGUE")
	t.expect(panel.current_dialogue_path, TEMP_OTHER, "独立对话加载了另一个文件")
	panel.stop_dialogue()
	t.expect(session.state, EXPLORING, "不同文件对话结束后恢复探索")
	t.expect_false(bool(room.get("_locked")), "不同文件对话结束后解锁")

	GameState.apply_effects([["bool", VAR_GUN, "set", true]])
	t.expect(panel.current_dialogue_path, TEMP_DIALOGUE, "触发出口时恢复源对话文件")
	t.expect(panel.dialogues[panel.get("current_index")].get("dialogue_name"), "Explore.gun", "不同文件后仍能触发源出口")
	panel.stop_dialogue()
	t.expect(session.state, EXPLORING, "第二个出口结束后继续探索")

	room.free()
	GameState.vars.erase(VAR)
	GameState.vars.erase(VAR_GUN)
	_cleanup_temp_files()

	# 真实教程数据：accidental_home.007 条件满足后立即进入可乐剧情。
	for key in ["cola", "gun", "message"]:
		GameState.vars.erase(key)
	var real_room = load("res://Scene/tutorial_home.tscn").instantiate()
	real_room.set("interaction_path", "res://Text/tutorial_home_interactions.json")
	real_room._ready()
	var real_panel = real_room.get("_panel")
	real_panel._ready()
	real_panel.load_dialogue_file("res://Text/Accidental home.json")
	t.expect_true(real_panel.start_dialogue("accidental_home.007"), "真实 007 进入探索")
	var real_session = real_room.get("_exploration_session")
	t.expect_true(real_session != null, "真实 007 创建 session")
	t.expect_false(bool(real_room.get("_locked")), "真实探索解锁")
	t.expect_false(real_panel.is_active(), "真实探索开始时没有对话")
	GameState.apply_effects([["bool", "cola", "set", true]])
	t.expect(real_panel.dialogues[real_panel.get("current_index")].get("dialogue_name"),
		"accidental_home.023", "找到可乐后立即进入可乐剧情")
	real_panel.stop_dialogue()
	t.expect(real_session.state, EXPLORING, "真实探索对话结束后继续探索")
	real_room.free()
	for key in ["cola", "gun", "message"]:
		GameState.vars.erase(key)

	# 用户路径：探索中点击书桌 -> 主动侦查成功 -> 立即弹出可乐剧情。
	for key in ["cola", "gun", "message", "home_investigated_spot"]:
		GameState.vars.erase(key)
	var old_char_path := CharacterDB.path
	CharacterDB.path = "user://room_exploration_chars.json"
	JsonHelper.save_json_file(CharacterDB.path, [
		{
			"pid": 2, "name": "测试", "is_player": true,
			"sheet": {
				"age": 30,
				"characteristics": {"STR": 60, "CON": 60, "SIZ": 55, "DEX": 75, "APP": 50, "INT": 50, "POW": 60, "EDU": 55},
				"luck": 45, "skills": {"侦查": 60}, "credit_rating": 15,
			},
		},
	])
	CharacterDB.reload_from_disk()
	SkillManager.reset_for_test()
	var skill_room = load("res://Scene/tutorial_home.tscn").instantiate()
	skill_room.set("interaction_path", "res://Text/tutorial_home_interactions.json")
	skill_room._ready()
	var skill_panel = skill_room.get("_panel")
	skill_panel._ready()
	skill_panel.load_dialogue_file("res://Text/Accidental home.json")
	t.expect_true(skill_panel.start_dialogue("accidental_home.007"), "侦查路径进入探索")
	t.expect_false(skill_panel.is_active(), "侦查前没有对话")
	skill_room.call("_on_hotspot", "desk")
	t.expect_false(skill_panel.is_active(), "只点书桌不会弹出可乐剧情")
	var targets: Dictionary = SkillManager.get_detector().get("_targets")
	t.expect_true(targets.has("desk"), "探索房间注册书桌目标")
	t.expect_true(SkillManager.request_execute("侦查", targets["desk"]), "启动侦查技能图")
	t.expect_true(SkillManager.has_pending_check(), "侦查检定进入全局结果卡")
	SkillManager.force_resolve_check_for_test(true)
	t.expect(skill_panel.dialogues[skill_panel.get("current_index")].get("dialogue_name"),
		"accidental_home.023", "侦查成功后立即弹出可乐剧情")
	skill_room.free()
	SkillManager.reset_for_test()
	CharacterDB.path = old_char_path
	CharacterDB.reload_from_disk()
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://room_exploration_chars.json"))
	for key in ["cola", "gun", "message", "home_investigated_spot"]:
		GameState.vars.erase(key)


func _build_temp_files() -> void:
	JsonHelper.save_json_file(TEMP_DIALOGUE, [
		{
			"DialogueName": "Explore.001",
			"content": "",
			"links": "Explore.default",
			"explore": {
				"prompt": "",
				"default_link": "Explore.default",
				"exits": [
					{"id": "cola", "label": "可乐", "if": [["bool", VAR, "==", true]], "links": "Explore.cola"},
					{"id": "gun", "label": "枪", "if": [["bool", VAR_GUN, "==", true]], "links": "Explore.gun"},
				],
			},
		},
		{"DialogueName": "Explore.default", "content": "默认", "links": null},
		{"DialogueName": "Explore.cola", "content": "可乐剧情", "links": null},
		{"DialogueName": "Explore.gun", "content": "手枪剧情", "links": null},
		{"DialogueName": "Side.001", "content": "独立对话", "links": null},
	])
	JsonHelper.save_json_file(TEMP_OTHER, [
		{"DialogueName": "Side.001", "content": "另一个文件", "links": null},
	])
	var data: Dictionary = JsonHelper.read_json_file(FIXTURE)
	data["meta"]["home_dialogue_path"] = TEMP_DIALOGUE
	JsonHelper.save_json_file(TEMP_INTERACTIONS, data)


func _cleanup_temp_files() -> void:
	for path in [TEMP_DIALOGUE, TEMP_INTERACTIONS, TEMP_OTHER]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
