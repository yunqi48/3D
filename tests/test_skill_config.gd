extends RefCounted

const Config := preload("res://Sctipt/Skills/SkillConfig.gd")


func run(t) -> void:
	t.expect_true(Config.reload_from_disk(), "加载 Skills.json")
	t.expect_false(Config.get_skill("不存在").size() > 0, "未知技能为空")
	var spot := Config.get_skill("侦查")
	t.expect(spot.get("mode"), "drag", "侦查是拖动型")
	t.expect(spot.get("target_kinds"), ["hotspot"], "侦查目标类型")
	t.expect(int(Config.cost("侦查").get("amount", 0)), 1, "侦查消耗 MP 1")
	t.expect(str(Config.cost("侦查").get("resource", "")), "MP", "侦查消耗资源")
	t.expect_true(Config.accepts_target("侦查", "hotspot"), "hotspot 合法")
	t.expect_false(Config.accepts_target("侦查", "actor"), "actor 不合法")
	t.expect(Config.mode("侦查"), "drag", "mode 访问器")
	t.expect(Config.mode("不存在"), "instant", "未知技能回退 instant")
