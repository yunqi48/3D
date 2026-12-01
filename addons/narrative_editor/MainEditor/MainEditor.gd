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
	_prepare_tool_input()
	_build_close_dialog()
	_build_router()


func _build_close_dialog() -> void:
	_close_dialog = ConfirmationDialog.new()
	_close_dialog.title = "未保存的修改"
	_close_dialog.dialog_text = "有未保存的修改，确定要退出剧情编辑器吗？"
	_close_dialog.confirmed.connect(func() -> void: get_tree().quit())
	add_child(_close_dialog)


func _notification(what: int) -> void:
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
	if input_manager != null and input_manager.has_method("set_process"):
		input_manager.set_process(false)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
