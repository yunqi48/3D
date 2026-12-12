extends RefCounted

## 对话生命周期：会话 ID、终止原因、Runner 继续/取消、转场提交时机。

const Runner := preload("res://Sctipt/SceneInteraction/InteractionRunner.gd")
const DIRECTOR := preload("res://Sctipt/SceneDirector.gd")
const TEMP_DIALOGUE := "user://lifecycle_dialogue.json"
const TEMP_SCENES := "user://lifecycle_scenes.json"
const TEMP_INTERACTIONS := "user://lifecycle_interactions.json"
const BASE_SCENES := "res://Text/Scenes.json"


class OrderPanel extends Node:
	var events: Array = []

	func load_dialogue_file(_path: String) -> bool:
		events.append("load")
		return true

	func start_dialogue(_entry: String) -> bool:
		events.append("start")
		return true

	func terminate_dialogue(reason: String) -> void:
		events.append("terminate:" + reason)


func run(t) -> void:
	DIRECTOR.pending_scene_id = ""
	DIRECTOR.pending_entry = ""
	_test_dialogue_lifecycle(t)
	_test_advance_once(t)
	_test_empty_speaker(t)
	_test_runner_cancel(t)
	_test_transition_order(t)
	_test_bridge_lifecycle(t)
	_cleanup()


func _cleanup() -> void:
	TransitionController.reload(BASE_SCENES)
	GameState.vars.erase("lifecycle_flag")
	DIRECTOR.pending_scene_id = ""
	DIRECTOR.pending_entry = ""
	for path in [TEMP_DIALOGUE, TEMP_SCENES, TEMP_INTERACTIONS]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _new_panel():
	var panel = load("res://Scene/mainpanle.tscn").instantiate()
	panel.set("dialogue_path", TEMP_DIALOGUE)
	panel._ready()
	return panel


# ---------- 1. mainpanle 会话生命周期 ----------

func _test_dialogue_lifecycle(t) -> void:
	JsonHelper.save_json_file(TEMP_DIALOGUE, [
		{"Scene": "Life", "DialogueName": "Life.001", "content": "第一句"},
		{"Scene": "Life", "DialogueName": "Life.002", "content": "第二句"},
	])
	var panel = _new_panel()
	var started: Array = []
	var ended: Array = []
	var failed: Array = []
	panel.dialogue_session_started.connect(func(sid: int, entry: String) -> void:
		started.append([sid, entry]))
	panel.dialogue_terminated.connect(func(sid: int, reason: String) -> void:
		ended.append([sid, reason]))
	panel.dialogue_start_failed.connect(func(entry: String) -> void:
		failed.append(entry))

	t.expect_true(panel.start_dialogue("Life.001"), "启动自然结束对话")
	t.expect(started.size(), 1, "建立第一个会话")
	t.expect(started[0], [1, "Life.001"], "先发 session_started")
	panel.call("_skip_typing")
	panel.call("_advance")
	t.expect(ended.size(), 1, "自然结束发一次终止")
	t.expect(ended[0], [1, "natural"], "自然结束原因")
	t.expect_false(bool(panel.get("_session_open")), "自然结束后会话关闭")

	t.expect_true(panel.start_dialogue("Life.002"), "启动第二段对话")
	t.expect(started.size(), 2, "第二个会话建立")
	panel.call("_skip_typing")
	panel.call("_advance")
	t.expect(ended[1], [2, "natural"], "第二段自然结束")

	t.expect_true(panel.start_dialogue("Life.001"), "启动将被中断的会话")
	t.expect(started.size(), 3, "第三个会话建立")
	t.expect_true(panel.start_dialogue("Life.002"), "新对话替换旧对话")
	t.expect(ended[2], [3, "interrupted"], "旧会话以 interrupted 终止")
	t.expect(started.size(), 4, "新会话建立")

	t.expect_false(panel.start_dialogue("Life.missing"), "缺失入口启动失败")
	t.expect(failed, ["Life.missing"], "发 start_failed 信号")
	t.expect_true(bool(panel.get("_session_open")), "启动失败保留当前会话")
	t.expect(ended.size(), 3, "启动失败不终止当前会话")
	panel.free()


