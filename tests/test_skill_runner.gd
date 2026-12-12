extends RefCounted

const Runner := preload("res://Sctipt/SceneInteraction/InteractionRunner.gd")


func run(t) -> void:
	var runner = Runner.new()
	var terminated: Array = []
	runner.terminated.connect(func(run_id: int, reason: String) -> void:
		terminated.append([run_id, reason]))
	var graph := {
		"nodes": [
			{"id": "evt", "type": "hotspot_event"},
			{"id": "txt", "type": "show_text", "text": "检查"},
			{"id": "end", "type": "end"},
		],
		"edges": [
			{"from": "evt", "from_pin": "exec", "to": "txt", "to_pin": "exec"},
			{"from": "txt", "from_pin": "exec", "to": "end", "to_pin": "exec"},
		],
	}
	t.expect_true(runner.run_skill_graph(graph, {"target_id": "desk", "skill": "侦查"}), "启动技能图")
	t.expect(terminated, [[1, "completed"]], "自然结束带原因")
	t.expect_false(runner.run_skill_graph({"nodes": [], "edges": []}, {}), "空事件图启动失败")

	# 等待型图（play_dialogue）用于验证取消带原因，且重复取消不重复发信号。
	var waiting_graph := {
		"nodes": [
			{"id": "evt", "type": "hotspot_event"},
			{"id": "dlg", "type": "play_dialogue", "entry": "x"},
		],
		"edges": [
			{"from": "evt", "from_pin": "exec", "to": "dlg", "to_pin": "exec"},
		],
	}
	var runner2 = Runner.new()
	var reasons: Array = []
	runner2.terminated.connect(func(_id: int, reason: String) -> void:
		reasons.append(reason))
	t.expect_true(runner2.run_skill_graph(waiting_graph, {}), "启动等待图")
	runner2.cancel("scene_changed")
	t.expect(reasons, ["scene_changed"], "取消带原因")
	runner2.cancel("again")
	t.expect(reasons, ["scene_changed"], "重复取消不重复发")
	runner.free()
	runner2.free()
