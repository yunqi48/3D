extends RefCounted

const Graph = preload("res://Sctipt/SceneInteraction/SceneInteractionGraph.gd")

func run(t) -> void:
	var g := Graph.from_dict({
		"nodes": [
			{"id": "evt", "type": "hotspot_event", "pos": [0, 0]},
			{"id": "desc", "type": "get_state_text", "pos": [200, 0], "data": {"table": "coat"}},
			{"id": "show", "type": "show_text", "pos": [400, 0]},
			{"id": "end", "type": "end", "pos": [600, 0]},
		],
		"edges": [
			{"from": "evt", "from_pin": "exec", "to": "show", "to_pin": "exec"},
			{"from": "desc", "from_pin": "text", "to": "show", "to_pin": "text"},
			{"from": "show", "from_pin": "exec", "to": "end", "to_pin": "exec"},
		],
	})
	t.expect(g.get_node("evt").get("type"), "hotspot_event", "按 id 取节点")
	t.expect(g.exec_target("evt", "exec"), "show", "exec 连线")
	t.expect(g.data_source_pin("show", "text"), "text", "数据连线源引脚")
	t.expect(g.data_source("show", "text").get("type"), "get_state_text", "数据源节点")
	t.expect(g.exec_target("show", "exec"), "end", "第二段 exec")

	g.add_node({"id": "flag", "type": "set_flag", "pos": [400, 100]})
	g.add_edge({"from": "show", "from_pin": "exec", "to": "flag", "to_pin": "exec"})
	t.expect(g.has_node("flag"), true, "新增节点")
	t.expect(g.exec_target("show", "exec"), "flag", "新连线覆盖同口")

	var roundtrip := Graph.from_dict(g.to_dict())
	t.expect(roundtrip.nodes.size(), g.nodes.size(), "节点往返")
	t.expect(roundtrip.exec_target("show", "exec"), "flag", "连线往返")
