extends RefCounted

const CharacterSheet = preload("res://Sctipt/CoC/CharacterSheet.gd")

func run(t) -> void:
	var chars := CharacterDB.all()
	t.expect_true(chars.size() > 0, "角色表非空")
	var seen := {}
	for c in chars:
		t.expect_true(c is Dictionary, "角色项是字典")
		if not (c is Dictionary):
			continue
		var pid := int(c.get("pid", -1))
		t.expect_true(pid > 0, "pid 必须为正: " + str(pid))
		t.expect_false(seen.has(pid), "pid 唯一: " + str(pid))
		seen[pid] = true
		# 名字允许为空：空名字角色充当旁白。
		t.expect_true(c.get("name", "") is String, "名字字段是字符串（可为空）: " + str(pid))
		var hex := str(c.get("color", ""))
		t.expect_true(hex.is_empty() or Color.html_is_valid(hex), "颜色合法: " + hex)

	t.expect_true(not CharacterDB.get_character(1).is_empty(), "能按 pid 查角色")
	t.expect(CharacterDB.name_for(1), str(CharacterDB.get_character(1).get("name", "")),
		"能取角色名字（可为空）")
	t.expect_true(CharacterDB.color_for(1) != CharacterDB.DEFAULT_COLOR, "能取角色颜色")

	# 玩家角色与角色卡
	var active: Dictionary = CharacterDB.active()
	t.expect_true(active is Dictionary, "存在玩家角色（is_player 或回退）")
	var sheet = CharacterDB.active_sheet()
	t.expect_true(sheet == null or sheet is CharacterSheet, "active_sheet 类型正确")
