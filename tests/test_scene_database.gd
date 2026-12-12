extends RefCounted

## M2：Scenes.json 数据层测试。

const DB := preload("res://addons/narrative_editor/Core/SceneDatabase.gd")


func run(t) -> void:
	var db = DB.empty()
	t.expect(db.scenes.size(), 0, "空数据库没有场景")
	t.expect_true(db.has_graph_node(DB.START_ID), "存在开始节点")
	t.expect_true(db.has_graph_node(DB.END_ID), "存在结束节点")
	t.expect(db.graph_nodes().size(), 2, "空库只有开始/结束节点")
	t.expect_true(db.add_transition(DB.START_ID, DB.END_ID), "允许 开始 → 结束")
	t.expect_false(db.add_transition(DB.END_ID, DB.START_ID), "结束不能连回开始")
	db.remove_transition(DB.START_ID, DB.END_ID)

	var a = db.add_scene("A", "场景 A", DB.DEFAULT_DIALOGUE, "Bunker.001")
	var b = db.add_scene("B", "场景 B", DB.DEFAULT_DIALOGUE, "Bunker.002")
	t.expect_true(not a.is_empty(), "新增场景 A")
	t.expect_true(not b.is_empty(), "新增场景 B")
	t.expect_true(db.has_scene("A"), "按 scene_id 查找")
	t.expect_true(db.add_scene("A").is_empty(), "scene_id 不能重复")

	# 转场
	t.expect_true(db.add_transition("A", "B"), "A → B 可添加")
	t.expect_true(db.has_transition("A", "B"), "转场可查")
	t.expect_false(db.add_transition("A", "B"), "重复转场被拒绝")
	t.expect_false(db.add_transition("A", "A"), "自环转场被拒绝")
	t.expect_false(db.add_transition("A", "不存在"), "目标不存在被拒绝")
	t.expect(db.transitions_from("A").size(), 1, "A 的出向转场")
	t.expect(db.transitions_to("B").size(), 1, "B 的入向转场")
	t.expect(db.scene_dependencies("A").size(), 1, "A 有转场依赖")

	# 删除依赖检查
	t.expect_false(db.remove_scene("A"), "有转场的场景不能直接删")
	t.expect_true(db.remove_transition("A", "B"), "删除转场")
	t.expect_true(db.remove_scene("A"), "无依赖后可以删场景")
	t.expect_false(db.has_scene("A"), "场景已删除")

	# 开始/结束节点参与转场规则
	t.expect_true(db.add_transition(DB.START_ID, "B"), "开始 → 场景")
	t.expect_true(db.add_transition("B", DB.END_ID), "场景 → 结束")
	t.expect_false(db.add_transition(DB.END_ID, "B"), "结束节点不能有出口")
	t.expect_false(db.add_transition("B", DB.START_ID), "开始节点不能有入口")

	# 位置
	db.set_scene_position("B", Vector2(120, 340))
	t.expect(db.scene_position("B"), Vector2(120, 340), "场景坐标读写")
	t.expect(JSON.stringify(db.scene("B").get("pos")), "[120,340]", "坐标写为整数数组")

	# 从对话文件导入缺失场景
	var imported = DB.empty()
	var added: int = imported.import_missing_from_dialogue("res://Text/Text.json")
	t.expect_true(added >= 1, "从 Text.json 导入场景")
	t.expect_true(imported.has_scene("Bunker"), "导入 Bunker")
	t.expect(imported.scene("Bunker").get("entry_dialogue_id"), "Bunker.001", "入口取第一条对话")

	# 再导入不会重复
	t.expect(imported.import_missing_from_dialogue("res://Text/Text.json"), 0, "重复导入不新增")

	# 转场扩展字段
	var db2 = DB.empty()
	db2.add_scene("A", "A", "res://Text/Text.json", "Bunker.001")
	db2.add_scene("B", "B", "res://Text/Accidental home.json", "accidental_home.001")
	t.expect_true(db2.add_transition("A", "B", "去 B"), "新增转场")
	var tr: Dictionary = db2.transitions_from("A")[0]
	t.expect_false(str(tr.get("transition_id", "")).is_empty(), "转场自动生成 ID")
	t.expect(tr.get("target_type"), "chapter", "默认章节跳转")
	t.expect(tr.get("target_scene_path"), "", "默认无 Godot 场景")
	t.expect(tr.has("entry_dialogue_id"), true, "有入口字段")
	t.expect(tr.has("transition_text"), true, "有过渡文字字段")

	# 转场目标编辑：自环/重复被拒绝，可用目标过滤已占用项
	var db3 = DB.empty()
	db3.add_scene("A", "A", "res://Text/Text.json", "Bunker.001")
	db3.add_scene("B", "B", "res://Text/Text.json", "Bunker.002")
	db3.add_scene("C", "C", "res://Text/Text.json", "Bunker.003")
	db3.add_transition("A", "B")
	var tr_ab: Dictionary = db3.transitions_from("A")[0]
	t.expect_false(db3.can_retarget_transition(tr_ab, "A"), "转场不能改到自身")
	t.expect_false(db3.can_retarget_transition(tr_ab, "__start__"), "转场不能改到开始节点")
	t.expect_true(db3.can_retarget_transition(tr_ab, "C"), "可改到未占用目标")
	t.expect_false(db3.set_transition_target(tr_ab, "A"), "非法目标不写入")
	t.expect_true(db3.set_transition_target(tr_ab, "C"), "修改转场目标")
	t.expect(tr_ab.get("to"), "C", "目标已更新")
	t.expect_true(db3.can_retarget_transition(tr_ab, "B"), "可改回 B")
	t.expect_false(db3.available_targets("A").has("C"), "已占用目标不出现在新增列表")
	t.expect_true(db3.available_targets("A").has("B"), "未占用目标可选")
	t.expect_true(db3.available_targets("A", tr_ab).has("C"), "编辑自身时保留当前目标")
	t.expect_false(db3.available_targets("A", tr_ab).has("A"), "可用目标不含自身场景")
	t.expect(db3.available_targets("__end__").size(), 0, "结束节点没有出口目标")
