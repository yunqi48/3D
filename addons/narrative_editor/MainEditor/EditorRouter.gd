class_name NarrativeEditorRouter
extends Control

## 两层编辑器的页面路由：
## 第一层 SceneEditor（场景管理器） ⇄ 第二层 SceneWorkspace（场景工作区）。
## 两个页面只创建一次，切换时用 visible 控制，因此画布位置/缩放/选择状态天然保留。
## 返回第一层前会检查工作区的未保存状态。

signal page_changed(page: int)
signal scene_opened(scene_id: String)

enum Page { SCENE_MANAGER, WORKSPACE }

const SCENE_EDITOR_SCENE := preload("res://addons/narrative_editor/SceneEditor/SceneEditor.tscn")
const WORKSPACE_SCENE := preload("res://addons/narrative_editor/SceneWorkspace/SceneWorkspace.tscn")
const SCENE_CONTEXT := preload("res://addons/narrative_editor/Core/SceneContext.gd")
const LOG := preload("res://addons/narrative_editor/Core/EditorLog.gd")

var current_page: int = Page.SCENE_MANAGER
var current_scene_id := ""
var scene_editor
var workspace

var _leave_dialog: ConfirmationDialog
var _built := false


func _ready() -> void:
	build()


## 幂等构建：场景树内外都可以调用。
func build() -> void:
	if _built:
		return
	_built = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_pages()
	_build_leave_dialog()
	_show_page(Page.SCENE_MANAGER)


func _build_pages() -> void:
	scene_editor = SCENE_EDITOR_SCENE.instantiate()
	scene_editor.name = "SceneEditorPage"
	add_child(scene_editor)
	scene_editor.open_scene_requested.connect(open_workspace)
	if not scene_editor.is_inside_tree():
		scene_editor.build()

	workspace = WORKSPACE_SCENE.instantiate()
	workspace.name = "SceneWorkspacePage"
	add_child(workspace)
	workspace.back_requested.connect(request_go_back)
	if not workspace.is_inside_tree():
		workspace.build()


func _build_leave_dialog() -> void:
	_leave_dialog = ConfirmationDialog.new()
	_leave_dialog.title = "未保存的修改"
	_leave_dialog.dialog_text = "当前场景有未保存的修改，确定要返回场景管理器吗？"
	_leave_dialog.confirmed.connect(_on_leave_confirmed)
	add_child(_leave_dialog)


## 进入指定场景的工作区。scene_id 目前只是占位；阶段二会替换为场景数据里的稳定 ID。
func open_workspace(scene_id: String) -> void:
	var key := scene_id.strip_edges()
	if key.is_empty():
		return
	current_scene_id = key
	LOG.write("router -> workspace: " + key)
	# 先切页再装载内容：即使某个编辑器加载出错，用户也能进入工作区看到状态。
	_show_page(Page.WORKSPACE)
	var db = scene_editor.get("db") if scene_editor != null else null
	var context = SCENE_CONTEXT.new()
	context.set_scene(db, key)
	if workspace.has_method("set_context"):
		workspace.set_context(context)
	elif workspace.has_method("set_scene"):
		workspace.set_scene(key)
	scene_opened.emit(key)


## 工作区“返回”入口：有未保存修改时先确认。
func request_go_back() -> void:
	if workspace != null and workspace.has_method("has_unsaved_changes") and workspace.has_unsaved_changes():
		_leave_dialog.popup_centered()
		return
	go_back()


func has_unsaved_changes() -> bool:
	if workspace != null and workspace.has_method("has_unsaved_changes") and workspace.has_unsaved_changes():
		return true
	if scene_editor != null and scene_editor.has_method("has_unsaved_changes") and scene_editor.has_unsaved_changes():
		return true
	return false


func go_back() -> void:
	current_scene_id = ""
	if workspace != null and workspace.has_method("on_leave"):
		workspace.on_leave()
	_show_page(Page.SCENE_MANAGER)


func _on_leave_confirmed() -> void:
	if workspace != null and workspace.has_method("discard_changes"):
		workspace.discard_changes()
	go_back()


func _show_page(page: int) -> void:
	current_page = page
	if scene_editor != null:
		scene_editor.visible = page == Page.SCENE_MANAGER
	if workspace != null:
		workspace.visible = page == Page.WORKSPACE
	# 保证当前页在最上层，避免同尺寸 Control 的绘制顺序问题。
	if page == Page.WORKSPACE and workspace != null:
		workspace.move_to_front()
	elif scene_editor != null:
		scene_editor.move_to_front()
	LOG.write("page=%d scene_visible=%s workspace_visible=%s" % [
		page,
		str(scene_editor.visible) if scene_editor != null else "?",
		str(workspace.visible) if workspace != null else "?"])
	page_changed.emit(page)
