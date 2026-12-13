extends RefCounted

const Config := preload("res://Sctipt/Skills/SkillConfig.gd")


func run(t) -> void:
	t.expect_true(Config.reload_from_disk(), "加载 Skills.json")
	t.expect_false(Config.get_skill("不存在").size() > 0, "未知技能为空")
	var spot := Config.get_skill("侦查")
	t.expect(spot.get("mode"), "drag", "侦查是拖动型")
	t.expect(spot.get("target_kinds"), ["hotspot"], "侦查目标类型")
	t.expect(str(Config.cost("侦查").get("resource", "")), "MP", "侦查消耗资源")
	# 教程当前把技能消耗调为 0；扣费机制本身由 test_skill_manager 等用临时配置覆盖。
	t.expect(int(Config.cost("侦查").get("amount", -1)), 0, "侦查当前不消耗 MP")
	t.expect_true(Config.accepts_target("侦查", "hotspot"), "hotspot 合法")
	t.expect_false(Config.accepts_target("侦查", "actor"), "actor 不合法")
	t.expect(Config.mode("侦查"), "drag", "mode 访问器")
	t.expect(Config.mode("不存在"), "instant", "未知技能回退 instant")

	# 两种使用方式都要有数据：侦查拖动、聆听即时。
	t.expect(Config.mode("聆听"), "instant", "聆听是即时型")
	t.expect(Config.target_kinds("聆听"), [], "即时型没有目标类型")
	t.expect(Config.default_graph_id("聆听"), "skill_listen_default", "即时型使用默认技能图")
