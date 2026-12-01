extends RefCounted

## M3：SceneContext 只暴露当前场景元数据和文件路径。

const DB := preload("res://addons/narrative_editor/Core/SceneDatabase.gd")
const CTX := preload("res://addons/narrative_editor/Core/SceneContext.gd")


func run(t) -> void:
	var db = DB.empty()
	var scene = db.add_scene("A", "场景 A", "res://Text/Text.json", "Bunker.001")
	scene["files"]["interactions"] = "res://Text/tutorial_home_interactions.json"
	scene["files"]["states"] = "res://Text/States.json"
	scene["path"] = "res://Scene/main.tscn"

	var ctx = CTX.new()
	ctx.set_scene(db, "A")
	t.expect(ctx.scene_id, "A", "上下文场景 ID")
	t.expect(ctx.scene_name(), "场景 A", "上下文场景名")
	t.expect(ctx.entry_dialogue_id(), "Bunker.001", "入口对话")
	t.expect(ctx.dialogue_path(), "res://Text/Text.json", "对话路径")
	t.expect(ctx.interaction_path(), "res://Text/tutorial_home_interactions.json", "交互路径")
	t.expect(ctx.states_path(), "res://Text/States.json", "状态路径")
	t.expect(ctx.scene_path(), "res://Scene/main.tscn", "Godot 场景路径")

	ctx.set_scene(db, "Missing")
	t.expect(ctx.scene_id, "Missing", "缺失场景仍保留 ID")
	t.expect(ctx.scene_name(), "Missing", "缺失场景回退为 ID")
	t.expect(ctx.dialogue_path(), "", "缺失场景没有对话路径")
