extends Control

## 顶部鉴定技能栏（HUD）：
## - 按住 Tab 从屏幕顶部滑出，松开收起；
## - 技能按钮由 Text/Skills.json 动态生成；
## - 拖动型技能由全屏 DragLayer + 独立 DragIcon 承接；
## - 只做展示与输入，执行/扣费/目标检测全部交给 SkillManager。

const SkillButtonScript := preload("res://Dode/SkillButton.gd")

const BUTTON_SIZE := 52
const BUTTON_GAP := 12
const PADDING := 16
const MAX_WIDTH := 560.0
const SHOW_TOP := 16.0
const HIDE_MARGIN := 8.0
const SHOW_TIME := 0.25
const HIDE_TIME := 0.20

var manager = null
var dragging := false
var _drag_skill := ""
var _drag_layer: Control = null
var _drag_canvas: CanvasLayer = null
var _drag_icon: PanelContainer = null
var _drag_icon_label: Label = null
var _anim: Control = null
var _panel: PanelContainer = null
var _title_label: Label = null
var _resource_label: Label = null
var _hint_label: Label = null
var _skill_box: HBoxContainer = null
var _buttons: Dictionary = {}
var _ui_ready := false
var _shown := false
var _hidden_y := -160.0
var _tween: Tween = null


func _ready() -> void:
	_ensure_ui()
	refresh()
	_layout_panel()
	visible = false


func _mgr():
	return manager if manager != null else SkillManager


# ===== UI 构建 =====

func _ensure_ui() -> void:
	if _ui_ready:
		return
	_ui_ready = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

	# AnimationContainer：只移动它，面板自身的锚点保持顶部居中。
	_anim = Control.new()
	_anim.name = "AnimationContainer"
	_anim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_anim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_anim)

	_panel = PanelContainer.new()
	_panel.name = "PanelBackground"
	_panel.anchor_left = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_top = 0.0
	_panel.anchor_bottom = 0.0
	_panel.offset_top = SHOW_TOP
	_panel.offset_bottom = SHOW_TOP
	_panel.custom_minimum_size = Vector2(MAX_WIDTH, 0)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.add_theme_stylebox_override("panel", _panel_style())
	_anim.add_child(_panel)

	var main := VBoxContainer.new()
	main.name = "MainLayout"
	main.add_theme_constant_override("separation", 10)
	_panel.add_child(main)

	var header := HBoxContainer.new()
	header.name = "Header"
	header.add_theme_constant_override("separation", 12)
	main.add_child(header)

	_title_label = Label.new()
	_title_label.name = "TitleLabel"
	_title_label.text = "鉴定技能"
	_title_label.add_theme_font_size_override("font_size", 18)
	_title_label.add_theme_color_override("font_color", Color(1, 0.72, 0.30))
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title_label)

	_resource_label = Label.new()
	_resource_label.name = "ResourceDisplay"
	_resource_label.add_theme_font_size_override("font_size", 14)
	_resource_label.add_theme_color_override("font_color", Color(0.76, 0.73, 0.67))
	_resource_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	header.add_child(_resource_label)

	_skill_box = HBoxContainer.new()
	_skill_box.name = "SkillList"
	_skill_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_skill_box.add_theme_constant_override("separation", BUTTON_GAP)
	main.add_child(_skill_box)

	_hint_label = Label.new()
	_hint_label.name = "HintLabel"
	_hint_label.text = "按住 Tab 使用技能"
	_hint_label.add_theme_font_size_override("font_size", 12)
	_hint_label.add_theme_color_override("font_color", Color(0.63, 0.60, 0.56))
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main.add_child(_hint_label)

	# DragIcon 放在独立 CanvasLayer，避免被技能栏背景裁剪。
	_drag_canvas = CanvasLayer.new()
	_drag_canvas.name = "DragIconLayer"
	_drag_canvas.layer = 105
	add_child(_drag_canvas)
	_drag_icon = PanelContainer.new()
	_drag_icon.name = "DragIcon"
	_drag_icon.custom_minimum_size = Vector2(BUTTON_SIZE, BUTTON_SIZE)
	_drag_icon.size = Vector2(BUTTON_SIZE, BUTTON_SIZE)
	_drag_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drag_icon.z_index = 200
	var icon_style := StyleBoxFlat.new()
	icon_style.bg_color = Color(0.16, 0.15, 0.19, 0.95)
	icon_style.set_border_width_all(2)
	icon_style.border_color = Color(1, 0.72, 0.30, 0.9)
	icon_style.set_corner_radius_all(10)
	_drag_icon.add_theme_stylebox_override("panel", icon_style)
	_drag_icon_label = Label.new()
	_drag_icon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_drag_icon_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_drag_icon_label.add_theme_font_size_override("font_size", 14)
	_drag_icon_label.add_theme_color_override("font_color", Color(1, 0.85, 0.55))
	_drag_icon.add_child(_drag_icon_label)
	_drag_canvas.add_child(_drag_icon)
	_drag_icon.hide()

	InputManager.ui_toggled.connect(_on_ui_toggled)
	var mgr = _mgr()
	mgr.state_changed.connect(_on_manager_changed)
	mgr.execution_started.connect(_on_execution_started)
	mgr.execution_finished.connect(_on_execution_finished)
	GameState.sheet_changed.connect(refresh)


