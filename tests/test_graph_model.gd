extends RefCounted

func run(t) -> void:
	var raw := [
		{
			"Scene": "Bunker",
			"DialogueName": "Bunker.001",
			"attributes": {"name": "AI-9", "pid": 1},
			"content": "A",
			"links": "Bunker.002",
			"_comment": "保留我"
		},
		{
			"Scene": "Bunker",
			"DialogueName": "Bunker.002",
			"attributes": {"name": "幸存者", "pid": 2},
			"content": "B",
			"links": null,
			"choices": [
				{"text": "走", "links": "Bunker.003"},
				{"text": "留", "links": null}
			]
		},
		{
			"Scene": "Bunker",
			"DialogueName": "Bunker.003",
			"attributes": {"name": "幸存者", "pid": 2},
			"content": "C",
			"links": null,
			"ending": {"id": "e1"}
		}
	]

	var g := DialogueGraph.from_array(raw)
	t.expect(g.nodes.size(), 3, "节点数")
	t.expect(g.index_of("Bunker.002"), 1, "按名字取索引")
	t.expect(g.index_of("不存在"), -1, "未知名字返回 -1")
	t.expect(g.has_choices(1), true, "Bunker.002 是分支")
	t.expect(g.has_choices(0), false, "Bunker.001 不是分支")

	var edges := g.edges_of(1)
	t.expect(edges.size(), 1, "空 links 的选项不产生边")
	t.expect(edges[0].target, "Bunker.003", "选项边目标")
	t.expect(edges[0].choice_index, 0, "选项边索引")

	t.expect(g.links_of(0), "Bunker.002", "普通 links 读取")
	t.expect(g.links_of(2), "", "null links 归一为空串")

	# 无损往返：未改动时序列化结果与输入完全一致（含 _comment）
	t.expect(JSON.stringify(g.to_array()), JSON.stringify(raw), "无损往返")

	# patch 不丢未知键
	g.set_links(0, "Bunker.003")
	t.expect(g.nodes[0]["_comment"], "保留我", "patch 后未知键仍在")

	# 线性节点转为分支：创建 choices 且 links 必须置空
	g.set_links(0, "Bunker.002")
	var arr := g.ensure_choices(0)
	t.expect(arr.size(), 0, "转为分支后 choices 初始为空")
	t.expect(g.nodes[0]["links"], null, "转为分支后 links 置空")
	arr.append({"text": "继续", "links": "Bunker.002"})
	t.expect(g.edges_of(0).size(), 1, "新增选项产生出边")
	t.expect(g.edges_of(0)[0].target, "Bunker.002", "选项目标")

	# 设为结局：links 置空、choices 移除；可再清除
	g.set_ending(0, {"id": "e_test", "title": "结局"})
	t.expect(g.nodes[0]["links"], null, "设为结局后 links 置空")
	t.expect(g.ending_of(0).get("id"), "e_test", "结局可读")
	t.expect(g.has_choices(0), false, "设为结局会移除选项")
	g.clear_ending(0)
	t.expect(g.ending_of(0).is_empty(), true, "移除结局")

	# 布局读写
	t.expect_true(is_nan(g.position_of(0).x), "无坐标时返回 NaN")
	g.set_position(0, Vector2(120, 340))
	t.expect(g.position_of(0), Vector2(120, 340), "坐标读写")
	t.expect(JSON.stringify(g.to_array()[0]["_editor"]["pos"]), "[120,340]", "坐标序列化为整数数组")

	# 节点级检定（被动）：两个出口
	var gc := DialogueGraph.from_array([
		{"DialogueName": "C.1", "attributes": {"pid": 1}, "content": "", "links": null,
			"check": {"skill": "聆听", "success": "C.2", "failure": "C.3"}},
		{"DialogueName": "C.2", "attributes": {"pid": 1}, "content": "", "links": null},
		{"DialogueName": "C.3", "attributes": {"pid": 1}, "content": "", "links": null},
	])
	t.expect(gc.has_check(0), true, "节点检定可读")
	t.expect(gc.check_target(0, "success"), "C.2", "成功目标")
	t.expect(gc.edges_of(0).size(), 2, "节点检定两个出口")
	t.expect(gc.target_for_row(0, {"outcome": "failure"}), "C.3", "按行取失败目标")
	gc.set_check_target(0, "failure", "C.2")
	t.expect(gc.check_target(0, "failure"), "C.2", "写入失败目标")

	# 选项级检定（主动）：两个出口
	var gch := DialogueGraph.from_array([
		{"DialogueName": "D.1", "attributes": {"pid": 1}, "content": "", "links": null,
			"choices": [{"text": "搜查", "check": {"skill": "侦查", "success": "D.2", "failure": "D.3"}}]},
		{"DialogueName": "D.2", "attributes": {"pid": 1}, "content": "", "links": null},
		{"DialogueName": "D.3", "attributes": {"pid": 1}, "content": "", "links": null},
	])
	t.expect(gch.check_of_choice(0, 0).get("skill"), "侦查", "选项检定技能")
	t.expect(gch.check_target_of_choice(0, 0, "success"), "D.2", "选项检定成功目标")
	t.expect(gch.edges_of(0).size(), 2, "选项检定两个出口")
	t.expect(gch.target_for_row(0, {"choice_index": 0, "outcome": "success"}), "D.2", "选项行取目标")

	# 等待分支：作为可连线的输出口读写，并参与 edges_of / 布局 / 校验
	var gw := DialogueGraph.from_array([
		{"DialogueName": "W.1", "content": "", "wait": {"branches": [
			{"if": [["flag", "drawer_opened", "==", true]], "links": "W.2"},
			{"if": [["flag", "coat_opened", "==", true]], "links": ""},
		]}},
		{"DialogueName": "W.2", "content": "抽屉"},
		{"DialogueName": "W.3", "content": "默认"},
	])
	t.expect(gw.wait_branches_of(0).size(), 2, "读取等待分支")
	t.expect(gw.wait_branch_links(0, 0), "W.2", "分支目标")
	t.expect(gw.wait_branch_links(0, 1), "", "分支留空且节点没有 links")
	t.expect(gw.target_for_row(0, {"branch_index": 1}), "", "按分支行取目标")
	t.expect(gw.edges_of(0).size(), 1, "只有已连接的分支产生边")
	t.expect(gw.edges_of(0)[0].branch_index, 0, "等待边带分支索引")
	gw.set_wait_branch_links(0, 1, "W.3")
	t.expect(gw.nodes[0]["wait"]["branches"][1]["links"], "W.3", "写回分支目标")
	t.expect(gw.edges_of(0).size(), 2, "写入后两条边")
	gw.set_wait_branch_links(0, 0, "")
	t.expect(gw.nodes[0]["wait"]["branches"][0]["links"], null, "清空分支目标")

	# 旧 wait.if 读取为一个分支；写入时迁移为 branches
	var glegacy := DialogueGraph.from_array([
		{"DialogueName": "L.1", "content": "", "links": "L.2",
			"wait": {"if": [["flag", "x", "==", true]]}},
		{"DialogueName": "L.2", "content": "x"},
	])
	t.expect(glegacy.wait_branches_of(0).size(), 1, "旧 wait.if 视作一个分支")
	t.expect(glegacy.wait_branch_links(0, 0), "L.2", "旧分支回退节点 links")
	glegacy.set_wait_branch_links(0, 0, "L.2")
	t.expect_true(glegacy.nodes[0]["wait"].get("branches") is Array, "写入时迁移为 branches")
	t.expect_false(glegacy.nodes[0]["wait"].has("if"), "迁移后移除旧 if")
