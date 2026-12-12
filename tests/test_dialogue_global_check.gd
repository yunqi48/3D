extends RefCounted

## 对话节点级 / 选项级 check 全部走 SkillManager 的全局结果卡；
## mainpanle 不再创建自己的 CheckPopup，GameState.check_resolved 仍对外发出。

const TEMP_DIALOGUE := "user://dialogue_global_check_test.json"
const TEMP_CHARS := "user://dialogue_global_check_chars.json"


func run(t) -> void:
	var old_path := CharacterDB.path
	CharacterDB.path = TEMP_CHARS
	JsonHelper.save_json_file(TEMP_CHARS, [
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
				{
					"text": "试试",
					"check": {"skill": "侦查", "difficulty": "regular", "success": "Check.ok"},
					"links": "Check.bad",
				},
			],
		},
	])

	# 1. 对话节点级 check
	var panel = _new_panel()
	t.expect_true(panel.start_dialogue("Check.001"), "启动节点检定")
	t.expect_true(SkillManager.has_pending_check(), "节点检定进入全局结果卡")
	SkillManager.force_resolve_check_for_test(true)
	t.expect(panel.get("current_index"), 1, "成功进入 success 目标")

	t.expect_true(panel.start_dialogue("Check.001"), "重新启动节点检定")
	t.expect_true(SkillManager.has_pending_check(), "再次进入全局结果卡")
	SkillManager.force_resolve_check_for_test(false)
	t.expect(panel.get("current_index"), 2, "失败进入 failure 目标")
	panel.free()

	# 2. 选项级 check（failure 回退到选项 links）
	var panel2 = _new_panel()
	t.expect_true(panel2.start_dialogue("Choice.001"), "启动选项节点")
	var choice: Dictionary = panel2.get("dialogues")[3]["choices"][0]
	panel2.call("_on_choice_selected", choice)
	t.expect_true(SkillManager.has_pending_check(), "选项检定进入全局结果卡")
	SkillManager.force_resolve_check_for_test(false)
	t.expect(panel2.get("current_index"), 2, "选项失败回退到 links 目标")
	panel2.free()

	# 3. GameState.check_resolved 仍然发出（RoomExplorationSession 依赖）
	var results: Array = []
	var cb := func(r: Dictionary) -> void: results.append(r)
	GameState.check_resolved.connect(cb)
	t.expect_true(SkillManager.request_check("侦查", "regular"), "request_check 接受")
	t.expect(results.size(), 1, "check_resolved 仍然发出")
	SkillManager.force_resolve_check_for_test(true)
	GameState.check_resolved.disconnect(cb)

	# 4. mainpanle 不再创建自己的结果卡
	var panel3 = _new_panel()
	t.expect_true(panel3.get("_check_popup") == null, "mainpanle 不再创建 CheckPopup")
	panel3.free()

	SkillManager.reset_for_test()
	CharacterDB.path = old_path
	CharacterDB.reload_from_disk()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_DIALOGUE))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_CHARS))


func _new_panel():
	var panel = load("res://Scene/mainpanle.tscn").instantiate()
	panel.set("dialogue_path", TEMP_DIALOGUE)
	panel._ready()
	return panel
