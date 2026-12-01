extends RefCounted

const PATH := "res://Text/Accidental discharge of firearms.json"

func run(t) -> void:
	var data = JsonHelper.read_json_file(PATH)
	t.expect_true(data is Array, "擦枪走火开场可读")
	if not (data is Array):
		return
	t.expect_true(data.size() >= 3, "开场节点数量")
	var issues: Array = DialogueValidator.validate(DialogueGraph.from_array(data))
	var errors: Array = []
	for it in issues:
		if str(it.get("level", "")) == "error":
			errors.append(it)
	t.expect(errors.size(), 0, "开场无结构错误: " + str(errors))
	var last: Dictionary = data[data.size() - 1]
	t.expect_true(last.get("ending") is Dictionary, "开场以待续结局收尾")
