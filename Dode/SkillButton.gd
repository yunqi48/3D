extends Button

## 可复用的技能按钮：52×52 正方形，名称居中，右下角显示消耗。
## 视觉状态（正常/悬停/按下/禁用）在这里统一配置，SkillToolbar 只负责生成与接线。

const SIZE := 52

var skill_id := ""


func setup(id: String, display_name: String, cost_text: String, is_disabled: bool) -> void:
	skill_id = id
	text = display_name
	custom_minimum_size = Vector2(SIZE, SIZE)
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	focus_mode = Control.FOCUS_NONE
	disabled = is_disabled
	add_theme_font_size_override("font_size", 14)
	_apply_styles(is_disabled)

	var cost := Label.new()
	cost.text = cost_text
	cost.name = "CostLabel"
	cost.add_theme_font_size_override("font_size", 10)
	cost.add_theme_color_override("font_color", Color(0.76, 0.73, 0.67, 0.9) if not is_disabled else Color(0.55, 0.53, 0.50, 0.8))
	cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cost.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	cost.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	cost.grow_vertical = Control.GROW_DIRECTION_BEGIN
	cost.offset_left = -46
	cost.offset_top = -18
	cost.offset_right = -4
	cost.offset_bottom = -2
	add_child(cost)

	if is_disabled:
		modulate = Color(0.82, 0.82, 0.82, 0.85)


func _apply_styles(is_disabled: bool) -> void:
	add_theme_stylebox_override("normal", _style(Color(0.13, 0.13, 0.17, 0.92), Color(1, 1, 1, 0.18)))
	add_theme_stylebox_override("hover", _style(Color(0.20, 0.19, 0.23, 0.97), Color(1, 0.72, 0.30, 0.85)))
	add_theme_stylebox_override("pressed", _style(Color(0.08, 0.08, 0.11, 1.0), Color(1, 0.72, 0.30, 1.0)))
	add_theme_stylebox_override("disabled", _style(Color(0.10, 0.10, 0.12, 0.55), Color(1, 1, 1, 0.08)))
	add_theme_color_override("font_color", Color(0.92, 0.90, 0.86))
	add_theme_color_override("font_hover_color", Color(1.0, 0.85, 0.55))
	add_theme_color_override("font_pressed_color", Color(1.0, 0.78, 0.40))
	add_theme_color_override("font_disabled_color", Color(0.62, 0.60, 0.57, 0.8))
	if is_disabled:
		add_theme_stylebox_override("hover", _style(Color(0.10, 0.10, 0.12, 0.55), Color(1, 1, 1, 0.10)))


func _style(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_border_width_all(1)
	s.border_color = border
	s.set_corner_radius_all(8)
	s.content_margin_left = 2
	s.content_margin_top = 2
	s.content_margin_right = 2
	s.content_margin_bottom = 2
	return s
