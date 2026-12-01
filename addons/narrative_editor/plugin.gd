@tool
extends EditorPlugin

## 统一剧情编辑器入口。
## M1 只负责打开主窗口；两层页面与数据由 MainEditor / EditorRouter 管理。
const EDITOR_SCENE := "res://addons/narrative_editor/MainEditor/MainEditor.tscn"
const MENU_ITEM := "打开剧情编辑器"

func _enter_tree() -> void:
	add_tool_menu_item(MENU_ITEM, _open_editor)

func _exit_tree() -> void:
	remove_tool_menu_item(MENU_ITEM)

func _open_editor() -> void:
	print("[NarrativeEditor] plugin menu: open editor")
	# 优先直接运行工具场景；旧版 Godot 或 API 不可用时退回“打开场景后 F6”。
	if EditorInterface.has_method("play_custom_scene"):
		EditorInterface.play_custom_scene(EDITOR_SCENE)
	else:
		print("[NarrativeEditor] play_custom_scene 不可用，改为打开场景，请按 F6 运行")
		EditorInterface.open_scene_from_path(EDITOR_SCENE)
