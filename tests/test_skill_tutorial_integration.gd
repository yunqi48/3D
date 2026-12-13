extends RefCounted

## 全局技能系统集成：单例、tutorial 目标、扣费/不退款、场景切换取消、
## 对话节点/选项检定共用同一张结果卡。

const SCENE := "res://Scene/tutorial_home.tscn"
const TEMP_CHARS := "user://skill_integration_chars.json"
const TEMP_DIALOGUE := "user://skill_integration_dialogue.json"
const TEMP_SKILLS := "user://skill_integration_skills.json"
const FLAGS := [
	"cola", "home_investigated_spot", "home_investigated_listen",
	"message", "home_found_keys", "home_heard_message", "coat_first_click",
	"cola_taken", "home_key",
]


func run(t) -> void:
	# 1. SkillManager 是唯一 autoload 实例
	var root = Engine.get_main_loop().root
	var instances := 0
	for child in root.get_children():
		if str(child.name) == "SkillManager":
			instances += 1
	t.expect(instances, 1, "SkillManager 只有一个 autoload 实例")
	t.expect(root.get_node_or_null("SkillManager"), SkillManager, "全局单例可访问")

	var old_skills_path := SkillConfig.path
	SkillConfig.path = TEMP_SKILLS
	JsonHelper.save_json_file(TEMP_SKILLS, {
		"version": 1,
		"skills": {
			"侦查": {
				"display_name": "侦查",
				"mode": "drag",
				"target_kinds": ["hotspot"],
				"cost": {"resource": "MP", "amount": 1},
				"interaction": {"default_graph": ""},
			},
			"聆听": {
				"display_name": "聆听",
				"mode": "instant",
				"target_kinds": [],
				"cost": {"resource": "MP", "amount": 1},
				"interaction": {"default_graph": "skill_listen_default"},
			},
		},
	})
	SkillConfig.reload_from_disk()

	var old_path := CharacterDB.path
	CharacterDB.path = TEMP_CHARS
	JsonHelper.save_json_file(TEMP_CHARS, [
		{
			"pid": 2, "name": "测试", "is_player": true,
			"sheet": {
				"age": 30,
				"characteristics": {"STR": 60, "CON": 60, "SIZ": 55, "DEX": 75, "APP": 50, "INT": 50, "POW": 60, "EDU": 55},
				"luck": 45, "skills": {"侦查": 60, "聆听": 50}, "credit_rating": 15,
			},
		},
	])
	CharacterDB.reload_from_disk()
	SkillManager.reset_for_test()
	for key in FLAGS:
		GameState.vars.erase(key)

	var home = load(SCENE).instantiate()
	home.set("interaction_path", "res://Text/tutorial_home_interactions.json")
	home._ready()
	t.expect_true(home.get_node_or_null("SkillPanel") == null, "旧 SkillPanel 已移除")
	t.expect_false(home.has_method("_unlock_skill"), "旧 _unlock_skill 已移除")

	var targets: Dictionary = SkillManager.get_detector().get("_targets")
	t.expect_true(targets.has("desk"), "tutorial 注册 desk 目标")
	t.expect_true(targets.has("machine"), "tutorial 注册 machine 目标")
	t.expect_false(targets["desk"].graph_for("侦查").is_empty(), "desk 有侦查技能图")

	var checks: Array = []
	var on_check := func(result: Dictionary) -> void: checks.append(result)
	GameState.check_resolved.connect(on_check)

	# 2. 侦查拖到书桌：扣 1、结果卡、成功分支、不退款、互斥
	var before: int = CharacterDB.active_sheet().resource_value("MP")
	t.expect_true(SkillManager.request_execute("侦查", targets["desk"]), "拖拽侦查到书桌")
	t.expect_true(SkillManager.is_busy(), "执行中")
	t.expect_true(SkillManager.has_pending_check(), "出现全局结果卡")
	t.expect_true(bool(SkillManager._check_popup.visible), "结果卡可见")
	t.expect(CharacterDB.active_sheet().resource_value("MP"), before - 1, "启动后扣 1 点 MP")
	t.expect_false(SkillManager.request_execute("侦查", targets["desk"]), "执行中拒绝第二次技能")
	t.expect(checks.size(), 1, "GameState.check_resolved 仍然发出")
	SkillManager.force_resolve_check_for_test(true)
	t.expect_false(SkillManager.is_busy(), "成功分支自然结束")
	t.expect_true(bool(GameState.vars.get("cola", false)), "成功设置 cola")
	t.expect_true(bool(GameState.vars.get("home_investigated_spot", false)), "成功设置解锁标记")
	t.expect(CharacterDB.active_sheet().resource_value("MP"), before - 1, "结束后不退款")

	# 3. 失败分支也不退款
	t.expect_true(SkillManager.request_execute("侦查", targets["desk"]), "再次执行")
	SkillManager.force_resolve_check_for_test(false)
	t.expect(CharacterDB.active_sheet().resource_value("MP"), before - 2, "失败也不退款")

	# 4. 即时型技能走 default_graph
	t.expect_true(SkillManager.request_execute("聆听", null), "即时型聆听启动")
	t.expect_true(SkillManager.has_pending_check(), "即时型也走全局结果卡")
	SkillManager.force_resolve_check_for_test(true)
	t.expect_true(bool(GameState.vars.get("message", false)), "即时型默认图设置 message")

	# 5. 场景切换取消执行，且不退款
	var mp_before_cancel: int = CharacterDB.active_sheet().resource_value("MP")
	t.expect_true(SkillManager.request_execute("侦查", targets["desk"]), "第三次执行")
	t.expect_true(SkillManager.has_pending_check(), "第三次 pending")
	TransitionController.transition_started.emit("integration_transition")
	t.expect_false(SkillManager.is_busy(), "场景切换取消执行")
	t.expect_false(SkillManager.has_pending_check(), "场景切换清空结果卡")
	t.expect(CharacterDB.active_sheet().resource_value("MP"), mp_before_cancel - 1, "场景切换不退款")
	GameState.check_resolved.disconnect(on_check)
	SkillManager.unregister_scene_adapter(home)
	home.free()

	# 6. 对话节点/选项检定共用同一张结果卡；mainpanle 不再自建结果卡
	JsonHelper.save_json_file(TEMP_DIALOGUE, [
		{
			"DialogueName": "Check.001", "content": "",
			"check": {"skill": "侦查", "difficulty": "regular", "success": "Check.ok", "failure": "Check.bad"},
		},
		{"DialogueName": "Check.ok", "content": ""},
		{"DialogueName": "Check.bad", "content": ""},
		{
			"DialogueName": "Choice.001", "content": "",
			"choices": [
				{"text": "试试", "check": {"skill": "侦查", "difficulty": "regular"}, "links": "Check.bad"},
			],
		},
	])
	var panel = load("res://Scene/mainpanle.tscn").instantiate()
	panel.set("dialogue_path", TEMP_DIALOGUE)
	panel._ready()
	t.expect_true(panel.get("_check_popup") == null, "mainpanle 不再创建自己的结果卡")
	t.expect_true(panel.start_dialogue("Check.001"), "启动节点检定")
	t.expect_true(SkillManager.has_pending_check(), "节点检定进入全局结果卡")
	SkillManager.force_resolve_check_for_test(true)
	t.expect(panel.get("current_index"), 1, "节点检定成功跳转")
	var choice: Dictionary = panel.get("dialogues")[3]["choices"][0]
	panel.call("_on_choice_selected", choice)
	t.expect_true(SkillManager.has_pending_check(), "选项检定进入同一张结果卡")
	SkillManager.force_resolve_check_for_test(false)
	t.expect(panel.get("current_index"), 2, "选项检定失败跳转")

	# 7. 切换对话会话时清理未完成的结果卡
	t.expect_true(panel.start_dialogue("Check.001"), "再次进入节点检定")
	t.expect_true(SkillManager.has_pending_check(), "结果卡等待中")
	t.expect_true(panel.start_dialogue("Choice.001"), "切换对话会话")
	t.expect_false(SkillManager.has_pending_check(), "切换会话丢弃未完成结果卡")
	panel.free()

	SkillManager.reset_for_test()
	CharacterDB.path = old_path
	CharacterDB.reload_from_disk()
	SkillConfig.path = old_skills_path
	SkillConfig.reload_from_disk()
	for key in FLAGS:
		GameState.vars.erase(key)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_CHARS))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_DIALOGUE))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_SKILLS))
