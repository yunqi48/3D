extends RefCounted

const SELECTOR := preload("res://addons/narrative_editor/Shared/StateSelector.gd")


func run(t) -> void:
	var selector = SELECTOR.new()
	var picked: Array = []
	selector.variable_selected.connect(func(name: String, type: String) -> void:
		picked.append([name, type]))
	selector.set_variables([
		{"name": "cola_taken", "type": "bool", "scope": "scene"},
		{"name": "trust", "type": "num", "scope": "scene"},
	], "trust")
	t.expect(selector.selected_name(), "trust", "默认选中变量")
	t.expect(selector.selected_type(), "num", "默认选中类型")
	selector.select_variable("cola_taken")
	t.expect(selector.selected_name(), "cola_taken", "切换变量")
	t.expect(picked.size(), 1, "切换时发出信号")
	t.expect(picked[0], ["cola_taken", "bool"], "信号携带名称和类型")

	# 旧数据兼容：flag 归一显示/发出 bool。
	selector.set_variables([{"name": "legacy", "type": "flag", "scope": "scene"}], "legacy")
	t.expect(selector.selected_type(), "bool", "旧 flag 归一为 bool")

	# 搜索框过滤变量列表。
	selector.set_variables([
		{"name": "cola", "type": "bool", "scope": "scene"},
		{"name": "trust", "type": "num", "scope": "scene"},
	])
	selector.call("_refresh_list", "tr")
	var list: ItemList = selector.get("_list")
	t.expect(list.item_count, 1, "搜索过滤变量")
	t.expect_true(list.get_item_text(0).contains("trust"), "搜索结果包含 trust")
	selector.call("_refresh_list", "zzz")
	t.expect(list.item_count, 1, "无匹配时显示提示")
	t.expect_true(list.get_item_text(0).contains("没有匹配"), "无匹配提示文本")
	selector.free()