## 推进键一次按下只推进一句；按住时的系统重复不能把整段对话自动播完。
func _test_advance_once(t) -> void:
	JsonHelper.save_json_file(TEMP_DIALOGUE, [
		{"Scene": "Adv", "DialogueName": "Adv.001", "content": "第一句", "links": "Adv.002"},
		{"Scene": "Adv", "DialogueName": "Adv.002", "content": "第二句", "links": null},
	])
	var panel = _new_panel()
	t.expect_true(panel.start_dialogue("Adv.001"), "启动推进测试对话")
	panel.call("_skip_typing")
	t.expect(panel.current_index, 0, "初始在第一句")

	# 按住推进键：第一次推进一句，之后保持按住不再推进。
	Input.action_press(InputManager.ADVANCE)
	panel._process(0.0)
	t.expect(panel.current_index, 1, "按一次推进到第二句")
	panel._process(0.0)
	panel._process(0.0)
	t.expect(panel.current_index, 1, "按住不放不会继续跳句")
	t.expect_true(panel.is_active(), "按住时对话仍保持")

	# 松开后重新武装；仅松开不会推进，下一次推进才结束。
	Input.action_release(InputManager.ADVANCE)
	panel._process(0.0)
	panel._process(0.0)
	t.expect_true(panel.is_active(), "仅松开不会推进")
	t.expect_true(bool(panel.get("_advance_armed")), "松开后重新武装")
	panel.call("_skip_typing")
	panel.call("_advance")
	t.expect_false(panel.is_active(), "武装后的下一次推进结束对话")
	panel.free()

	# 结局：保留横幅、会话关闭、重复终止被忽略
	JsonHelper.save_json_file(TEMP_DIALOGUE, [
		{
			"Scene": "Life",
			"DialogueName": "Life.end",
			"content": "",
			"ending": {"id": "life_end", "title": "终", "subtitle": "幕"},
		},
	])
	var end_panel = _new_panel()
	var end_started: Array = []
	var end_ended: Array = []
	var ended_ids: Array = []
	end_panel.dialogue_session_started.connect(func(sid: int, entry: String) -> void:
		end_started.append([sid, entry]))
	end_panel.dialogue_terminated.connect(func(sid: int, reason: String) -> void:
		end_ended.append([sid, reason]))
	end_panel.dialogue_ended.connect(func(id: String) -> void:
		ended_ids.append(id))

	t.expect_true(end_panel.start_dialogue("Life.end"), "启动结局对话")
	t.expect(end_started.size(), 1, "结局也先建立会话")
	t.expect(end_ended.size(), 1, "结局发一次终止")
	t.expect(end_ended[0], [1, "ending"], "结局终止原因")
	t.expect(ended_ids, ["life_end"], "结局信号")
	t.expect_false(bool(end_panel.get("_session_open")), "结局后会话关闭")
	t.expect_true(bool(end_panel.get("_dialogue_over")), "结局保持推进锁定")
	t.expect_true(end_panel.is_active(), "结局保留 active")
	t.expect_true(end_panel.get_node("EndingBanner").visible, "结局横幅保留")
	end_panel.terminate_dialogue("transition")
	t.expect(end_ended.size(), 1, "结局后重复终止被忽略")
	end_panel.free()


# ---------- 1.1 空名字 = 旁白 ----------

func _test_empty_speaker(t) -> void:
	JsonHelper.save_json_file(TEMP_DIALOGUE, [
		{
			"Scene": "Narr",
			"DialogueName": "Narr.001",
			"attributes": {"pid": -1, "name": ""},
			"content": "雨还在下。",
		},
	])
	var panel = _new_panel()
	var speaker: Label = panel.get_node("DialogueBox/Margin/VBox/Line/SpeakerText")
	var speak: RichTextLabel = panel.get_node("DialogueBox/Margin/VBox/Line/SpeakText")
	t.expect_true(panel.start_dialogue("Narr.001"), "启动旁白对话")
	t.expect(speaker.text, "", "空名字不显示说话人，也没有孤立冒号")
	t.expect(speak.text, "雨还在下。", "旁白正文正常显示")
	panel.free()


