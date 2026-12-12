class_name NarrativeEditorInput
extends RefCounted

## 工具场景统一输入初始化：
## InputManager 是游戏 autoload，默认每帧捕获鼠标；独立运行 SceneEditor/SkillEditor
## 时必须停掉它，否则一开始看不到鼠标指针。
static func prepare(tree: SceneTree) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if tree != null:
		var input_manager := tree.root.get_node_or_null("InputManager")
		if input_manager != null:
			input_manager.set_process(false)
			input_manager.set_process_input(false)
			input_manager.set_process_unhandled_input(false)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
