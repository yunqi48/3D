extends RefCounted

## SkillManager：单例状态机、资源扣除时机、无退款、互斥。

const TEMP_SKILLS := "user://skill_manager_skills_test.json"
const TEMP_OVERLAY := "user://skill_manager_overlay_test.json"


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

	var old_path := CharacterDB.path
	var old_override_path := CharacterDB.override_path
	var old_override_enabled := CharacterDB.override_enabled
	CharacterDB.override_path = TEMP_OVERLAY
	CharacterDB.override_enabled = true
	if FileAccess.file_exists(TEMP_OVERLAY):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_OVERLAY))
	CharacterDB.path = "user://skill_manager_characters_test.json"
	JsonHelper.save_json_file(CharacterDB.path, [
		{
			"pid": 2, "name": "测试", "is_player": true,
			"sheet": {
				"age": 30,
				"characteristics": {"STR": 60, "CON": 60, "SIZ": 55, "DEX": 75, "APP": 50, "INT": 50, "POW": 60, "EDU": 55},
				"luck": 45, "skills": {}, "credit_rating": 15,
			},
		},
	])
	CharacterDB.reload_from_disk()
	SkillManager.reset_for_test()

	var graph := {
		"nodes": [
			{"id": "evt", "type": "hotspot_event"},
			{"id": "check", "type": "skill_check", "skill": "侦查", "difficulty": "regular"},
			{"id": "ok", "type": "end"},
			{"id": "bad", "type": "end"},
		],
		"edges": [
			{"from": "evt", "from_pin": "exec", "to": "check", "to_pin": "exec"},
			{"from": "check", "from_pin": "success", "to": "ok", "to_pin": "exec"},
			{"from": "check", "from_pin": "failure", "to": "bad", "to_pin": "exec"},
		],
	}
	var target = SkillTarget.new()
	target.id = "desk"
	target.kind = "hotspot"
	target.graph_callable = func(_skill: String) -> Dictionary: return graph
	SkillManager.set_test_target(target)
	SkillManager.set_test_adapter(_FakeAdapter.new())

	var sheet = CharacterDB.active_sheet()
	var before: int = sheet.resource_value("MP")
	t.expect_true(SkillManager.request_execute("侦查", target), "合法请求启动")
	t.expect(sheet.resource_value("MP"), before - 1, "启动后扣 1 点 MP")
	t.expect_true(FileAccess.file_exists(TEMP_OVERLAY), "技能消耗写入 user:// 覆盖层")
	if FileAccess.file_exists(TEMP_OVERLAY):
		var overlay = JsonHelper.read_json_file(TEMP_OVERLAY)
		var saved_mp := int(overlay.get("characters", {}).get("2", {}).get("resources", {}).get("MP", -1))
		t.expect(saved_mp, before - 1, "覆盖层保存扣除后的 MP")
	t.expect_true(SkillManager.is_busy(), "执行中")
	t.expect_false(SkillManager.request_execute("侦查", target), "执行中拒绝第二个技能")
	SkillManager.cancel_current("test_cancel")
	t.expect_false(SkillManager.is_busy(), "取消后回到空闲")
	# save_runtime() 不复制缓存；重新取一次当前角色卡仍然更稳妥。
	sheet = CharacterDB.active_sheet()
	t.expect(sheet.resource_value("MP"), before - 1, "取消不退款")

	# 资源不足：不启动、不扣费
	sheet.set_resource("MP", 0)
	var before2: int = sheet.resource_value("MP")
	t.expect_false(SkillManager.request_execute("侦查", target), "资源不足拒绝")
	t.expect(sheet.resource_value("MP"), before2, "资源不足不扣费")
	t.expect_false(SkillManager.is_busy(), "资源不足保持空闲")

	# 无效目标（没有对应技能图）：不启动、不扣费。
	sheet.set_resource("MP", 5)
	var invalid_target = SkillTarget.new()
	invalid_target.id = "sofa"
	invalid_target.kind = "hotspot"
	invalid_target.graph_callable = func(_skill: String) -> Dictionary: return {}
	SkillManager.set_test_target(invalid_target)
	var before3: int = sheet.resource_value("MP")
	t.expect_false(SkillManager.request_execute("侦查", invalid_target), "无技能图目标拒绝")
	t.expect(sheet.resource_value("MP"), before3, "无效目标不扣费")
	t.expect_false(SkillManager.is_busy(), "无效目标保持空闲")

	SkillManager.reset_for_test()
	CharacterDB.override_path = old_override_path
	CharacterDB.override_enabled = old_override_enabled
	CharacterDB.path = old_path
	CharacterDB.reload_from_disk()
	if FileAccess.file_exists(TEMP_OVERLAY):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_OVERLAY))
	SkillConfig.path = old_skills_path
	SkillConfig.reload_from_disk()
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://skill_manager_characters_test.json"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_SKILLS))


class _FakeAdapter:
	extends Node

	func is_skill_blocked() -> bool: return false

	func get_dialogue_panel(): return null

	func create_skill_runner():
		# 只创建 runner；信号由 SkillExecutor 统一接线。
		return preload("res://Sctipt/SceneInteraction/InteractionRunner.gd").new()

	func play_skill_dialogue(_entry: String, _path: String, _done: Callable, _cancel: Callable) -> void:
		_done.call()

	func show_skill_text(_text: String) -> void: pass

	func set_skill_lock(_locked: bool) -> void: pass

	func get_skill_context() -> Dictionary: return {}

	func unlock_skill_hotspot(_hotspot_id: String) -> void: pass

	func run_skill_transition(_transition_id: String) -> void: pass

	func leave_skill_scene() -> void: pass
