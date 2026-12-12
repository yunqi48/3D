@tool
extends EditorPlugin

## 统一剧情编辑器入口。
## M1 只负责打开主窗口；两层页面与数据由 MainEditor / EditorRouter 管理。
const EDITOR_SCENE := "res://addons/narrative_editor/MainEditor/MainEditor.tscn"
const SKILL_EDITOR_SCENE := "res://addons/narrative_editor/SkillEditor/SkillEditor.tscn"
const MENU_ITEM := "打开剧情编辑器"
const MENU_ITEM_SKILLS := "打开技能配置"

func _enter_tree() -> void:
	add_tool_menu_item(MENU_ITEM, _open_editor)
	add_tool_menu_item(MENU_ITEM_SKILLS, _open_skill_editor)

func _exit_tree() -> void:
	remove_tool_menu_item(MENU_ITEM)
	remove_tool_menu_item(MENU_ITEM_SKILLS)

func _open_editor() -> void:
	_open_tool_scene(EDITOR_SCENE, "剧情编辑器")

func _open_skill_editor() -> void:
	_open_tool_scene(SKILL_EDITOR_SCENE, "技能配置")

func _open_tool_scene(path: String, label: String) -> void:
	print("[NarrativeEditor] plugin menu: open " + label)
	# 优先直接运行工具场景；旧版 Godot 或 API 不可用时退回“打开场景后 F6”。
	if EditorInterface.has_method("play_custom_scene"):
		EditorInterface.play_custom_scene(path)
	else:
		print("[NarrativeEditor] play_custom_scene 不可用，改为打开场景，请按 F6 运行")
		EditorInterface.open_scene_from_path(path)
