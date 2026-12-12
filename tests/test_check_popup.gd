extends RefCounted

## 全局检定结果卡：卡片背景、暗色遮罩、居中按钮、结果文本。

const POPUP := preload("res://Dode/CheckPopup.gd")


func run(t) -> void:
	var popup = POPUP.new()
	popup._ensure_ui()
	var panel: PanelContainer = popup.get("_panel")
	var button: Button = popup.get("_button")
	t.expect_true(panel != null, "结果卡面板存在")
	t.expect_true(panel.has_theme_stylebox_override("panel"), "结果卡有自定义背景")
	t.expect_true(popup.get("_dim") is ColorRect, "有暗色遮罩")
	t.expect(button.size_flags_horizontal, Control.SIZE_SHRINK_CENTER, "继续按钮居中而不是拉满")
	t.expect_true(panel.custom_minimum_size.x >= 420, "结果卡宽度可读")

	popup.show_result({
		"skill": "侦查",
		"success": true,
		"level_name": "常规成功",
		"roll": 42,
		"target": 60,
		"difficulty": "regular",
	})
	t.expect(popup.get("_title").text, "侦查检定", "结果卡标题")
	t.expect_true(popup.get("_body").text.contains("常规成功"), "结果卡显示成功等级")
	t.expect_true(popup.get("_body").text.contains("D100 = 42"), "结果卡显示骰值")
	popup.free()
