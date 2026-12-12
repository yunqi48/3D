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

	# 等待节点多分支：旧 wait.if 会迁移成 branches，Inspector 能构建
	var wait_path := "user://dialogue_editor_wait_test.json"
	JsonHelper.save_json_file(wait_path, [
		{
			"Scene": "WaitEditor",
			"DialogueName": "WaitEditor.001",
			"content": "",
			"links": "WaitEditor.end",
			"wait": {"if": [["flag", "drawer_opened", "==", true]]},
		},
		{"Scene": "WaitEditor", "DialogueName": "WaitEditor.end", "content": "结束"},
	])
	editor.load_file(wait_path)
	t.expect_true(editor.focus_node_index(0), "选中等待节点")
	var wait_data: Dictionary = editor.get("graph").nodes[0].get("wait", {})
	t.expect_true(wait_data.get("branches") is Array, "旧 wait.if 迁移为 branches")
	t.expect(wait_data.get("branches", []).size(), 1, "保留一个等待分支")
	var inspector: VBoxContainer = editor.get("inspector")
	t.expect_true(inspector.get_child_count() > 0, "等待分支 Inspector 构建成功")
	# 等待分支应渲染成可拖线的输出口
	var node = graph_edit.get_node_or_null(NodePath("N_0"))
	t.expect_true(node != null, "等待节点已渲染")
	var rows: Array = editor.call("_port_rows", node)
	t.expect(rows.size(), 1, "等待分支渲染一个输出口")
	t.expect_true(rows[0].has("branch_index"), "输出口带 branch_index")
	# 模拟从等待分支输出口拖线到 WaitEditor.end（先清掉回退 links 自动画的线）
	for c in graph_edit.get_connection_list():
		graph_edit.disconnect_node(StringName(c.from_node), int(c.from_port),
			StringName(c.to_node), int(c.to_port))
	wait_data["branches"][0]["links"] = ""
	editor.call("_on_connection_request", StringName("N_0"), 0, StringName("N_1"), 0)
	t.expect(wait_data["branches"][0].get("links"), "WaitEditor.end", "拖线写回分支目标")
	t.expect_true(graph_edit.get_connection_list().size() > 0, "画布出现分支连线")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(wait_path))

	# 探索节点：Inspector 构建、出口输出口、拖线写回
	var explore_path := "user://dialogue_editor_explore_test.json"
	JsonHelper.save_json_file(explore_path, [
		{
			"Scene": "ExploreEditor",
			"DialogueName": "ExploreEditor.001",
			"content": "",
			"links": "ExploreEditor.end",
			"explore": {
				"default_link": "ExploreEditor.end",
				"exits": [
					{"id": "x", "label": "X", "if": [["bool", "f", "==", true]], "links": ""},
				],
			},
		},
		{"Scene": "ExploreEditor", "DialogueName": "ExploreEditor.end", "content": "结束"},
	])
	editor.load_file(explore_path)
	t.expect_true(editor.focus_node_index(0), "选中探索节点")
	var explore_data: Dictionary = editor.get("graph").nodes[0].get("explore", {})
	t.expect_true(explore_data is Dictionary and not explore_data.is_empty(), "读取 explore 数据")
	t.expect_true(inspector.get_child_count() > 0, "探索等待 Inspector 构建成功")
	var explore_node = graph_edit.get_node_or_null(NodePath("N_0"))
	t.expect_true(explore_node != null, "探索节点已渲染")
	var explore_rows: Array = editor.call("_port_rows", explore_node)
	t.expect(explore_rows.size(), 1, "探索出口渲染一个输出口")
	t.expect_true(explore_rows[0].has("exit_index"), "输出口带 exit_index")
	for c in graph_edit.get_connection_list():
		graph_edit.disconnect_node(StringName(c.from_node), int(c.from_port),
			StringName(c.to_node), int(c.to_port))
	editor.call("_on_connection_request", StringName("N_0"), 0, StringName("N_1"), 0)
	t.expect(explore_data["exits"][0].get("links"), "ExploreEditor.end", "拖线写回探索出口")
	t.expect_true(graph_edit.get_connection_list().size() > 0, "画布出现探索出口连线")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(explore_path))

	# 空名字角色：画布标题显示为「旁白」
	var narr_path := "user://dialogue_editor_narration_test.json"
	JsonHelper.save_json_file(narr_path, [
		{
			"Scene": "Narr",
			"DialogueName": "Narr.001",
			"attributes": {"pid": -1, "name": ""},
			"content": "旁白文本",
		},
	])
	editor.load_file(narr_path)
	t.expect_true(editor.focus_node_index(0), "选中旁白节点")
	var narr_node = graph_edit.get_node_or_null(NodePath("N_0"))
	t.expect_true(narr_node != null and str(narr_node.title).contains("旁白"), "空名字节点标题显示旁白")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(narr_path))

	editor.free()
