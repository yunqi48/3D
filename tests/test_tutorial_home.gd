extends RefCounted

const DIRECTOR := preload("res://Sctipt/SceneDirector.gd")
const FIXTURE := "res://tests/fixtures/tutorial_home_interactions.json"
const RESET_FLAGS := [
	"home_found_keys", "home_heard_message", "home_investigated_spot",
	"home_investigated_listen", "coat_first_click", "cola_taken", "home_key",
	"cola", "message", "tutorial_wait_probe",
]


func run(t) -> void:
	SkillManager.reset_for_test()
	for key in RESET_FLAGS:
		GameState.vars.erase(key)

	var packed = load("res://Scene/tutorial_home.tscn")
	t.expect_true(packed != null, "教程场景可加载")
	if packed == null:
		return
	var home = packed.instantiate()
	home.set("interaction_path", FIXTURE)
	home._ready()

	t.expect_false(bool(GameState.vars.get("home_found_keys", false)), "初始没有车钥匙")
	t.expect_false(bool(GameState.vars.get("home_heard_message", false)), "初始没有听留言")

	# 未聆听时点答录机：图走默认描述，不设置 heard
	home.call("_on_hotspot", "machine")
	t.expect_false(bool(GameState.vars.get("home_heard_message", false)), "未聆听时不能听完留言")

	# 未侦查时点外套：图不能拿到钥匙
	home.call("_on_hotspot", "coat")
	t.expect_false(bool(GameState.vars.get("home_found_keys", false)), "未侦查时不能拿钥匙")

	# SkillManager 注册了热点目标，且技能图来自交互文件
	var targets: Dictionary = SkillManager.get_detector().get("_targets")
	t.expect_true(targets.has("desk"), "desk 目标已注册")
	t.expect_true(targets.has("machine"), "machine 目标已注册")
	t.expect_false(targets["desk"].graph_for("侦查").is_empty(), "desk 有侦查技能图")
	t.expect_false(targets["machine"].graph_for("聆听").is_empty(), "machine 有聆听技能图")
	t.expect_true(targets["desk"].graph_for("聆听").is_empty(), "desk 没有聆听图")

	# 模拟技能成功：剧情变量是 unlocked 状态的唯一真相源
	GameState.vars["home_investigated_spot"] = true
	GameState.vars["home_investigated_listen"] = true
	var hotspots: Dictionary = home.get("_hotspots")
	home.call("_unlock_hotspot", "drawer")
	t.expect_true((hotspots["drawer"] as Button).visible, "unlock_hotspot 动作让抽屉出现")

	# Tab/空格只服务技能栏和对话推进，不能用来切换/点击房间热点。
	for hotspot_id in hotspots:
		t.expect((hotspots[hotspot_id] as Button).focus_mode, Control.FOCUS_NONE,
			"热点不接受 Tab 焦点: " + str(hotspot_id))

	# 第一次点外套只设置 first_click，不拿钥匙
	home.call("_on_hotspot", "coat")
	t.expect_false(bool(GameState.vars.get("home_found_keys", false)), "第一次点外套只观察")

	# 第二次点外套：物件状态设置 home_found_keys
	home.call("_on_hotspot", "coat")
	t.expect_true(bool(GameState.vars.get("home_found_keys", false)), "第二次拿到钥匙")

	# 聆听解锁后点答录机：物件状态设置 home_heard_message
	home.call("_on_hotspot", "machine")
	t.expect_true(bool(GameState.vars.get("home_heard_message", false)), "听完留言")

	# 点击书桌：content 先显示，再显示命中的状态文本；第一次设置 cola_taken。
	GameState.vars["cola_taken"] = false
	var panel_node = home.get_node("DialoguePanel")
	var speak: RichTextLabel = panel_node.get_node("DialogueBox/Margin/VBox/Line/SpeakText")
	home.call("_on_hotspot", "desk")
	t.expect_true(bool(GameState.vars.get("cola_taken", false)), "书桌点击设置 cola_taken")
	# 测试里 home 不在场景树中，不等待停顿；最终显示的是状态文本。
	t.expect(speak.text, "上面有你昨天买的可乐", "第一次点击最终显示状态文本")
	home.call("_on_hotspot", "desk")
	t.expect(speak.text, "上面已经没有别的东西了", "第二次点击最终显示状态文本")

	home.free()

	# 场景流切换进入时，取走 pending 入口并开始播放
	var home2 = packed.instantiate()
	home2.set("interaction_path", FIXTURE)
	DIRECTOR.pending_scene_id = "accidental_home"
	DIRECTOR.pending_entry = "accidental_home.001"
	home2._ready()
	var panel = home2.get("_panel")
	t.expect_true(panel != null and panel.visible, "切换进入后开始入口对话")
	t.expect_true(bool(panel.get("_active")), "入口对话正在播放")
	home2.free()

	# 门的 change_transition：目标文件/入口来自 Scenes.json，而不是脚本写死
	var home3 = packed.instantiate()
	home3.set("interaction_path", FIXTURE)
	home3._ready()
	var panel3 = home3.get("_panel")
	panel3._ready()
	t.expect(str(home3.call("_transition_text", "leave_home")),
		"你抓起钥匙，推开门。闷热的夜风扑面而来，远处传来一声闷雷。", "过渡文字来自 Scenes.json")
	t.expect_true(home3.call("_apply_transition", "leave_home"), "门转场执行成功")
	t.expect(panel3.get("current_dialogue_path"), "res://Text/Accidental discharge of firearms.json", "门转场加载剧情文件")
	var door_index := int(panel3.get("current_index"))
	t.expect(str(panel3.get("dialogues")[door_index].get("dialogue_name", "")), "Accidental.001", "门转场从入口开始")
	home3.free()

	# 等待对话期间场景仍可操作，但技能栏闸门拒绝打开。
	var wait_path := "user://tutorial_wait_unlock_test.json"
	JsonHelper.save_json_file(wait_path, [
		{
			"DialogueName": "WaitProbe.001",
			"content": "",
			"links": null,
			"wait": {
				"branches": [
					{"if": [["bool", "tutorial_wait_probe", "==", true]], "links": "WaitProbe.002"},
				],
			},
		},
		{"DialogueName": "WaitProbe.002", "content": "继续", "links": null},
	])
	var wait_home = packed.instantiate()
	wait_home.set("interaction_path", "res://Text/tutorial_home_interactions.json")
	wait_home._ready()
	var wait_panel = wait_home.get("_panel")
	wait_panel._ready()
	GameState.vars["tutorial_wait_probe"] = false
	wait_panel.load_dialogue_file(wait_path)
	t.expect_true(wait_panel.start_dialogue("WaitProbe.001"), "进入等待节点")
	t.expect_true(wait_panel.is_waiting(), "等待节点已暂停")
	t.expect_false(bool(wait_home.get("_locked")), "等待时场景解锁")
	t.expect_false(SkillManager.can_open_toolbar(), "对话等待时技能栏闸门拒绝")
	wait_home.call("_on_hotspot", "desk")
	t.expect_false(bool(wait_home.get("_locked")), "点击无动作物件后仍解锁")
	wait_home.free()
	GameState.vars.erase("tutorial_wait_probe")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(wait_path))

	# 状态定义默认值：用独立临时文件验证，不依赖具体场景数据。
	var temp_path := "user://state_defaults_test.json"
	JsonHelper.save_json_file(temp_path, {
		"version": 1,
		"scene_id": "DefaultsTest",
		"variables": [
			{"name": "defaults_test_flag", "type": "flag", "default": true},
			{"name": "defaults_test_num", "type": "num", "default": 7},
		],
	})
	GameState.vars.erase("defaults_test_flag")
	GameState.vars.erase("defaults_test_num")
	GameState.apply_state_defaults("DefaultsTest", temp_path)
	t.expect_true(bool(GameState.vars.get("defaults_test_flag", false)), "状态默认值：flag")
	t.expect(int(GameState.vars.get("defaults_test_num", 0)), 7, "状态默认值：num")
	GameState.vars.erase("defaults_test_flag")
	GameState.vars.erase("defaults_test_num")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(temp_path))

	SkillManager.reset_for_test()
	for key in RESET_FLAGS:
		GameState.vars.erase(key)
