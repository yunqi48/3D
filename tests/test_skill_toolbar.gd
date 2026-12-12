extends RefCounted

## 全局技能栏：按钮来自配置、Tab 闸门、拖拽保持可见、资源不足禁用。

const ToolbarScript := preload("res://Dode/SkillToolbar.gd")
const TEMP_CHARS := "user://skill_toolbar_chars.json"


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
	var adapter = _Adapter.new()
	SkillManager.set_test_adapter(adapter)
	InputManager.ui_open_gate = func() -> bool: return SkillManager.can_open_toolbar()
	InputManager.set_ui_open(false)

	var toolbar = ToolbarScript.new()
	toolbar.manager = SkillManager
	toolbar.refresh()
	t.expect(toolbar.get("_buttons").size(), 2, "按配置生成技能按钮")
	t.expect_false(toolbar.visible, "默认隐藏")

	# Tab 打开
	InputManager.toggle_ui_for_test()
	toolbar.call("_sync_visibility")
	t.expect_true(InputManager.ui_open(), "闸门允许时 Tab 打开")
	t.expect_true(toolbar.visible, "Tab 打开后技能栏可见")
	t.expect_false(toolbar.get("_buttons")["侦查"].disabled, "MP 足够时按钮可用")

	# 对话 active / 场景阻挡：闸门拒绝，Tab 不打开
	InputManager.set_ui_open(false)
	adapter.blocked = true
	t.expect_false(SkillManager.can_open_toolbar(), "阻挡时闸门拒绝")
	InputManager.toggle_ui_for_test()
	t.expect_false(InputManager.ui_open(), "阻挡时 Tab 不打开")
	toolbar.call("_sync_visibility")
	t.expect_false(toolbar.visible, "阻挡时技能栏隐藏")
	adapter.blocked = false

	# 拖动中强制可见；松手后按 Tab 状态收起
	t.expect_false(InputManager.ui_open(), "确认 Tab 处于关闭")
	toolbar.begin_drag("侦查")
	t.expect_true(toolbar.dragging, "拖拽中")
	t.expect_true(toolbar.visible, "拖拽时强制可见")
	toolbar.end_drag(false)
	t.expect_false(toolbar.dragging, "结束拖拽")
	t.expect_false(toolbar.visible, "Tab 关闭时收起")

	# 资源不足：按钮禁用
	var sheet = CharacterDB.active_sheet()
	sheet.set_resource("MP", 0)
	toolbar.refresh()
	t.expect_true(toolbar.get("_buttons")["侦查"].disabled, "资源不足时按钮禁用")

	toolbar.free()
	adapter.free()
	SkillManager.reset_for_test()
	InputManager.ui_open_gate = Callable()
	InputManager.set_ui_open(false)
	CharacterDB.path = old_path
	CharacterDB.reload_from_disk()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_CHARS))


class _Adapter:
	extends Node
	var blocked := false

	func is_skill_blocked() -> bool: return blocked

	func get_dialogue_panel(): return null
