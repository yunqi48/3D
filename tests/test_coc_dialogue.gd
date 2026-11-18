extends RefCounted

const CharacterSheet = preload("res://Sctipt/CoC/CharacterSheet.gd")

func run(t) -> void:
	var gs = load("res://Sctipt/GameState.gd").new()
	var raw := {
		"pid": 1, "name": "测试", "sheet": {
			"age": 30, "occupation": "记者",
			"characteristics": {"STR": 50, "CON": 50, "SIZ": 60, "DEX": 60, "APP": 50, "INT": 70, "POW": 55, "EDU": 75},
			"luck": 55, "skills": {"侦查": 60},
		},
	}
	var sheet = CharacterSheet.from_dict(raw)
	gs.sheet_provider = func(): return sheet

	t.expect(gs.evaluate_condition(["skill", "侦查", ">=", 50]), true, "技能条件成立")
	t.expect(gs.evaluate_condition(["skill", "聆听", ">=", 50]), false, "技能条件不成立")
	t.expect(gs.evaluate_condition(["stat", "SAN", ">=", 55]), true, "派生 stat 条件")
	t.expect(gs.evaluate_condition(["stat", "STR", "==", 50]), true, "属性 stat 条件")

	var results: Array = []
	gs.check_resolved.connect(func(r: Dictionary) -> void: results.append(r))
	gs.apply_effects([["check", "侦查", "regular", "check_look"]])
	t.expect_true(gs.vars.has("check_look"), "写入等级变量")
	t.expect_true(gs.vars.has("check_look_success"), "写入成功标志")
	t.expect_true(gs.vars.has("check_look_roll"), "写入骰值")
	t.expect(results.size(), 1, "发出一次信号")
	t.expect_true(results[0].has("level"), "结果含等级")

	var direct: Dictionary = gs.roll_check("侦查", "regular")
	t.expect(direct["skill"], "侦查", "roll_check 返回技能名")
	t.expect_true(direct.has("roll"), "roll_check 返回骰值")
	t.expect_true(direct.has("level"), "roll_check 返回等级")
	t.expect(results.size(), 2, "roll_check 也发信号")

	var parsed: Array = JsonHelper.parse_dialogue([{
		"DialogueName": "T.1",
		"attributes": {"pid": 1},
		"content": "x",
		"check": {"skill": "聆听", "difficulty": "regular", "success": "T.2", "failure": "T.3"},
	}])
	t.expect(parsed[0]["check"]["skill"], "聆听", "parse_dialogue 保留 check")
	t.expect(parsed[0]["check"]["success"], "T.2", "check success 保留")

	var demo = JsonHelper.read_json_file("res://Text/DialogueChecksDemo.json")
	t.expect_true(demo is Array, "检定演示文件可读")
	var demo_issues: Array = DialogueValidator.validate(DialogueGraph.from_array(demo))
	t.expect_true(demo_issues.is_empty(), "检定演示通过校验: " + str(demo_issues))

	gs.free()
