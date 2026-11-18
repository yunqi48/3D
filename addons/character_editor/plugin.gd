@tool
extends EditorPlugin

const EDITOR_SCENE := "res://addons/character_editor/character_editor.tscn"

func _enter_tree() -> void:
	add_tool_menu_item("打开角色编辑器", _open_editor)

func _exit_tree() -> void:
	remove_tool_menu_item("打开角色编辑器")

func _open_editor() -> void:
	EditorInterface.open_scene_from_path(EDITOR_SCENE)