func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.07, 0.86)
	style.set_border_width_all(1)
	style.border_color = Color(1, 1, 1, 0.14)
	style.set_corner_radius_all(12)
	style.content_margin_left = PADDING
	style.content_margin_top = PADDING
	style.content_margin_right = PADDING
	style.content_margin_bottom = PADDING
	return style


func _layout_panel(snap_position := true) -> void:
	if _panel == null:
		return
	var width := MAX_WIDTH
	if is_inside_tree():
		width = clampf(get_viewport_rect().size.x - 32.0, 320.0, MAX_WIDTH)
	_panel.offset_left = -width * 0.5
	_panel.offset_right = width * 0.5
	_panel.offset_top = SHOW_TOP
	_panel.offset_bottom = SHOW_TOP
	var height := maxf(_panel.get_combined_minimum_size().y, 96.0)
	_hidden_y = -(height + SHOW_TOP + HIDE_MARGIN)
	if snap_position and _anim != null:
		_anim.position.y = 0.0 if _shown else _hidden_y


# ===== 数据刷新 =====

func refresh() -> void:
	_ensure_ui()
	var sheet = CharacterDB.active_sheet()
	var resource := "MP"
	var skills := SkillConfig.all()
	for skill_id in skills:
		var cost := SkillConfig.cost(str(skill_id))
		var res := str(cost.get("resource", ""))
		if not res.is_empty():
			resource = res
			break
	var current := 0
	if sheet != null:
		current = sheet.resource_value(resource)
	var maximum := _resource_max(sheet, resource, current)
	_resource_label.text = "%s %d / %d" % [resource, current, maximum]

	for child in _skill_box.get_children():
		_skill_box.remove_child(child)
		child.queue_free()
	_buttons.clear()

	var busy: bool = _mgr().is_busy()
	for skill_id in skills:
		var sid := str(skill_id)
		var info := SkillConfig.get_skill(sid)
		var display_name := str(info.get("display_name", sid))
		var cost := SkillConfig.cost(sid)
		var res := str(cost.get("resource", ""))
		var amount := int(cost.get("amount", 0))
		var short: bool = not res.is_empty() and amount > 0 and (sheet == null or sheet.resource_value(res) < amount)
		var disabled := busy or short
		var cost_text := "" if res.is_empty() or amount <= 0 else "%s %d" % [res, amount]
		var button = SkillButtonScript.new()
		button.name = "Skill_" + sid
		button.setup(sid, display_name, cost_text, disabled)
		if short:
			button.tooltip_text = "资源不足：需要 %s %d" % [res, amount]
			button.mouse_entered.connect(_set_hint.bind("当前资源不足"))
			button.mouse_exited.connect(_set_hint.bind("按住 Tab 使用技能"))
		elif not busy:
			button.tooltip_text = display_name
		if SkillConfig.mode(sid) == "drag":
			# 拖动型必须在鼠标按下时就开始拖拽；接 pressed 会变成松开后才启动。
			if not disabled:
				button.button_down.connect(_on_skill_button_down.bind(sid))
		else:
			if not disabled:
				button.pressed.connect(_on_skill_pressed.bind(sid))
		_skill_box.add_child(button)
		_buttons[sid] = button
	if not dragging:
		_set_hint("按住 Tab 使用技能")
	_layout_panel()


func _resource_max(sheet, resource: String, current: int) -> int:
	if sheet == null:
		return maxi(current, 0)
	match resource:
		"HP", "MP", "SAN":
			return maxi(int(sheet.derived().get(resource, current)), current)
		"LUCK":
			return maxi(sheet.luck(), current)
		_:
			return maxi(current, 0)


func _set_hint(text: String) -> void:
	if _hint_label != null:
		_hint_label.text = text


# ===== 技能使用 =====

func _on_skill_pressed(skill_id: String) -> void:
	_mgr().request_execute(skill_id, null)


func _on_skill_button_down(skill_id: String) -> void:
	if SkillConfig.mode(skill_id) != "drag":
		return
	begin_drag(skill_id)


func begin_drag(skill_id: String) -> void:
	_ensure_ui()
	if dragging:
		return
	dragging = true
	_drag_skill = skill_id
	_create_drag_layer()
	_show_drag_icon(skill_id)
	InputManager.hold_cursor("skill_drag")
	set_process_input(true)
	_set_hint("拖动到目标，松开执行；Esc 取消")
	_set_shown(true)
	for sid in _buttons:
		var button = _buttons[sid]
		if is_instance_valid(button):
			button.disabled = true
			if sid == skill_id:
				button.modulate = Color(1.0, 0.90, 0.60)


