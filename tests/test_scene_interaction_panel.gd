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
	t.expect_false(_has_label(panel.get("_inspector"), "需要技能"), "物品页不再显示 requires_skill")
	t.expect_false(_has_label(panel.get("_inspector"), "主动检定成功动作"), "物品页不再显示 skill_success_actions")
	t.expect_true(panel.validate_current() is Array, "交互校验入口")

	panel.set_state_variables([
		{"name": "cola", "type": "bool", "scope": "scene"},
		{"name": "trust", "type": "num", "scope": "scene"},
	])
	# 真实数据里的书桌改用 skill_graphs 驱动，这里给测试补一个 skill_check 以覆盖分支 UI。
	var current_data: Dictionary = panel.get("data")
	var desk: Dictionary = current_data["hotspots"]["desk"]
	var desk_states: Array = desk.get("states", [])
	if desk_states.is_empty():
		desk_states.append({"if": [], "text": ""})
		desk["states"] = desk_states
	var desk_actions: Array = desk_states[0].get("actions", [])
	if not (desk_actions is Array):
		desk_actions = []
	desk_actions.append({
		"type": "skill_check", "skill": "侦查", "difficulty": "regular", "success": [], "failure": [],
	})
	# 数据迁移后书桌不再有 skill_success_actions；补一个 set_flag 覆盖变量下拉。
	desk_actions.append({
		"type": "set_flag", "kind": "bool", "name": "cola", "op": "set", "value": true,
	})
	desk_states[0]["actions"] = desk_actions
	panel.focus_hotspot("desk")
	var selectors: Array = []
	_collect_selectors(panel.get("_inspector"), selectors)
	t.expect_true(selectors.size() > 0, "物品编辑器出现变量下拉")
	t.expect_true(selectors[0].selected_name() in ["cola", "trust"], "变量下拉有值")
	t.expect_true(_has_label(panel.get("_inspector"), "成功时"), "技能检定显示成功分支标题")

	# 技能检定分支结构化编辑：成功分支里追加 set_flag 后应出现新的变量下拉。
	var skill_action = _find_action(current_data["hotspots"]["desk"], "skill_check")
	if skill_action != null:
		skill_action["success"] = [
			{"type": "set_flag", "kind": "bool", "name": "cola", "op": "set", "value": true},
		]
		panel.call("_build_object_inspector")
		var branch_selectors: Array = []
		_collect_selectors(panel.get("_inspector"), branch_selectors)
		t.expect_true(branch_selectors.size() >= 2, "技能检定成功分支出现结构化变量下拉")

		# 点成功分支底部的「＋ 追加」应真的向 success 数组追加一个默认 set_flag。
		skill_action["success"] = []
		panel.call("_build_object_inspector")
		var add_buttons: Array = []
		_collect_buttons(panel.get("_inspector"), "＋ 追加", add_buttons)
		t.expect(add_buttons.size(), 2, "成功/失败分支各一个追加按钮")
		var success_add: Button = null
		for btn in add_buttons:
			if str(btn.tooltip_text).contains("成功时"):
				success_add = btn
				break
		t.expect_true(success_add != null, "找到成功分支追加按钮")
		if success_add != null:
			success_add.pressed.emit()
			var after_add: Dictionary = panel.get("data")
			var after_skill = _find_action(after_add["hotspots"]["desk"], "skill_check")
			t.expect(after_skill["success"].size(), 1, "追加按钮向成功分支添加动作")
			t.expect(str(after_skill["success"][0].get("type", "")), "set_flag", "默认追加 set_flag")

			# 六种分支动作都能渲染出结构化控件。
			after_skill["success"] = [
				{"type": "set_flag", "kind": "bool", "name": "cola", "op": "set", "value": true},
				{"type": "play_dialogue", "entry": "accidental_home.008"},
				{"type": "unlock_hotspot", "hotspot": "desk"},
				{"type": "change_transition", "transition_id": "leave_home"},
				{"type": "leave_scene"},
				{"type": "skill_check", "skill": "侦查", "difficulty": "regular", "success": [], "failure": []},
			]
			panel.call("_build_object_inspector")
			t.expect(_count_labels(panel.get("_inspector"), "成功时 · 动作"), 6, "六种分支动作都能渲染")
	panel.free()


func _find_action(hotspot: Dictionary, action_type: String):
	for row in hotspot.get("states", []):
		if not (row is Dictionary):
			continue
		for action in row.get("actions", []):
			if action is Dictionary and str(action.get("type", "")) == action_type:
				return action
	return null


func _collect_buttons(node: Node, text: String, out: Array) -> void:
	for child in node.get_children():
		if child is Button and str(child.text) == text:
			out.append(child)
		_collect_buttons(child, text, out)


func _count_labels(node: Node, prefix: String) -> int:
	var count := 0
	for child in node.get_children():
		if child is Label and str(child.text).begins_with(prefix):
			count += 1
		count += _count_labels(child, prefix)
	return count


func _has_label(node: Node, prefix: String) -> bool:
	for child in node.get_children():
		if child is Label and str(child.text).begins_with(prefix):
			return true
		if _has_label(child, prefix):
			return true
	return false


func _collect_selectors(node: Node, out: Array) -> void:
	for child in node.get_children():
		if child is NarrativeStateSelector:
			out.append(child)
		_collect_selectors(child, out)
