extends RefCounted

## M2：场景管理器 UI 的 headless 冒烟测试。

const EDITOR := preload("res://addons/narrative_editor/SceneEditor/SceneEditor.gd")


func run(t) -> void:
	var editor = EDITOR.new()
	editor._ready()

	var db = editor.get("db")
	t.expect_true(db != null, "场景管理器加载数据库")
	if db == null:
		editor.free()
		return
	t.expect_true(db.scenes.size() >= 1, "Scenes.json 至少有场景")

	var scene_list: ItemList = editor.get("_scene_list")
	t.expect_true(scene_list != null and scene_list.item_count >= 1, "场景列表有内容")

	var graph = editor.get("_graph_view")
	t.expect_true(graph != null, "创建场景关系图")
	t.expect_true(graph.get_child_count() >= db.scenes.size() + 2, "关系图渲染了场景 + 开始 + 结束节点")

	var inspector = editor.get("_inspector")
	t.expect_true(inspector != null and inspector.get_child_count() > 0, "Inspector 显示场景属性")

	# 选择 + 双击进入工作区信号
	var first_id := str(db.scenes[0].get("scene_id", ""))
	editor.call("_select_scene", first_id, false)
	t.expect(str(editor.get("_selected_id")), first_id, "选中第一个场景")

	var opened: Array = []
	editor.open_scene_requested.connect(func(scene_id: String) -> void: opened.append(scene_id))
	editor.call("_on_scene_list_activated", 0)
	t.expect(opened, [first_id], "列表激活请求进入工作区")

	# 手动双击检测：两次左键点击同一项
	editor.set("_last_open_ms", -1000)
	editor.call("_on_scene_list_clicked", 0, Vector2.ZERO, MOUSE_BUTTON_LEFT)
	editor.call("_on_scene_list_clicked", 0, Vector2.ZERO, MOUSE_BUTTON_LEFT)
	t.expect(opened.size(), 2, "列表双击进入工作区")

	# 画布节点双击兜底
	editor.set("_last_open_ms", -1000)
	editor.call("_on_graph_scene_activated", first_id)
	t.expect(opened.size(), 3, "画布节点双击进入工作区")

	# 开始节点：可选中、有 Inspector，但不能进入工作区
	editor.call("_select_node", "__start__", false)
	t.expect(str(editor.get("_selected_id")), "__start__", "选中开始节点")
	t.expect_true(inspector.get_child_count() > 0, "开始节点有 Inspector")
	editor.call("_on_open_selected")
	t.expect(opened.size(), 3, "开始节点不能进入工作区")

	# 有第二个场景时，转场应在画布上生成连线
	if db.scenes.size() >= 2:
		var second_id := str(db.scenes[1].get("scene_id", ""))
		db.add_transition(first_id, second_id)
		editor.call("_refresh_all")
		t.expect_true(graph.get_connection_list().size() >= 1, "转场渲染为画布连线")

	editor.free()
