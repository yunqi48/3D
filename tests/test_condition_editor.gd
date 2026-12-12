extends RefCounted

## 条件编辑器：注入状态表后，bool/num/str 变量使用下拉，且新条件默认选第一个可用变量。

const EDITOR := preload("res://addons/narrative_editor/Shared/ConditionEditor.gd")


func run(t) -> void:
	var editor = EDITOR.new()
	editor.setup(
		[["bool", "missing", "==", true]],
		[],
		[
			{"name": "cola", "type": "bool", "scope": "scene"},
			{"name": "trust", "type": "num", "scope": "scene"},
		]
	)
	editor._ready()

	var options: Array = []
	_collect_options(editor, options)
	t.expect(options.size(), 3, "类型/变量/操作三个下拉")
	var var_opt: OptionButton = options[1]
	t.expect(var_opt.item_count, 2, "变量下拉包含定义项和未定义项")
	t.expect(var_opt.get_item_text(0), "cola", "只列同类型变量")
	t.expect_true(var_opt.get_item_text(1).begins_with("missing"), "未定义变量仍显示")

	editor.call("_add_condition")
	t.expect(editor.conditions.size(), 2, "新增条件")
	t.expect(editor.conditions[1][1], "cola", "新条件默认选第一个可用变量")
	editor.free()


func _collect_options(node: Node, out: Array) -> void:
	for child in node.get_children():
		if child is OptionButton:
			out.append(child)
		_collect_options(child, out)
