extends RefCounted

func run(t) -> void:
	var script = load("res://addons/dialogue_graph/scene_interaction_panel.gd")
	t.expect_true(script != null, "场景交互页签可加载")
	if script == null:
		return
	var panel = script.new()
	panel._ready()
	var data: Dictionary = panel.get("data")
	t.expect_true(data.has("hotspots"), "读取 hotspots")
	t.expect_true(data.has("state_tables"), "读取 state_tables")
	var list: ItemList = panel.get("_hotspot_list")
	t.expect_true(list != null and list.item_count >= 9, "热点列表")
	var graph_edit: GraphEdit = panel.get("_graph_edit")
	t.expect_true(graph_edit != null and graph_edit.get_child_count() > 0, "画布有节点")
	var table_opt: OptionButton = panel.get("_table_opt")
	t.expect_true(table_opt != null and table_opt.item_count >= 9, "状态表列表")

	# M5：快照撤销/重做
	var old_label := str(data["hotspots"]["coat"].get("label", ""))
	data["hotspots"]["coat"]["label"] = old_label + "_changed"
	panel.call("_mark_changed")
	t.expect_true(panel.has_unsaved_changes(), "修改后标记未保存")
	t.expect_true(panel.can_undo(), "修改后可撤销")
	panel.undo()
	var after_undo: Dictionary = panel.get("data")
	t.expect(after_undo["hotspots"]["coat"].get("label"), old_label, "撤销恢复旧标签")
	panel.redo()
	var after_redo: Dictionary = panel.get("data")
	t.expect(after_redo["hotspots"]["coat"].get("label"), old_label + "_changed", "重做恢复新标签")

	t.expect_true(panel.focus_hotspot("coat"), "定位热点")
	t.expect_true(panel.validate_current() is Array, "交互校验入口")

	panel.set_state_variables([
		{"name": "cola_taken", "type": "flag", "scope": "scene"},
		{"name": "trust", "type": "num", "scope": "scene"},
	])
	panel.focus_hotspot("desk")
	var selectors: Array = []
	_collect_selectors(panel.get("_inspector"), selectors)
	t.expect_true(selectors.size() > 0, "物品编辑器出现变量下拉")
	t.expect_true(selectors[0].selected_name() in ["cola_taken", "trust"], "变量下拉有值")
	panel.free()


func _collect_selectors(node: Node, out: Array) -> void:
	for child in node.get_children():
		if child is NarrativeStateSelector:
			out.append(child)
		_collect_selectors(child, out)
