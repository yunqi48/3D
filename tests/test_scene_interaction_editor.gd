extends RefCounted

func run(t) -> void:
	var script = load("res://addons/dialogue_graph/scene_interaction_editor.gd")
	t.expect_true(script != null, "场景交互编辑器可加载")
	if script == null:
		return
	var editor = script.new()
	editor._ready()
	var data: Dictionary = editor.get("data")
	t.expect_true(data.has("hotspots"), "读取到 hotspots")
	t.expect_true(data.get("hotspots", {}).has("coat"), "包含外套热点")
	var list: ItemList = editor.get("_list")
	t.expect_true(list != null and list.item_count >= 10, "列表包含全局+全部热点")

	editor.call("_on_selected", 1)
	t.expect_true(str(editor.get("current_id")).length() > 0, "选中热点")
	editor.free()
