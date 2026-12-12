extends Control

## 全局技能栏：Tab 打开；按钮来自 Text/Skills.json。
## 拖动型技能由全屏 DragLayer 承接释放，不依赖 Button 原生拖放。

var manager = null
var dragging := false
var _drag_skill := ""
var _drag_layer: Control = null
var _panel: PanelContainer = null
var _resource_label: Label = null
var _skill_box: VBoxContainer = null
var _buttons: Dictionary = {}
var _ui_ready := false


func _ready() -> void:
	_ensure_ui()
	refresh()


func _mgr():
	return manager if manager != null else SkillManager


func _ensure_ui() -> void:
	if _ui_ready:
		return
	_ui_ready = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_panel.offset_left = 16
	_panel.custom_minimum_size = Vector2(240, 0)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)

	var box := VBoxContainer.new()
	_panel.add_child(box)
	var title := Label.new()
	title.text = "技能"
	title.add_theme_font_size_override("font_size", 18)
	box.add_child(title)
	_resource_label = Label.new()
	box.add_child(_resource_label)
	_skill_box = VBoxContainer.new()
	box.add_child(_skill_box)
	var hint := Label.new()
	hint.text = "拖动技能到目标；Tab 收起"
	hint.add_theme_font_size_override("font_size", 12)
	box.add_child(hint)

	InputManager.ui_toggled.connect(_on_ui_toggled)
	var mgr = _mgr()
	mgr.state_changed.connect(_on_manager_changed)
	mgr.execution_started.connect(_on_execution_started)
	mgr.execution_finished.connect(_on_execution_finished)
	GameState.sheet_changed.connect(refresh)


func refresh() -> void:
	_ensure_ui()
	var sheet = CharacterDB.active_sheet()
	var resource_name := ""
	var resource_value := 0
	if sheet != null:
		resource_name = "MP"
		resource_value = sheet.resource_value(resource_name)
	_resource_label.text = "%s: %d" % [resource_name, resource_value]

	for child in _skill_box.get_children():
		_skill_box.remove_child(child)
		child.free()
	_buttons.clear()

	var busy: bool = _mgr().is_busy()
	var skills := SkillConfig.all()
	for skill_id in skills:
		var cost := SkillConfig.cost(skill_id)
		var resource := str(cost.get("resource", ""))
		var amount := int(cost.get("amount", 0))
		var percent := 0
		if sheet != null:
			percent = sheet.skill_value(str(skill_id))
		var text := "%s  %d%%" % [str(skill_id), percent]
		if not resource.is_empty() and amount > 0:
			text += "  %s %d" % [resource, amount]
		var button := Button.new()
		button.text = text
		var short: bool = not resource.is_empty() and amount > 0 and (sheet == null or sheet.resource_value(resource) < amount)
		button.disabled = busy or short
		button.pressed.connect(_on_skill_pressed.bind(str(skill_id)))
		_skill_box.add_child(button)
		_buttons[str(skill_id)] = button


func _on_skill_pressed(skill_id: String) -> void:
	if SkillConfig.mode(skill_id) == "instant":
		_mgr().request_execute(skill_id, null)
	else:
		begin_drag(skill_id)


func begin_drag(skill_id: String) -> void:
	_ensure_ui()
	dragging = true
	_drag_skill = skill_id
	_create_drag_layer()
	InputManager.hold_cursor("skill_drag")
	set_process_input(true)
	visible = true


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
	move_child(_drag_layer, 0)  # 位于技能面板之下，避免挡住按钮


func _input(event: InputEvent) -> void:
	if not dragging:
		return
	if event is InputEventMouseMotion:
		_mgr().get_detector().set_highlight(_mgr().detect_target(event.position))
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_finish_drag(event.position)
	elif event.is_action_pressed("ui_cancel"):
		_cancel_drag()


func _finish_drag(pos: Vector2) -> void:
	var target = _mgr().detect_target(pos)
	var skill_id := _drag_skill
	_cleanup_drag()
	if target != null:
		_mgr().request_execute(skill_id, target)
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
	set_process_input(false)


func _process(_delta: float) -> void:
	_sync_visibility()


func _sync_visibility() -> void:
	_ensure_ui()
	var allowed: bool = _mgr().can_open_toolbar()
	if not allowed and not dragging:
		# 对话/等待/转场：关闭 UI 状态并隐藏；技能执行期间只隐藏，结束后可恢复。
		if not _mgr().is_busy() and InputManager.ui_open():
			InputManager.set_ui_open(false)
		visible = false
		return
	visible = (InputManager.ui_open() or dragging) and allowed


func _on_ui_toggled(_open: bool) -> void:
	_sync_visibility()


func _on_manager_changed(_state: int) -> void:
	_sync_visibility()


func _on_execution_started(_skill_id: String, _target_id: String) -> void:
	_sync_visibility()


func _on_execution_finished(_skill_id: String, _target_id: String, _reason: String) -> void:
	refresh()
	_sync_visibility()
