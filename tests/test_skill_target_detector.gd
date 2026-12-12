extends RefCounted

const TargetScript := preload("res://Sctipt/Skills/SkillTarget.gd")
const DetectorScript := preload("res://Sctipt/Skills/SkillTargetDetector.gd")


func run(t) -> void:
	var detector = DetectorScript.new()
	var highlighted: Array = []
	var target = TargetScript.new()
	target.id = "desk"
	target.kind = "hotspot"
	target.hit_callable = func(pos: Vector2) -> bool: return Rect2(0, 0, 100, 100).has_point(pos)
	target.center_callable = func() -> Vector2: return Vector2(50, 50)
	target.highlight_callable = func(on: bool) -> void: highlighted.append([target.id, on])
	target.graph_callable = func(skill: String) -> Dictionary:
		return {"nodes": [], "edges": []} if skill == "侦查" else {}
	detector.register(target)
	t.expect_true(detector.detect(Vector2(10, 10)) == target, "命中目标")
	t.expect_true(detector.detect(Vector2(200, 200)) == null, "未命中返回 null")
	t.expect_false(target.graph_for("侦查").is_empty(), "侦查图存在")
	t.expect_true(target.graph_for("聆听").is_empty(), "聆听图不存在")
	target.set_highlight(true)
	t.expect(highlighted, [["desk", true]], "高亮回调")
	detector.unregister("desk")
	t.expect_true(detector.detect(Vector2(10, 10)) == null, "注销后不再命中")
	detector.free()