# ---------- 2. InteractionRunner 继续/取消 ----------

func _graph_data() -> Dictionary:
	return {
		"hotspots": {
			"h": {
				"mode": "graph",
				"graph": {
					"nodes": [
						{"id": "evt", "type": "hotspot_event"},
						{"id": "talk", "type": "play_dialogue", "entry": "x"},
						{"id": "end", "type": "end"},
					],
					"edges": [
						{"from": "evt", "from_pin": "exec", "to": "talk", "to_pin": "exec"},
						{"from": "talk", "from_pin": "exec", "to": "end", "to_pin": "exec"},
					],
				},
			},
		},
		"functions": {},
		"state_tables": {},
	}


func _test_runner_cancel(t) -> void:
	var graph_data := _graph_data()

	var runner = Runner.new()
	var finished: Array = []
	runner.finished.connect(func() -> void: finished.append(1))
	runner.setup(graph_data, {"vars": {}, "unlocked": {}})
	t.expect_true(runner.run("h"), "图 runner 启动")
	t.expect(finished.size(), 0, "play_dialogue 等待中未结束")
	runner.cancel()
	t.expect(finished.size(), 1, "取消结束图 runner")
	runner.cancel()
	t.expect(finished.size(), 1, "重复取消不重复结束")
	runner.free()

	var runner2 = Runner.new()
	var finished2: Array = []
	runner2.finished.connect(func() -> void: finished2.append(1))
	runner2.setup(graph_data, {"vars": {}, "unlocked": {}})
	runner2.run("h")
	runner2.resume_dialogue()
	t.expect(finished2.size(), 1, "自然恢复后从 exec 继续到 end")
	runner2.resume_dialogue()
	t.expect(finished2.size(), 1, "重复恢复不重复结束")
	runner2.free()

	var object_data := {
		"hotspots": {
			"o": {
				"mode": "object",
				"states": [{
					"default": true,
					"text": "",
					"actions": [
						{"type": "play_dialogue", "entry": "x"},
						{"type": "set_flag", "kind": "flag", "name": "lifecycle_flag", "op": "set", "value": true},
					],
				}],
			},
		},
		"functions": {},
		"state_tables": {},
	}
	var runner3 = Runner.new()
	var finished3: Array = []
	runner3.finished.connect(func() -> void: finished3.append(1))
	runner3.setup(object_data, {"vars": {}, "unlocked": {}})
	runner3.run("o")
	runner3.cancel()
	t.expect(finished3.size(), 1, "取消结束物件 runner")
	t.expect_false(bool(GameState.vars.get("lifecycle_flag", false)), "取消后不继续后续动作")
	runner3.free()

	GameState.vars.erase("lifecycle_flag")
	var runner4 = Runner.new()
	var finished4: Array = []
	runner4.finished.connect(func() -> void: finished4.append(1))
	runner4.setup(object_data, {"vars": {}, "unlocked": {}})
	runner4.run("o")
	runner4.resume_dialogue()
	t.expect(finished4.size(), 1, "物件模式自然恢复后结束")
	t.expect_true(bool(GameState.vars.get("lifecycle_flag", false)), "物件模式恢复后执行下一条动作")
	runner4.free()
	GameState.vars.erase("lifecycle_flag")


# ---------- 3. TransitionController 提交顺序 ----------

