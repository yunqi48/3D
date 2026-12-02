extends RefCounted

const SELECTOR := preload("res://addons/narrative_editor/Shared/StateSelector.gd")


func run(t) -> void:
	var selector = SELECTOR.new()
	var picked: Array = []
	selector.variable_selected.connect(func(name: String, type: String) -> void:
		picked.append([name, type]))
	selector.set_variables([
		{"name": "cola_taken", "type": "flag", "scope": "scene"},
		{"name": "trust", "type": "num", "scope": "scene"},
	], "trust")
	t.expect(selector.selected_name(), "trust", "默认选中变量")
	t.expect(selector.selected_type(), "num", "默认选中类型")
	selector.select_variable("cola_taken")
	t.expect(selector.selected_name(), "cola_taken", "切换变量")
	t.expect(picked.size(), 1, "切换时发出信号")
	t.expect(picked[0], ["cola_taken", "flag"], "信号携带名称和类型")
	selector.free()
