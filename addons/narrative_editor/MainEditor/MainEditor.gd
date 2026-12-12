extends Control

## 统一剧情编辑器主窗口。
## M1 只搭骨架：把两层页面交给 EditorRouter，不读取、不写入任何剧情数据。

const ROUTER_SCRIPT := preload("res://addons/narrative_editor/MainEditor/EditorRouter.gd")
const LOG := preload("res://addons/narrative_editor/Core/EditorLog.gd")
const BUILD_TAG := "M6 build 2026-12-01"

var router
var _close_dialog: ConfirmationDialog


func _ready() -> void:
	LOG.write("MainEditor ready · " + BUILD_TAG)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if is_inside_tree():
		get_tree().auto_accept_quit = false
		get_viewport().gui_focus_changed.connect(_on_gui_focus_changed)
	_prepare_tool_input()
	_build_close_dialog()
	_build_router()


## 输入框失焦排查：记录 GUI 焦点变化，便于定位中文输入法逐字符失焦。
func _on_gui_focus_changed(control: Control) -> void:
	if control == null:
		LOG.write("focus -> <null>")
	elif control is LineEdit or control is TextEdit:
		var where := str(control.get_path()) if control.is_inside_tree() else "?"
		LOG.write("focus -> %s" % where)


## Godot 4.7 的 LineEdit 在回车提交后会停止接收键盘输入，必须重新聚焦。
## 在工具窗口统一兜底，覆盖场景编辑器/对话编辑器/状态编辑器里的所有单行输入框。
func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER \
			or key.physical_keycode == KEY_ENTER or key.physical_keycode == KEY_KP_ENTER:
		call_deferred("_restore_line_edit_focus")


func _restore_line_edit_focus() -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if not (focus is LineEdit) or not is_instance_valid(focus) or not focus.is_inside_tree():
		return
	focus.release_focus()
	# release_focus 可能触发 focus_exited 并重建 Inspector；重建后不要再抓旧节点。
	if is_instance_valid(focus) and focus.is_inside_tree():
		focus.grab_focus()


func _build_close_dialog() -> void:
	_close_dialog = ConfirmationDialog.new()
	_close_dialog.title = "未保存的修改"
	_close_dialog.dialog_text = "有未保存的修改，确定要退出剧情编辑器吗？"
	_close_dialog.confirmed.connect(func() -> void: get_tree().quit())
	add_child(_close_dialog)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		LOG.write("window focus out")
		return
	if what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		LOG.write("window focus in")
		return
	if what != NOTIFICATION_WM_CLOSE_REQUEST:
		return
	if _close_dialog != null and router != null and router.has_method("has_unsaved_changes") and router.has_unsaved_changes():
		_close_dialog.popup_centered()
	else:
		get_tree().quit()


func _build_router() -> void:
	if router != null:
		return
	router = ROUTER_SCRIPT.new()
	router.name = "EditorRouter"
	add_child(router)
	# headless 测试里 MainEditor 可能不在场景树中，子节点不会收到 _ready；
	# 显式 build() 保证两条初始化路径一致。
	if not router.is_inside_tree():
		router.build()


## 工具场景需要可见鼠标；进入游戏时 InputManager 会每帧捕获指针，这里接管。
func _prepare_tool_input() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var input_manager := get_node_or_null("/root/InputManager")
	if input_manager != null:
		# 工具场景完全停用游戏输入；只关 _process 不够，_input 仍会处理 TAB/鼠标。
		input_manager.set_process(false)
		input_manager.set_process_input(false)
		input_manager.set_process_unhandled_input(false)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
