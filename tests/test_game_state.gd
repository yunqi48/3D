extends RefCounted

func run(t) -> void:
	var changes: Array = []
	var handler := func(name: String, old_value, new_value) -> void:
		changes.append([name, old_value, new_value])
	GameState.state_changed.connect(handler)
	GameState.vars.erase("signal_probe")
	GameState.apply_effects([["flag", "signal_probe", "set", true]])
	t.expect(changes.size(), 1, "状态变化发出信号")
	t.expect(changes[0][0], "signal_probe", "信号变量名")
	t.expect(changes[0][1], null, "旧值")
	t.expect(changes[0][2], true, "新值")
	GameState.apply_effects([["flag", "signal_probe", "set", true]])
	t.expect(changes.size(), 1, "值不变不重复发信号")
	GameState.state_changed.disconnect(handler)
	GameState.vars.erase("signal_probe")
