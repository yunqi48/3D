extends RefCounted

## M5：统一校验结果汇总。

const SERVICE := preload("res://addons/narrative_editor/Core/ValidationService.gd")


func run(t) -> void:
	var scene := [{"level": "warning", "code": "s", "message": "场景警告", "scene_id": "A"}]
	var dialogue := [{"level": "error", "code": "d", "message": "对话错误", "node_index": 3}]
	var interaction := [{"level": "warning", "code": "i", "message": "物品警告", "target": "hotspot:coat"}]
	var state := [{"level": "error", "code": "v", "message": "状态错误", "variable": "trust"}]

	var all: Array = SERVICE.collect(scene, dialogue, interaction, state)
	t.expect(all.size(), 4, "四类问题全部汇总")
	t.expect(all[0].get("level"), "error", "错误排在前面")
	t.expect_true(all[0].has("domain") and all[1].has("domain"), "问题带 domain 标记")

	var domains := {}
	for item in all:
		domains[str(item.get("domain", ""))] = true
	t.expect_true(domains.has("scene"), "包含场景域")
	t.expect_true(domains.has("dialogue"), "包含对话域")
	t.expect_true(domains.has("interaction"), "包含物品域")
	t.expect_true(domains.has("state"), "包含状态域")
