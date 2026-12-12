extends RefCounted

## RoomExplorationSession 单元测试：出口集合、二次验证、默认、幂等、独立对话、状态源。

const SESSION := preload("res://Sctipt/RoomExploration/RoomExplorationSession.gd")

const EXPLORING := 1
const DIALOGUE := 2
const RESOLVING := 3
const ENDED := 4


class MockPanel extends Node:
	signal dialogue_session_started(session_id: int, entry: String)
	signal dialogue_terminated(session_id: int, reason: String)


class MockSheet:
	var san := 0

	func derived() -> Dictionary:
		return {"SAN": san}

	func luck() -> int:
		return 0

	func characteristic(_name: String) -> int:
		return 0

	func skill_value(_name: String) -> int:
		return 0


func run(t) -> void:
	var old_sheet: Callable = GameState.sheet_provider
	GameState.vars.erase("explore_cola")
	GameState.vars.erase("explore_gun")

	# 0 出口 + 默认剧情。
	var default_resolved: Array = []
	var default_session = SESSION.new()
	default_session.resolved.connect(func(_id: int, exit_id: String, link: String, reason: String) -> void:
		default_resolved.append([exit_id, link, reason]))
	_ctx_default(t, default_session, [], "DEFAULT")
	default_session.request_end()
	t.expect(default_session.state, ENDED, "0 出口结束探索")
	t.expect(default_resolved, [["", "DEFAULT", "default"]], "0 出口走默认剧情")
	default_session.free()

	# 1 出口直接进入，多次 request_end 只执行一次。
	var single_resolved: Array = []
	var single_session = SESSION.new()
	single_session.resolved.connect(func(_id: int, exit_id: String, link: String, reason: String) -> void:
		single_resolved.append([exit_id, link, reason]))
	GameState.vars["explore_cola"] = false
	_ctx_default(t, single_session, _cola_exit(), "DEFAULT")
	GameState.apply_effects([["bool", "explore_cola", "set", true]])
	t.expect(single_session.state, EXPLORING, "状态变化不自动恢复")
	t.expect(single_session.current_exits().size(), 1, "当前出口集合更新")
	single_session.request_end()
	single_session.request_end()
	t.expect(single_session.state, ENDED, "单出口结束探索")
	t.expect(single_resolved.size(), 1, "重复 request_end 只执行一次")
	t.expect(single_resolved[0], ["cola", "COLA", "single"], "单出口直接进入")
	single_session.free()

	# 多出口：RESOLVING、二次验证失效、全失效走默认。
	GameState.vars["explore_cola"] = true
	GameState.vars["explore_gun"] = true
	var multi_resolved: Array = []
	var choices: Array = []
	var multi_session = SESSION.new()
	multi_session.resolved.connect(func(_id: int, exit_id: String, link: String, reason: String) -> void:
		multi_resolved.append([exit_id, link, reason]))
	multi_session.choice_required.connect(func(_id: int, options: Array) -> void:
		choices.append(options))
	_ctx_default(t, multi_session, _cola_exit() + _gun_exit(), "DEFAULT")
	multi_session.request_end()
	t.expect(multi_session.state, RESOLVING, "多出口进入选择状态")
	t.expect(choices.size(), 1, "只弹一次选择")
	t.expect(choices[0].size(), 2, "初始两个可选出口")
	multi_session.request_end()
	t.expect(multi_session.state, RESOLVING, "RESOLVING 中重复 request_end 被拒绝")
	t.expect(choices.size(), 1, "重复 request_end 不重复弹窗")
	# 打开弹窗后 gun 条件失效，选择 gun 必须被拒绝并刷新。
	GameState.apply_effects([["bool", "explore_gun", "set", false]])
	multi_session.choose_exit("gun")
	t.expect(multi_session.state, RESOLVING, "失效选择不跳转")
	t.expect_true(choices.size() >= 2, "失效后刷新选择列表")
	t.expect(choices[choices.size() - 1].size(), 1, "刷新后只剩 cola")
	# 再选择 cola 成功。
	multi_session.choose_exit("cola")
	t.expect(multi_resolved, [["cola", "COLA", "chosen"]], "二次验证后进入 cola")
	multi_session.free()

	# 弹窗打开后所有出口失效 -> 默认剧情。
	GameState.vars["explore_cola"] = true
	GameState.vars["explore_gun"] = true
	var all_invalid_resolved: Array = []
	var all_invalid = SESSION.new()
	all_invalid.resolved.connect(func(_id: int, exit_id: String, link: String, reason: String) -> void:
		all_invalid_resolved.append([exit_id, link, reason]))
	_ctx_default(t, all_invalid, _cola_exit() + _gun_exit(), "DEFAULT")
	all_invalid.request_end()
	GameState.apply_effects([["bool", "explore_cola", "set", false]])
	GameState.apply_effects([["bool", "explore_gun", "set", false]])
	t.expect(all_invalid_resolved, [["", "DEFAULT", "all_invalid"]], "全失效走默认剧情")
	t.expect(all_invalid.state, ENDED, "全失效结束探索")
	all_invalid.free()

	# force_end 幂等。
	var force_ended: Array = []
	var force_session = SESSION.new()
	force_session.ended.connect(func(_id: int, reason: String) -> void: force_ended.append(reason))
	_ctx_default(t, force_session, _cola_exit(), "DEFAULT")
	force_session.force_end("test")
	force_session.force_end("test")
	t.expect(force_session.state, ENDED, "force_end 结束")
	t.expect(force_ended.size(), 1, "force_end 幂等")
	force_session.free()

	# can_end 为 false 时（runner/检定/转场锁）request_end 被拒绝。
	var can_end := [false]
	var gate_session = SESSION.new()
	gate_session.start(_context([], "DEFAULT"), null, Callable(), func() -> bool: return can_end[0])
	gate_session.request_end()
	t.expect(gate_session.state, EXPLORING, "can_end 为 false 时不能结束探索")
	can_end[0] = true
	gate_session.request_end()
	t.expect(gate_session.state, ENDED, "can_end 为 true 后可以结束探索")
	gate_session.free()

	# 缺少 default_link：request_end 不静默结束。
	var config_errors: Array = []
	var no_default = SESSION.new()
	no_default.config_error.connect(func(_id: int, msg: String) -> void: config_errors.append(msg))
	no_default.start(_context([], ""))
	no_default.request_end()
	t.expect(no_default.state, EXPLORING, "缺少默认剧情时保持探索")
	t.expect_true(config_errors.size() >= 1, "缺少默认剧情发 config_error")
	no_default.free()

	# unlocked 条件 + 房间通知。
	var unlocked := {"desk": false}
	var unlocked_session = SESSION.new()
	var unlocked_ctx := _context([{"id": "desk", "label": "书桌", "if": [["unlocked", "desk", "==", true]], "links": "DESK"}], "DEFAULT")
	unlocked_session.start(unlocked_ctx, null, func() -> Dictionary: return unlocked)
	t.expect(unlocked_session.current_exits().size(), 0, "未解锁无出口")
	unlocked["desk"] = true
	unlocked_session.notify_room_state_changed()
	t.expect(unlocked_session.current_exits().size(), 1, "房间解锁后出口更新")
	unlocked_session.free()

	# 独立对话：ID 过滤、连续两段、结束后恢复 EXPLORING。
	var panel := MockPanel.new()
	var dialogue_session = SESSION.new()
	dialogue_session.start(_context([], "DEFAULT"), panel)
	panel.dialogue_session_started.emit(1, "source")
	t.expect(dialogue_session.state, EXPLORING, "源会话启动被忽略")
	panel.dialogue_session_started.emit(2, "independent")
	t.expect(dialogue_session.state, DIALOGUE, "进入独立对话状态")
	panel.dialogue_session_started.emit(3, "second")
	t.expect(dialogue_session.state, DIALOGUE, "连续第二段独立对话")
	panel.dialogue_terminated.emit(2, "natural")
	t.expect(dialogue_session.state, DIALOGUE, "旧会话终止被忽略")
	panel.dialogue_terminated.emit(3, "natural")
	t.expect(dialogue_session.state, EXPLORING, "最新会话结束后恢复探索")
	panel.dialogue_session_started.emit(4, "ending")
	panel.dialogue_terminated.emit(4, "ending")
	t.expect(dialogue_session.state, ENDED, "独立对话结局结束探索")
	dialogue_session.free()
	panel.free()

	# 独立对话转场结束探索。
	var transition_panel := MockPanel.new()
	var transition_session = SESSION.new()
	transition_session.start(_context([], "DEFAULT"), transition_panel)
	transition_panel.dialogue_session_started.emit(5, "side")
	transition_panel.dialogue_terminated.emit(5, "transition")
	t.expect(transition_session.state, ENDED, "独立对话转场结束探索")
	transition_session.free()
	transition_panel.free()

	# check_resolved 也会触发重新评估（技能检定结果）。
	GameState.vars["explore_cola"] = false
	var check_session = SESSION.new()
	check_session.start(_context(_cola_exit(), "DEFAULT"))
	t.expect(check_session.current_exits().size(), 0, "check 前无出口")
	GameState.vars["explore_cola"] = true  # 绕过 state_changed，只靠 check_resolved
	GameState.check_resolved.emit({"success": true})
	t.expect(check_session.current_exits().size(), 1, "check_resolved 重新评估出口")
	check_session.free()

	# 角色卡属性变化触发重新评估。
	var sheet := MockSheet.new()
	GameState.sheet_provider = func(): return sheet
	var sheet_session = SESSION.new()
	var sheet_ctx := _context([{"id": "san", "label": "SAN", "if": [["stat", "SAN", ">=", 1]], "links": "SAN"}], "DEFAULT")
	sheet_session.start(sheet_ctx)
	t.expect(sheet_session.current_exits().size(), 0, "SAN 0 无出口")
	sheet.san = 1
	GameState.notify_sheet_changed()
	t.expect(sheet_session.current_exits().size(), 1, "sheet_changed 后出口更新")
	sheet_session.free()
	GameState.sheet_provider = old_sheet

	# ---------- 自动探索 ----------

	# 启动基线、条件满足立即触发、对话结束后继续触发下一个、不重复。
	GameState.vars["explore_cola"] = false
	GameState.vars["explore_gun"] = false
	var auto_panel := MockPanel.new()
	var auto_triggered: Array = []
	var auto_session = SESSION.new()
	auto_session.exit_triggered.connect(func(_id: int, exit_id: String, link: String) -> void:
		auto_triggered.append([exit_id, link]))
	auto_session.start(_auto_context(_cola_exit() + _gun_exit()), auto_panel)
	t.expect(auto_triggered.size(), 0, "启动时不触发未满足出口")
	GameState.apply_effects([["bool", "explore_cola", "set", true]])
	t.expect(auto_triggered, [["cola", "COLA"]], "条件满足立即触发出口")
	t.expect(auto_session.state, DIALOGUE, "触发后进入 DIALOGUE")
	auto_panel.dialogue_session_started.emit(10, "COLA")
	GameState.apply_effects([["bool", "explore_gun", "set", true]])
	t.expect(auto_triggered.size(), 1, "对话期间不并发触发其它出口")
	auto_panel.dialogue_terminated.emit(10, "natural")
	t.expect(auto_session.state, DIALOGUE, "对话结束后立即触发下一个出口")
	t.expect(auto_triggered.size(), 2, "第二个出口在对话结束后触发")
	t.expect(auto_triggered[1], ["gun", "GUN"], "第二个出口目标正确")
	auto_panel.dialogue_session_started.emit(11, "GUN")
	auto_panel.dialogue_terminated.emit(11, "natural")
	t.expect(auto_session.state, EXPLORING, "全部出口播放后回到探索")
	GameState.apply_effects([["bool", "explore_cola", "set", false]])
	GameState.apply_effects([["bool", "explore_cola", "set", true]])
	t.expect(auto_triggered.size(), 2, "已消费出口不重复触发")
	auto_session.free()
	auto_panel.free()

	# 进入时已满足的出口作为基线，不重播。
	GameState.vars["explore_cola"] = true
	var baseline_panel := MockPanel.new()
	var baseline_triggered: Array = []
	var baseline_session = SESSION.new()
	baseline_session.exit_triggered.connect(func(_id: int, exit_id: String, link: String) -> void:
		baseline_triggered.append([exit_id, link]))
	baseline_session.start(_auto_context(_cola_exit()), baseline_panel)
	t.expect(baseline_triggered.size(), 0, "进入时已满足的出口不重播")
	GameState.apply_effects([["bool", "explore_cola", "set", false]])
	GameState.apply_effects([["bool", "explore_cola", "set", true]])
	t.expect(baseline_triggered.size(), 0, "基线出口再次变化也不触发")
	baseline_session.free()
	baseline_panel.free()

	# 无条件出口：进入探索时立即触发。
	var unconditional_triggered: Array = []
	var unconditional_session = SESSION.new()
	unconditional_session.exit_triggered.connect(func(_id: int, exit_id: String, link: String) -> void:
		unconditional_triggered.append([exit_id, link]))
	var no_condition_exit := [{"id": "always", "label": "", "if": [], "links": "ALWAYS"}]
	unconditional_session.start(_auto_context(no_condition_exit), null)
	t.expect(unconditional_triggered, [["always", "ALWAYS"]], "无条件出口进入即触发")
	unconditional_session.free()

	# 房间锁定时挂起，解锁通知后补触发。
	GameState.vars["explore_cola"] = false
	var gate_triggered: Array = []
	var gate_auto = SESSION.new()
	gate_auto.exit_triggered.connect(func(_id: int, exit_id: String, link: String) -> void:
		gate_triggered.append([exit_id, link]))
	var gate_open := [false]
	gate_auto.start(_auto_context(_cola_exit()), null, Callable(), func() -> bool: return gate_open[0])
	GameState.apply_effects([["bool", "explore_cola", "set", true]])
	t.expect(gate_triggered.size(), 0, "房间锁定时不触发")
	gate_open[0] = true
	gate_auto.notify_room_state_changed()
	t.expect(gate_triggered.size(), 1, "解锁通知后补触发")
	gate_auto.free()

	# 启动失败可回到探索。
	GameState.vars["explore_cola"] = false
	var fail_session = SESSION.new()
	fail_session.start(_auto_context(_cola_exit()), null)
	GameState.apply_effects([["bool", "explore_cola", "set", true]])
	t.expect(fail_session.state, DIALOGUE, "触发后等待房间启动")
	fail_session.trigger_failed("cola")
	t.expect(fail_session.state, EXPLORING, "启动失败回到探索")
	fail_session.free()

	# 对话以结局/转场结束时终止 session。
	GameState.vars["explore_cola"] = false
	var end_panel := MockPanel.new()
	var end_session = SESSION.new()
	end_session.start(_auto_context(_cola_exit()), end_panel)
	GameState.apply_effects([["bool", "explore_cola", "set", true]])
	end_panel.dialogue_session_started.emit(20, "COLA")
	end_panel.dialogue_terminated.emit(20, "transition")
	t.expect(end_session.state, ENDED, "出口对话转场结束探索")
	end_session.free()
	end_panel.free()

	GameState.vars.erase("explore_cola")
	GameState.vars.erase("explore_gun")


func _ctx_default(t, session, exits: Array, default_link: String) -> void:
	t.expect_true(session.start(_context(exits, default_link)), "session 启动")


func _context(exits: Array, default_link: String) -> Dictionary:
	return {
		"exploration_id": 1,
		"source_dialogue_session_id": 1,
		"dialogue_path": "res://Text/Accidental home.json",
		"node_name": "test.explore",
		"prompt": "",
		"end_label": "结束探索",
		"default_link": default_link,
		"exits": exits.duplicate(true),
	}


func _auto_context(exits: Array) -> Dictionary:
	var ctx := _context(exits, "DEFAULT")
	ctx["auto_trigger"] = true
	return ctx


func _cola_exit() -> Array:
	return [{"id": "cola", "label": "可乐", "if": [["bool", "explore_cola", "==", true]], "links": "COLA"}]


func _gun_exit() -> Array:
	return [{"id": "gun", "label": "枪", "if": [["bool", "explore_gun", "==", true]], "links": "GUN"}]
