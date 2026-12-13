extends RefCounted

## 技能成功动作改由交互文件的 skill_graphs 驱动，经 SkillManager 执行：
## - 点击热点不会自动检定；
## - 技能图里的 skill_check 使用全局结果卡；
## - 成功分支的 show_text / set_flag 由 runner 执行。

const FIXTURE := "res://tests/fixtures/tutorial_home_interactions.json"
const TEMP := "user://skill_graphs_tutorial_test.json"
const TEMP_CHARS := "user://skill_graphs_chars.json"
const TEMP_SKILLS := "user://skill_graphs_skills.json"
const SCENE := "res://Scene/tutorial_home.tscn"
const VAR := "test_skill_cola"


func run(t) -> void:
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
		},
	})
	SkillConfig.reload_from_disk()

	var data: Dictionary = JsonHelper.read_json_file(FIXTURE)
	t.expect_true(not data.is_empty(), "读取交互夹具")
	if data.is_empty():
		return
	data["hotspots"]["desk"] = {
		"label": "书桌",
		"mode": "object",
		"content": "桌子上比较乱",
		"states": [{"default": true, "text": "桌子上比较乱"}],
		"skill_graphs": {
			"侦查": {
				"nodes": [
					{"id": "evt", "type": "hotspot_event"},
					{"id": "check", "type": "skill_check", "skill": "侦查", "difficulty": "regular"},
					{"id": "ok_text", "type": "show_text", "text": "找到了可乐"},
					{"id": "set_var", "type": "set_flag", "kind": "bool", "name": VAR, "op": "set", "value": true},
					{"id": "fail_text", "type": "show_text", "text": "什么也没找到"},
					{"id": "ok_end", "type": "end"},
					{"id": "fail_end", "type": "end"},
				],
				"edges": [
					{"from": "evt", "from_pin": "exec", "to": "check", "to_pin": "exec"},
					{"from": "check", "from_pin": "success", "to": "ok_text", "to_pin": "exec"},
					{"from": "ok_text", "from_pin": "exec", "to": "set_var", "to_pin": "exec"},
					{"from": "set_var", "from_pin": "exec", "to": "ok_end", "to_pin": "exec"},
					{"from": "check", "from_pin": "failure", "to": "fail_text", "to_pin": "exec"},
					{"from": "fail_text", "from_pin": "exec", "to": "fail_end", "to_pin": "exec"},
				],
			},
		},
	}
	JsonHelper.save_json_file(TEMP, data)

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
	GameState.vars.erase(VAR)

	var packed = load(SCENE)
	t.expect_true(packed != null, "教程场景可加载")
	var home = packed.instantiate()
	home.set("interaction_path", TEMP)
	home._ready()

	# 点击热点本身不会执行技能图
	home.call("_on_hotspot", "desk")
	t.expect_false(bool(GameState.vars.get(VAR, false)), "点击书桌不会自动拿到可乐")

	var targets: Dictionary = SkillManager.get_detector().get("_targets")
	t.expect_true(targets.has("desk"), "书桌目标已注册")
	var target = targets["desk"]
	t.expect_false(target.graph_for("侦查").is_empty(), "书桌有侦查技能图")

	var sheet = CharacterDB.active_sheet()
	var before: int = sheet.resource_value("MP")
	t.expect_true(SkillManager.request_execute("侦查", target), "启动侦查技能图")
	t.expect_true(SkillManager.has_pending_check(), "技能检定使用全局结果卡")
	t.expect(sheet.resource_value("MP"), before - 1, "启动后扣除资源")
	SkillManager.force_resolve_check_for_test(true)
	t.expect_true(bool(GameState.vars.get(VAR, false)), "成功分支设置变量")
	t.expect_false(SkillManager.is_busy(), "技能图自然结束")
	var speak: RichTextLabel = home.get("_panel").get_node("DialogueBox/Margin/VBox/Line/SpeakText")
	t.expect(speak.text, "找到了可乐", "成功分支显示文本")

	# 失败分支不设置变量
	GameState.vars[VAR] = false
	t.expect_true(SkillManager.request_execute("侦查", target), "再次启动侦查技能图")
	SkillManager.force_resolve_check_for_test(false)
	t.expect_false(bool(GameState.vars.get(VAR, false)), "失败分支不设置变量")
	t.expect(speak.text, "什么也没找到", "失败分支显示文本")

	home.free()
	SkillManager.reset_for_test()
	CharacterDB.path = old_path
	CharacterDB.reload_from_disk()
	SkillConfig.path = old_skills_path
	SkillConfig.reload_from_disk()
	GameState.vars.erase(VAR)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_CHARS))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_SKILLS))
