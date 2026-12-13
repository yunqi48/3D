extends RefCounted

## 顶部技能栏：动态按钮、52×52 统一尺寸、视觉状态、按住 Tab 展开、拖拽图标跟随。

const ToolbarScript := preload("res://Dode/SkillToolbar.gd")
const TEMP_CHARS := "user://skill_toolbar_chars.json"
const TEMP_SKILLS := "user://skill_toolbar_skills.json"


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
	var adapter = _Adapter.new()
	SkillManager.set_test_adapter(adapter)
	InputManager.ui_open_gate = func() -> bool: return SkillManager.can_open_toolbar()
	InputManager.set_ui_open(false)

	var toolbar = ToolbarScript.new()
	toolbar.manager = SkillManager
	toolbar.refresh()

	# 结构与样式
	var buttons: Dictionary = toolbar.get("_buttons")
	t.expect(buttons.size(), 2, "按配置生成技能按钮")
	t.expect_false(toolbar.visible, "默认隐藏")
	var panel: PanelContainer = toolbar.get("_panel")
	t.expect_true(panel.has_theme_stylebox_override("panel"), "技能栏有深色半透明背景")
	t.expect_true(is_equal_approx(panel.anchor_left, 0.5), "顶部水平居中")
	t.expect_true(is_equal_approx(panel.anchor_top, 0.0), "固定在屏幕顶部")
	t.expect(panel.custom_minimum_size.x, ToolbarScript.MAX_WIDTH, "面板最大宽度")
	t.expect(toolbar.get("_title_label").text, "鉴定技能", "技能栏标题")
	t.expect_true(toolbar.get("_skill_box") is HBoxContainer, "技能横向排列")
	t.expect_true(toolbar.get("_hint_label").text.contains("Tab"), "底部操作提示")

	var drag_button: Button = buttons["侦查"]
	var instant_button: Button = buttons["聆听"]
	t.expect(drag_button.custom_minimum_size, Vector2(52, 52), "拖动型按钮 52×52")
	t.expect(instant_button.custom_minimum_size, Vector2(52, 52), "即时型按钮 52×52")
	t.expect_true(drag_button.has_theme_stylebox_override("hover"), "悬停样式统一")
	t.expect_true(drag_button.has_theme_stylebox_override("pressed"), "按下样式统一")
	t.expect_true(drag_button.has_theme_stylebox_override("disabled"), "禁用样式统一")
	t.expect_true(drag_button.button_down.get_connections().size() > 0, "拖动型在按下时启动")
	t.expect_false(drag_button.pressed.get_connections().size() > 0, "拖动型不接点击")
	t.expect_true(instant_button.pressed.get_connections().size() > 0, "即时型在点击时执行")
	t.expect_false(instant_button.button_down.get_connections().size() > 0, "即时型不接按下")

	# 信号回调中刷新不能崩溃
	var probe := Button.new()
	toolbar.get("_skill_box").add_child(probe)
	probe.pressed.connect(func() -> void: toolbar.refresh())
	probe.pressed.emit()
	t.expect_true(is_instance_valid(toolbar), "信号回调中刷新不崩溃")

	# 拖动：按下即开始，图标跟随鼠标，拖拽期间保持可见
	drag_button = toolbar.get("_buttons")["侦查"]
	drag_button.button_down.emit()
	t.expect_true(toolbar.dragging, "按下技能按钮立即进入拖拽")
	t.expect_true(toolbar.visible, "拖拽期间技能栏保持展开")
	t.expect_true(drag_button.disabled, "拖拽期间禁用技能按钮")
	var icon: PanelContainer = toolbar.get("_drag_icon")
	t.expect_true(icon != null and icon.visible, "DragIcon 显示")
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(100, 80)
	toolbar._input(motion)
	t.expect(icon.position, Vector2(100, 80) - Vector2(26, 26), "DragIcon 跟随鼠标")
	toolbar.end_drag(false)
	t.expect_false(toolbar.dragging, "取消拖拽后恢复")
	t.expect_false(toolbar.visible, "Tab 关闭时收起")
	t.expect_false(icon.visible, "DragIcon 隐藏")

	# 无效目标释放：不启动技能、不扣资源
	var sheet = CharacterDB.active_sheet()
	var before: int = sheet.resource_value("MP")
	toolbar.begin_drag("侦查")
	toolbar.end_drag(true, Vector2(99999, 99999))
	t.expect_false(SkillManager.is_busy(), "无效目标不启动技能")
	t.expect(sheet.resource_value("MP"), before, "无效目标不扣除资源")

	# 按住 Tab 展开
	InputManager.set_ui_open(true)
	toolbar.call("_sync_visibility")
	t.expect_true(InputManager.ui_open(), "按住 Tab 打开 UI")
	t.expect_true(toolbar.visible, "按住 Tab 展开技能栏")
	InputManager.set_ui_open(false)
	toolbar.call("_sync_visibility")
	t.expect_false(toolbar.visible, "松开 Tab 收起技能栏")

	# 对话/阻挡时闸门拒绝，Tab 不展开
	adapter.blocked = true
	t.expect_false(SkillManager.can_open_toolbar(), "阻挡时闸门拒绝")
	InputManager.toggle_ui_for_test()
	t.expect_false(InputManager.ui_open(), "阻挡时 Tab 不打开")
	toolbar.call("_sync_visibility")
	t.expect_false(toolbar.visible, "阻挡时技能栏隐藏")
	adapter.blocked = false

	# 资源不足：按钮禁用并提示
	sheet.set_resource("MP", 0)
	toolbar.refresh()
	var disabled_button: Button = toolbar.get("_buttons")["侦查"]
	t.expect_true(disabled_button.disabled, "资源不足时按钮禁用")
	t.expect_true(disabled_button.tooltip_text.contains("资源不足"), "资源不足提示")

	toolbar.free()
	adapter.free()
	SkillManager.reset_for_test()
	InputManager.ui_open_gate = Callable()
	InputManager.set_ui_open(false)
	CharacterDB.path = old_path
	CharacterDB.reload_from_disk()
	SkillConfig.path = old_skills_path
	SkillConfig.reload_from_disk()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_CHARS))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_SKILLS))


class _Adapter:
	extends Node
	var blocked := false

	func is_skill_blocked() -> bool: return blocked

	func get_dialogue_panel(): return null
