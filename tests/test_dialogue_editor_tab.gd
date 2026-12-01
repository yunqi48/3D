extends RefCounted

## M3：工作区内的对话编辑器（继承旧编辑器核心）的 headless 冒烟测试。

const EDITOR_SCENE := preload("res://addons/narrative_editor/SceneWorkspace/DialogueEditor/DialogueEditor.tscn")


func run(t) -> void:
	var editor = EDITOR_SCENE.instantiate()
	editor._ready()

	t.expect(editor.get("current_path"), "", "初始没有对话文件")
	t.expect_false(editor.has_unsaved_changes(), "初始不脏")

	editor.open_scene_file("res://Text/Text.json", "Bunker")
	t.expect(editor.get("current_path"), "res://Text/Text.json", "加载当前场景对话文件")
	var graph = editor.get("graph")
	t.expect_true(graph != null and graph.nodes.size() > 0, "对话图有节点")
	var graph_edit: GraphEdit = editor.get("graph_edit")
	t.expect_true(graph_edit != null and graph_edit.get_child_count() > 0, "画布渲染了节点")
	t.expect_false(editor.has_unsaved_changes(), "刚加载不脏")

	# 空场景：清空图并禁止保存
	editor.open_scene_file("", "Bunker")
	t.expect(editor.get("current_path"), "", "空场景清空文件路径")
	graph = editor.get("graph")
	t.expect(graph.nodes.size(), 0, "空场景图为空")
	t.expect_false(editor.save_file(), "空场景不能保存")

	editor.free()
