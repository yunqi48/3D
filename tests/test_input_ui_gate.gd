extends RefCounted


func run(t) -> void:
	InputManager.ui_open_gate = Callable()
	InputManager.set_ui_open(false)
	var events: Array = []
	var cb := func(open: bool) -> void: events.append(open)
	InputManager.ui_toggled.connect(cb)

	# 闸门拒绝打开
	InputManager.ui_open_gate = func() -> bool: return false
	InputManager.toggle_ui_for_test()
	t.expect_false(InputManager.ui_open(), "闸门拒绝时不打开")
	t.expect(events.size(), 0, "闸门拒绝时不发 ui_toggled")

	# 闸门允许打开
	InputManager.ui_open_gate = func() -> bool: return true
	InputManager.toggle_ui_for_test()
	t.expect_true(InputManager.ui_open(), "闸门允许时打开")
	t.expect(events, [true], "打开时发信号")

	# Tab 按住展开 / 松开收起
	InputManager.set_ui_open(false)
	var press := InputEventAction.new()
	press.action = InputManager.SHOW_CURSOR_SWITCH
	press.pressed = true
	InputManager._handle_cursor_toggle(press)
	t.expect_true(InputManager.ui_open(), "按住 Tab 展开")
	var release := InputEventAction.new()
	release.action = InputManager.SHOW_CURSOR_SWITCH
	release.pressed = false
	InputManager._handle_cursor_toggle(release)
	t.expect_false(InputManager.ui_open(), "松开 Tab 收起")

	# 拖拽保持指针可见
	InputManager.set_ui_open(false)
	InputManager.hold_cursor("skill_drag")
	t.expect_true(InputManager.cursor_should_unlock(), "拖拽按住时指针解锁")
	InputManager.release_cursor("skill_drag")
	t.expect_false(InputManager.cursor_should_unlock(), "释放后恢复")

	InputManager.ui_toggled.disconnect(cb)
	InputManager.ui_open_gate = Callable()
	InputManager.set_ui_open(false)
