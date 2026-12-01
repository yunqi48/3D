extends RefCounted

## M4：状态编辑器 UI 冒烟测试。

const EDITOR := preload("res://addons/narrative_editor/SceneWorkspace/StateEditor/StateEditor.gd")
const SCENES := preload("res://addons/narrative_editor/Core/SceneDatabase.gd")
const CTX := preload("res://addons/narrative_editor/Core/SceneContext.gd")
const VALIDATOR := preload("res://addons/narrative_editor/Core/StateValidator.gd")


func run(t) -> void:
	var scenes = SCENES.empty()
	var scene = scenes.add_scene("Bunker", "Bunker", "res://Text/Text.json", "Bunker.001")
	scene["files"]["states"] = "res://Text/States/Bunker.json"
	var ctx = CTX.new()
	ctx.set_scene(scenes, "Bunker")

	var editor = EDITOR.new()
	editor._ready()
	editor.set_context(ctx)

	t.expect_true(editor.get("db") != null, "加载状态数据库")
	var list: ItemList = editor.get("_list")
	t.expect_true(list != null and list.item_count >= 5, "变量列表有内容")
	t.expect_false(editor.has_unsaved_changes(), "刚加载不脏")

	var db = editor.get("db")
	var issues: Array = VALIDATOR.validate(db, db.refs)
	t.expect(issues.size(), 0, "Bunker 状态定义与引用一致")

	editor.call("_on_add_variable")
	t.expect_true(editor.has_unsaved_changes(), "新增变量后标记未保存")
	t.expect_true(list.item_count >= 6, "新增后列表增加")
	t.expect_true(editor.can_undo(), "新增后可撤销")
	editor.undo()
	t.expect_false(editor.has_unsaved_changes(), "撤销新增后回到保存状态")
	t.expect_true(editor.can_redo(), "撤销后可重做")
	editor.redo()
	t.expect_true(editor.has_unsaved_changes(), "重做后重新标记未保存")

	editor.discard_changes()
	t.expect_false(editor.has_unsaved_changes(), "放弃修改后恢复干净")

	editor.call("_on_validate")
	var validation: ItemList = editor.get("_validation_list")
	t.expect_true(validation != null, "校验结果列表存在")

	editor.free()
