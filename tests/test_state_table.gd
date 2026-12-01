extends RefCounted

const StateTable = preload("res://Sctipt/SceneInteraction/StateTable.gd")
const CharacterSheet = preload("res://Sctipt/CoC/CharacterSheet.gd")

func run(t) -> void:
	var sheet = CharacterSheet.from_dict({"sheet": {
		"age": 30,
		"characteristics": {"STR": 50, "CON": 50, "SIZ": 60, "DEX": 60, "APP": 50, "INT": 70, "POW": 55, "EDU": 75},
		"luck": 55,
		"skills": {"侦查": 60},
	}})
	var rows := [
		{"if": [["flag", "found_keys", "==", true]], "text": "口袋已经空了。"},
		{"if": [["unlocked", "spot", "==", true]], "text": "右边口袋鼓着。"},
		{"if": [["num", "trust", ">=", 3]], "text": "她信任你。"},
		{"default": "外套搭在衣架上。"},
	]
	var ctx := {"vars": {}, "sheet": sheet, "unlocked": {}}
	t.expect(StateTable.evaluate(rows, ctx), "外套搭在衣架上。", "默认行")

	ctx["unlocked"] = {"spot": true}
	t.expect(StateTable.evaluate(rows, ctx), "右边口袋鼓着。", "unlocked 条件")

	ctx["vars"] = {"found_keys": true}
	t.expect(StateTable.evaluate(rows, ctx), "口袋已经空了。", "flag 优先")

	ctx["vars"] = {"trust": 4}
	ctx["unlocked"] = {}
	t.expect(StateTable.evaluate(rows, ctx), "她信任你。", "num 条件")

	# 技能条件：侦查 60 >= 50
	var skill_rows := [{"if": [["skill", "侦查", ">=", 50]], "text": "看到"}]
	t.expect(StateTable.evaluate(skill_rows, {"vars": {}, "sheet": sheet, "unlocked": {}}), "看到", "skill 条件")