func _test_transition_order(t) -> void:
	JsonHelper.save_json_file(TEMP_DIALOGUE, [
		{"Scene": "T", "DialogueName": "T.001", "content": "x"},
	])
	JsonHelper.save_json_file(TEMP_SCENES, {
		"version": 1,
		"scenes": [{
			"scene_id": "T",
			"name": "T",
			"entry_dialogue_id": "T.001",
			"files": {"dialogue": TEMP_DIALOGUE, "interactions": "", "states": ""},
		}],
		"transitions": [
			{"transition_id": "ch", "from": "A", "to": "T", "target_type": "chapter", "if": []},
			{
				"transition_id": "sc", "from": "A", "to": "", "target_type": "scene",
				"target_scene_path": "res://Scene/main.tscn", "if": [],
			},
		],
	})
	TransitionController.reload(TEMP_SCENES)

	var panel := OrderPanel.new()
	var chapter: Dictionary = TransitionController.request("ch", panel)
	t.expect_true(bool(chapter.get("ok", false)), "章节转场成功")
	t.expect(panel.events, ["load", "terminate:transition", "start"], "章节转场顺序：加载→终止旧会话→启动新对话")

	panel.events.clear()
	var changed: Array = []
	TransitionController.scene_changer = func(path: String) -> bool:
		changed.append(path)
		return true
	var scene: Dictionary = TransitionController.request("sc", panel)
	t.expect_true(bool(scene.get("ok", false)), "场景转场成功")
	t.expect(panel.events, ["terminate:transition"], "场景转场在切换前终止旧会话")
	t.expect(changed, ["res://Scene/main.tscn"], "执行场景切换")

	panel.events.clear()
	var missing: Dictionary = TransitionController.request("missing", panel)
	t.expect_false(bool(missing.get("ok", true)), "未知转场失败")
	t.expect(panel.events, [], "转场失败不终止旧会话")

	TransitionController.scene_changer = Callable()
	panel.free()
	TransitionController.reload(BASE_SCENES)


# ---------- 4. tutorial_home 桥接 ----------

func _write_bridge_files(dialogue: Array, scenes: Dictionary, entries: Dictionary) -> void:
	JsonHelper.save_json_file(TEMP_DIALOGUE, dialogue)
	if scenes.is_empty():
		TransitionController.reload(BASE_SCENES)
	else:
		JsonHelper.save_json_file(TEMP_SCENES, scenes)
		TransitionController.reload(TEMP_SCENES)
	var hotspots := {}
	for id in entries:
		hotspots[id] = {
			"label": id,
			"mode": "object",
			"description": "",
			"content": "",
			"states": [{
				"default": true,
				"text": "",
				"actions": [{"type": "play_dialogue", "entry": str(entries[id])}],
			}],
		}
	JsonHelper.save_json_file(TEMP_INTERACTIONS, {
		"version": 1,
		"hotspots": hotspots,
		"functions": {},
		"state_tables": {},
		"meta": {"home_dialogue_path": TEMP_DIALOGUE},
	})


func _new_home():
	DIRECTOR.pending_scene_id = ""
	DIRECTOR.pending_entry = ""
	var home = load("res://Scene/tutorial_home.tscn").instantiate()
	home.set("interaction_path", TEMP_INTERACTIONS)
	home._ready()
	return home


