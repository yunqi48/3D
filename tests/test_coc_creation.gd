extends RefCounted

const CharacterCreation = preload("res://Sctipt/CoC/CharacterCreation.gd")

func run(t) -> void:
	var c := {"STR": 60, "CON": 50, "SIZ": 65, "DEX": 70, "APP": 50, "INT": 60, "POW": 55, "EDU": 70}
	t.expect(CharacterCreation.occupation_points(c, [["EDU", 4]]), 280, "EDU×4")
	t.expect(CharacterCreation.occupation_points(c, [["EDU", 2], ["DEX", 2]]), 280, "EDU×2 + DEX×2")
	t.expect(CharacterCreation.personal_points(c), 120, "INT×2")
	var draft := CharacterCreation.new()
	draft.setup("记者", c, 30, 20)
	t.expect(draft.occupation_remaining(), 280, "初始本职点")
	t.expect(draft.add_occupation("心理学", 25), true, "本职技能可加点")
	t.expect(draft.occupation_remaining(), 255, "剩余点扣减")
	t.expect(draft.add_occupation("游泳", 10), false, "非本职技能不能加本职点")
	t.expect(draft.add_personal("心理学", 10), true, "兴趣点可加到本职技能")
	t.expect(draft.add_personal("克苏鲁神话", 1), false, "克苏鲁神话不能加兴趣点")
	t.expect(draft.total_value("心理学"), 10 + 25 + 10, "总值 = 基础 + 本职 + 兴趣")
	t.expect(draft.validate_credit(20), true, "记者信用 20 合法")
	t.expect(draft.validate_credit(40), false, "记者信用 40 非法")
	t.expect(draft.to_sheet()["skills"]["心理学"], 45, "导出总值")
