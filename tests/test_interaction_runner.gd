extends RefCounted

const Runner = preload("res://Sctipt/SceneInteraction/InteractionRunner.gd")

func run(t) -> void:
	var data := {
		"state_tables": {
			"greet": [{"default": "你好"}],
			"coat": [
				{"if": [["flag", "found_keys", "==", true]], "text": "口袋空了。"},
				{"default": "口袋鼓着。"},
			],
		},
		"functions": {
			"describe": {
				"inputs": [{"name": "table"}],
				"outputs": [{"name": "text"}],
				"graph": {
					"nodes": [
						{"id": "entry", "type": "function_entry"},
						{"id": "state", "type": "get_state_text"},
						{"id": "ret", "type": "function_return"},
					],
					"edges": [
						{"from": "entry", "from_pin": "table", "to": "state", "to_pin": "table"},
						{"from": "state", "from_pin": "text", "to": "ret", "to_pin": "text"},
					],
				},
			},
		},
		"hotspots": {
			"simple": {"graph": {
				"nodes": [
					{"id": "evt", "type": "hotspot_event"},
					{"id": "show", "type": "show_text", "table": "greet"},
					{"id": "end", "type": "end"},
				],
				"edges": [
					{"from": "evt", "from_pin": "exec", "to": "show", "to_pin": "exec"},
					{"from": "show", "from_pin": "exec", "to": "end", "to_pin": "exec"},
				],
			}},
			"branch": {"graph": {
				"nodes": [
					{"id": "evt", "type": "hotspot_event"},
					{"id": "br", "type": "branch", "condition": [["flag", "go", "==", true]]},
					{"id": "a", "type": "show_text", "text": "A"},
					{"id": "b", "type": "show_text", "text": "B"},
				],
				"edges": [
					{"from": "evt", "from_pin": "exec", "to": "br", "to_pin": "exec"},
					{"from": "br", "from_pin": "true", "to": "a", "to_pin": "exec"},
					{"from": "br", "from_pin": "false", "to": "b", "to_pin": "exec"},
				],
			}},
			"talk": {"graph": {
				"nodes": [
					{"id": "evt", "type": "hotspot_event"},
					{"id": "talk", "type": "play_dialogue", "entry": "Home.001"},
					{"id": "end", "type": "end"},
				],
				"edges": [
					{"from": "evt", "from_pin": "exec", "to": "talk", "to_pin": "exec"},
					{"from": "talk", "from_pin": "exec", "to": "end", "to_pin": "exec"},
				],
			}},
			"check": {"graph": {
				"nodes": [
					{"id": "evt", "type": "hotspot_event"},
					{"id": "chk", "type": "skill_check", "skill": "侦查", "difficulty": "regular"},
					{"id": "ok", "type": "show_text", "text": "成功"},
					{"id": "bad", "type": "show_text", "text": "失败"},
				],
				"edges": [
					{"from": "evt", "from_pin": "exec", "to": "chk", "to_pin": "exec"},
					{"from": "chk", "from_pin": "success", "to": "ok", "to_pin": "exec"},
					{"from": "chk", "from_pin": "failure", "to": "bad", "to_pin": "exec"},
				],
			}},
			"object": {
				"mode": "object",
				"description": "物件描述",
				"content": "物件内容",
				"states": [
					{"if": [["flag", "go", "==", true]], "text": "对象文本", "actions": [
						{"type": "play_dialogue", "entry": "Home.001"},
						{"type": "set_flag", "kind": "flag", "name": "object_after", "op": "set", "value": true},
					]},
					{"default": true, "text": "默认文本"},
				],
			},
			"object_text": {
				"mode": "object",
				"content": "内容",
				"states": [
					{"default": true, "text": "状态", "actions": [
						{"type": "show_text", "text": "动作文本"},
					]},
				],
			},
			"object_check": {
				"mode": "object",
				"states": [
					{"default": true, "text": "检定", "actions": [
						{"type": "skill_check", "skill": "侦查", "difficulty": "regular",
							"success": [{"type": "set_flag", "kind": "flag", "name": "check_ok", "op": "set", "value": true}],
							"failure": [{"type": "set_flag", "kind": "flag", "name": "check_bad", "op": "set", "value": true}]},
						{"type": "set_flag", "kind": "flag", "name": "after_check", "op": "set", "value": true},
					]},
				],
			},
			"object_transition": {
				"mode": "object",
				"states": [
					{"default": true, "text": "开门", "actions": [
						{"type": "change_transition", "transition_id": "leave_home"},
						{"type": "set_flag", "kind": "flag", "name": "after_transition", "op": "set", "value": true},
					]},
				],
			},
			"graph_transition": {"graph": {
				"nodes": [
					{"id": "evt", "type": "hotspot_event"},
					{"id": "go", "type": "change_transition", "transition_id": "leave_home"},
				],
				"edges": [
					{"from": "evt", "from_pin": "exec", "to": "go", "to_pin": "exec"},
				],
			}},
			"func": {"graph": {
				"nodes": [
					{"id": "evt", "type": "hotspot_event"},
					{"id": "lit", "type": "literal", "value": "coat"},
					{"id": "call", "type": "function_call", "function": "describe"},
					{"id": "show", "type": "show_text"},
					{"id": "end", "type": "end"},
				],
				"edges": [
					{"from": "evt", "from_pin": "exec", "to": "show", "to_pin": "exec"},
					{"from": "lit", "from_pin": "value", "to": "call", "to_pin": "table"},
					{"from": "call", "from_pin": "text", "to": "show", "to_pin": "text"},
					{"from": "show", "from_pin": "exec", "to": "end", "to_pin": "exec"},
				],
			}},
		},
	}

	var runner = Runner.new()
	var texts: Array = []
	var finished: Array = []
	runner.show_text.connect(func(text: String) -> void: texts.append(text))
	runner.finished.connect(func() -> void: finished.append(true))
	runner.setup(data, {"vars": {}, "sheet": null, "unlocked": {}})

	t.expect(runner.run("simple"), true, "simple 可执行")
	t.expect(texts, ["你好"], "show_text 读状态表")
	t.expect(finished.size(), 1, "simple 结束")

	texts.clear()
	finished.clear()
	runner.context["vars"] = {"go": true}
	runner.run("branch")
	t.expect(texts, ["A"], "branch 走 true")

	texts.clear()
	finished.clear()
	runner.play_dialogue.connect(func(_entry: String) -> void: runner.resume_dialogue())
	runner.run("talk")
	t.expect(finished.size(), 1, "对话后继续执行流")

	texts.clear()
	var check_result := {"success": true}
	runner.skill_check.connect(func(_skill: String, _difficulty: String) -> void: runner.resume_check(bool(check_result["success"])))
	runner.run("check")
	t.expect(texts, ["成功"], "检定成功走 success")

	texts.clear()
	runner.run("func")
	t.expect(texts, ["口袋鼓着。"], "函数 + 数据引脚")

	texts.clear()
	finished.clear()
	runner.context["vars"] = {"go": true}
	runner.run("object")
	t.expect(texts, ["物件内容", "对象文本"], "物件模式先 content 后状态文本")
	t.expect(finished.size(), 1, "物件动作完成后结束")
	t.expect_true(bool(GameState.vars.get("object_after", false)), "物件动作设置状态")

	# 物件动作里的 show_text：主文本先显示，动作文本随后显示。
	texts.clear()
	finished.clear()
	runner.run("object_text")
	t.expect(texts, ["内容", "状态", "动作文本"], "物件动作里的 show_text")

	# 物件状态里的 skill_check 动作：成功/失败分支上的动作会继续执行。
	for key in ["check_ok", "check_bad", "after_check"]:
		GameState.vars.erase(key)
	check_result["success"] = true
	texts.clear()
	finished.clear()
	t.expect_true(runner.run("object_check"), "物件 skill_check 可执行")
	t.expect_true(bool(GameState.vars.get("check_ok", false)), "物件检定成功分支")
	t.expect_false(bool(GameState.vars.get("check_bad", false)), "成功时不走失败分支")
	t.expect_true(bool(GameState.vars.get("after_check", false)), "检定后继续执行后续动作")
	t.expect(finished.size(), 1, "物件检定后结束")

	for key in ["check_ok", "check_bad", "after_check"]:
		GameState.vars.erase(key)
	check_result["success"] = false
	finished.clear()
	runner.run("object_check")
	t.expect_true(bool(GameState.vars.get("check_bad", false)), "物件检定失败分支")
	t.expect_false(bool(GameState.vars.get("check_ok", false)), "失败时不走成功分支")
	t.expect_true(bool(GameState.vars.get("after_check", false)), "失败后继续执行后续动作")

	# 场景切换动作：物件模式和图模式都发出 transition_id 并结束。
	var transitions: Array = []
	runner.change_transition.connect(func(id: String) -> void: transitions.append(id))
	GameState.vars.erase("after_transition")
	texts.clear()
	finished.clear()
	runner.run("object_transition")
	t.expect(transitions, ["leave_home"], "物件动作发出 change_transition")
	t.expect(finished.size(), 1, "物件切换后结束")
	t.expect_false(bool(GameState.vars.get("after_transition", false)), "切换后不继续后续动作")

	transitions.clear()
	finished.clear()
	runner.run("graph_transition")
	t.expect(transitions, ["leave_home"], "图节点发出 change_transition")
	t.expect(finished.size(), 1, "图节点切换后结束")

	# 真实教程数据：钥匙和留言都满足时，门发出 leave_home 切换
	var home_data = JsonHelper.read_json_file("res://tests/fixtures/tutorial_home_interactions.json")
	var door_runner = Runner.new()
	var door_ids: Array = []
	door_runner.change_transition.connect(func(id: String) -> void: door_ids.append(id))
	door_runner.play_dialogue.connect(func(_entry: String) -> void: door_runner.resume_dialogue())
	door_runner.setup(home_data, {
		"vars": {"home_found_keys": true, "home_heard_message": true},
		"sheet": null,
		"unlocked": {},
	})
	door_runner.run("door")
	t.expect(door_ids, ["leave_home"], "门热点发出 change_transition")
	door_runner.free()

	if not runner.is_queued_for_deletion():
		runner.free()
