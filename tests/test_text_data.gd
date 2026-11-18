extends RefCounted

func run(t) -> void:
	var data = JsonHelper.read_json_file("res://Text/Text.json")
	t.expect_true(data is Array, "Text.json 可读")
	if not (data is Array):
		return
	t.expect_true(data.size() > 0, "Text.json 非空")
	var issues: Array = DialogueValidator.validate(DialogueGraph.from_array(data))
	var errors: Array = []
	for it in issues:
		if str(it.get("level", "")) == "error":
			errors.append(it)
	t.expect(errors.size(), 0, "Text.json 无结构错误: " + str(errors))

	var has_node_check := false
	var has_choice_check := false
	for n in data:
		if n.get("check") is Dictionary and not n["check"].is_empty():
			has_node_check = true
		for c in n.get("choices", []):
			if c.get("check") is Dictionary and not c["check"].is_empty():
				has_choice_check = true
	t.expect_true(has_node_check, "Text.json 使用了被动检定")
	t.expect_true(has_choice_check, "Text.json 使用了主动检定")