func end_drag(execute := false, pos := Vector2.ZERO) -> void:
	if execute:
		_finish_drag(pos)
	else:
		_cancel_drag()


func _create_drag_layer() -> void:
	if _drag_layer != null and is_instance_valid(_drag_layer):
		return
	_drag_layer = Control.new()
	_drag_layer.name = "SkillDragLayer"
	_drag_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_drag_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_drag_layer)
	move_child(_drag_layer, 0)


func _show_drag_icon(skill_id: String) -> void:
	if _drag_icon == null:
		return
	var info := SkillConfig.get_skill(skill_id)
	_drag_icon_label.text = str(info.get("display_name", skill_id))
	_drag_icon.size = Vector2(BUTTON_SIZE, BUTTON_SIZE)
	_drag_icon.position = _mouse_pos() - Vector2(BUTTON_SIZE, BUTTON_SIZE) * 0.5
	_drag_icon.show()


func _mouse_pos() -> Vector2:
	if is_inside_tree():
		var vp := get_viewport()
		if vp != null:
			return vp.get_mouse_position()
	return Vector2.ZERO


func _input(event: InputEvent) -> void:
	if not dragging:
		return
	if event is InputEventMouseMotion:
		if _drag_icon != null:
			_drag_icon.position = event.position - Vector2(BUTTON_SIZE, BUTTON_SIZE) * 0.5
		_mgr().get_detector().set_highlight(_mgr().detect_target(event.position))
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_finish_drag(event.position)
		if is_inside_tree():
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		_cancel_drag()
		if is_inside_tree():
			get_viewport().set_input_as_handled()


func _finish_drag(pos: Vector2) -> void:
	var target = _mgr().detect_target(pos)
	var skill_id := _drag_skill
	_cleanup_drag()
	if target != null:
		var ok: bool = _mgr().request_execute(skill_id, target)
		if not ok:
			_set_hint("无法对该目标使用技能")
	else:
		_set_hint("无效目标，未消耗资源")
	_sync_visibility()


func _cancel_drag() -> void:
	_cleanup_drag()
	_sync_visibility()


func _cleanup_drag() -> void:
	dragging = false
	_drag_skill = ""
	var mgr = _mgr()
	if mgr.get_detector() != null:
		mgr.get_detector().set_highlight(null)
	InputManager.release_cursor("skill_drag")
	if _drag_layer != null and is_instance_valid(_drag_layer):
		_drag_layer.queue_free()
	_drag_layer = null
	if _drag_icon != null:
		_drag_icon.hide()
	set_process_input(false)
	refresh()


# ===== 显隐 / 动画 =====

func _process(_delta: float) -> void:
	_sync_visibility()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if dragging:
			_cancel_drag()
		if InputManager.ui_open():
			InputManager.set_ui_open(false)
		_sync_visibility()
	elif what == NOTIFICATION_RESIZED:
		_layout_panel()


func _sync_visibility() -> void:
	_ensure_ui()
	var allowed: bool = _mgr().can_open_toolbar()
	if not allowed:
		# 拖动中状态失效：先取消拖动，再收起（避免隐藏后仍在跟踪鼠标）。
		if dragging:
			_cancel_drag()
			return
		# 对话/等待/转场：关闭 UI 状态并收起；技能执行期间只收起，结束后可恢复。
		if not _mgr().is_busy() and InputManager.ui_open():
			InputManager.set_ui_open(false)
		_set_shown(false)
		return
	_set_shown(InputManager.ui_open() or dragging)


func _set_shown(show_now: bool) -> void:
	if show_now == _shown and (visible or not show_now):
		return
	_shown = show_now
	# 不在这里吸附位置：让 Tween 从当前位置滑到目标，否则动画看不到。
	_layout_panel(false)
	if show_now:
		visible = true
	var target_y := 0.0 if show_now else _hidden_y
	if not is_inside_tree():
		if _anim != null:
			_anim.position.y = target_y
		visible = show_now
		return
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.set_trans(Tween.TRANS_CUBIC)
	_tween.set_ease(Tween.EASE_OUT if show_now else Tween.EASE_IN)
	_tween.tween_property(_anim, "position:y", target_y, SHOW_TIME if show_now else HIDE_TIME)
	if not show_now:
		_tween.tween_callback(func() -> void:
			if not _shown:
				visible = false)


func _on_ui_toggled(_open: bool) -> void:
	_sync_visibility()


func _on_manager_changed(_state: int) -> void:
	_sync_visibility()


func _on_execution_started(_skill_id: String, _target_id: String) -> void:
	_sync_visibility()


func _on_execution_finished(_skill_id: String, _target_id: String, _reason: String) -> void:
	refresh()
	_sync_visibility()
