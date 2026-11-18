extends RefCounted

const CharacterSheet = preload("res://Sctipt/CoC/CharacterSheet.gd")

func run(t) -> void:
	var raw := {
		"system": "coc7e",
		"age": 30,
		"occupation": "记者",
		"characteristics": {"STR": 50, "CON": 50, "SIZ": 60, "DEX": 60, "APP": 50, "INT": 70, "POW": 55, "EDU": 75},
		"luck": 55,
		"credit_rating": 20,
		"skills": {"侦查": 45},
	}
	var s := CharacterSheet.from_dict({"sheet": raw})
	t.expect(s.characteristic("INT"), 70, "读取属性")
	t.expect(s.skill_value("侦查"), 45, "已分配技能用总值")
	t.expect(s.skill_value("聆听"), 20, "未分配技能回退基础值")
	t.expect(s.skill_value("母语"), 75, "母语 = EDU")
	t.expect(s.skill_value("闪避"), 30, "闪避 = DEX/2")
	t.expect(s.skill_value("信用评级"), 20, "信用评级取 credit_rating")
	t.expect(s.derived()["HP"], 11, "HP 派生")
	t.expect(s.derived()["SAN"], 55, "SAN 派生")
	t.expect(s.validate(), [], "合法角色卡无错误")
	var bad := s.to_dict()
	bad["sheet"]["characteristics"]["STR"] = 0
	t.expect_true(not CharacterSheet.from_dict(bad).validate().is_empty(), "非法属性被拒绝")
