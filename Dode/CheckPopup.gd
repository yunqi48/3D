extends Control

## 技能检定结果卡：盖在对话面板上，点“继续”后恢复对话推进。
## 3D 骰子以后接同一份 GameState.check_resolved 数据，不用改对话逻辑。

signal dismissed

var _dim: ColorRect
var _panel: PanelContainer
var _title: Label
var _body: RichTextLabel
var _button: Button


func _ready() -> void:
	_ensure_ui()


## --script 测试模式下节点 _ready 可能不执行，show_result 前兜底构建一次。
func _ensure_ui() -> void:
	if _panel != null:
		return
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	# 半透明遮罩：让结果卡从房间背景里分离出来。
	_dim = ColorRect.new()
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.color = Color(0, 0, 0, 0.55)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dim)

	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_panel.custom_minimum_size = Vector2(420, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.07, 0.96)
	style.set_border_width_all(2)
	style.border_color = Color(1, 1, 1, 0.16)
	style.set_corner_radius_all(10)
	style.content_margin_left = 20
	style.content_margin_top = 16
	style.content_margin_right = 20
	style.content_margin_bottom = 16
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	_panel.add_child(box)

	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 22)
	_title.add_theme_color_override("font_color", Color(1, 0.72156864, 0.3019608))
	box.add_child(_title)

	_body = RichTextLabel.new()
	_body.bbcode_enabled = true
	_body.fit_content = true
	_body.scroll_active = false
	_body.custom_minimum_size = Vector2(0, 110)
	_body.add_theme_font_size_override("normal_font_size", 18)
	box.add_child(_body)

	_button = Button.new()
	_button.text = "继续"
	_button.add_theme_font_size_override("font_size", 18)
	_button.custom_minimum_size = Vector2(120, 38)
	_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_button.pressed.connect(_dismiss)
	box.add_child(_button)

	hide()


func show_result(result: Dictionary) -> void:
	_ensure_ui()
	_title.text = "%s检定" % str(result.get("skill", ""))
	var ok := bool(result.get("success", false))
	var color := "#7fd88f" if ok else "#ff6b6b"
	var difficulty := str(result.get("difficulty", "regular"))
	var difficulty_text: String = str({"regular": "常规", "hard": "困难", "extreme": "极难"}.get(difficulty, difficulty))
	_body.text = "[color=#%s]%s[/color]\nD100 = %d    目标 ≤ %d\n需要：%s成功" % [
		color, str(result.get("level_name", "")), int(result.get("roll", 0)),
		int(result.get("target", 0)), difficulty_text,
	]
	show()
	if is_inside_tree():
		_button.grab_focus()


func _dismiss() -> void:
	# 释放焦点：否则空格/回车会继续激活这张已隐藏的“继续”按钮，
	# 既可能重复触发 dismissed，也会干扰对话推进。
	_button.release_focus()
	hide()
	dismissed.emit()