func _test_bridge_lifecycle(t) -> void:
	# 结局：取消 runner，保留结局面板
	_write_bridge_files([
		{
			"Scene": "Life",
			"DialogueName": "Life.end",
			"content": "",
			"ending": {"id": "life_end", "title": "", "subtitle": ""},
		},
	], {}, {"machine": "Life.end"})
	var home = _new_home()
	var panel = home.get("_panel")
	var terminated: Array = []
	panel.dialogue_terminated.connect(func(_sid: int, reason: String) -> void:
		terminated.append(reason))
	home.call("_on_hotspot", "machine")
	t.expect_true(home.get("_runner") == null, "结局后 runner 被取消")
	t.expect_false(bool(home.get("_graph_running")), "结局后交互图结束")
	t.expect(terminated, ["ending"], "桥接收到 ending 终止")
	t.expect_true(panel.is_active(), "结局面板保持")
	t.expect_true(bool(home.get("_locked")), "结局保持场景锁定")
	home.free()

	# Chapter 转场：取消旧 runner，新对话结束不恢复旧交互图
	_write_bridge_files([
		{"Scene": "Life", "DialogueName": "Life.trans", "content": "", "transition": "life_go"},
		{"Scene": "Next", "DialogueName": "Next.001", "content": "到了"},
	], {
		"version": 1,
		"scenes": [{
			"scene_id": "Next",
			"name": "Next",
			"entry_dialogue_id": "Next.001",
			"files": {"dialogue": TEMP_DIALOGUE, "interactions": "", "states": ""},
		}],
		"transitions": [{
			"transition_id": "life_go",
			"from": "Life",
			"to": "Next",
			"target_type": "chapter",
			"if": [],
		}],
	}, {"window": "Life.trans"})
	var home2 = _new_home()
	var panel2 = home2.get("_panel")
	var terminated2: Array = []
	panel2.dialogue_terminated.connect(func(_sid: int, reason: String) -> void:
		terminated2.append(reason))
	home2.call("_on_hotspot", "window")
	t.expect_true(home2.get("_runner") == null, "转场后旧 runner 被取消")
	t.expect_false(bool(home2.get("_graph_running")), "转场后旧交互图结束")
	t.expect(terminated2, ["transition"], "桥接收到 transition 终止")
	var dialogues: Array = panel2.get("dialogues")
	var idx := int(panel2.get("current_index"))
	t.expect(str(dialogues[idx].get("dialogue_name", "")), "Next.001", "进入目标章节对话")
	t.expect_true(bool(home2.get("_locked")), "章节转场后保持锁定")
	panel2.call("_skip_typing")
	panel2.call("_advance")
	t.expect_true(home2.get("_runner") == null, "新对话结束不恢复旧 runner")
	t.expect_false(bool(home2.get("_locked")), "新对话自然结束后解锁")
	home2.free()

	# 转场失败：不终止当前会话，保留 runner
	_write_bridge_files([
		{"Scene": "Life", "DialogueName": "Life.bad", "content": "", "transition": "missing_t"},
	], {}, {"coat": "Life.bad"})
	var home3 = _new_home()
	var panel3 = home3.get("_panel")
	var terminated3: Array = []
	panel3.dialogue_terminated.connect(func(_sid: int, reason: String) -> void:
		terminated3.append(reason))
	home3.call("_on_hotspot", "coat")
	t.expect_true(home3.get("_runner") != null, "转场失败保留 runner")
	t.expect_true(panel3.is_active(), "转场失败保留当前对话")
	t.expect(terminated3, [], "转场失败不终止会话")
	panel3.terminate_dialogue("interrupted")
	t.expect_true(home3.get("_runner") == null, "清理时取消 runner")
	home3.free()

	# 启动失败：取消 runner，不进入对话
	_write_bridge_files([
		{"Scene": "Life", "DialogueName": "Life.001", "content": "正常"},
	], {}, {"sofa": "Life.missing"})
	var home4 = _new_home()
	var panel4 = home4.get("_panel")
	home4.call("_on_hotspot", "sofa")
	t.expect_true(home4.get("_runner") == null, "入口缺失时取消 runner")
	t.expect_false(bool(home4.get("_graph_running")), "入口缺失时交互图结束")
	t.expect_false(panel4.is_active(), "入口缺失时不进入对话")
	home4.free()

	# 旧对话被新对话替换：旧回调取消，新回调只在自然结束时执行
	_write_bridge_files([
		{"Scene": "Life", "DialogueName": "Life.001", "content": "一"},
		{"Scene": "Life", "DialogueName": "Life.002", "content": "二"},
	], {}, {"table": "Life.001"})
	var home5 = _new_home()
	var panel5 = home5.get("_panel")
	var calls: Array = []
	home5.call("_play_dialogue", "Life.001",
		func() -> void: calls.append("resume1"),
		func() -> void: calls.append("cancel1"))
	home5.call("_play_dialogue", "Life.002",
		func() -> void: calls.append("resume2"),
		func() -> void: calls.append("cancel2"))
	t.expect(calls, ["cancel1"], "旧对话被替换时取消旧回调")
	panel5.call("_skip_typing")
	panel5.call("_advance")
	t.expect(calls, ["cancel1", "resume2"], "新对话自然结束执行新回调")
	home5.free()
