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

	gs.free()
