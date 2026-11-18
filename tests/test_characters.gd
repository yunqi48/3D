extends RefCounted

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
		t.expect_true(not str(c.get("name", "")).is_empty(), "名字非空: " + str(pid))
		var hex := str(c.get("color", ""))
		t.expect_true(hex.is_empty() or Color.html_is_valid(hex), "颜色合法: " + hex)

	t.expect_true(not CharacterDB.get_character(1).is_empty(), "能按 pid 查角色")
	t.expect_true(CharacterDB.name_for(1) != "", "能取角色名字")
	t.expect_true(CharacterDB.color_for(1) != CharacterDB.DEFAULT_COLOR, "能取角色颜色")
