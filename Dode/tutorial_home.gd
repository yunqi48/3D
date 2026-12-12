extends Control

## 2D 静态房间教程。热点行为由 Text/tutorial_home_interactions.json 的交互图驱动；
## 这里只负责：UI、主动检定面板、显示文本、播放对话、场景过渡。

const DICE := preload("res://Sctipt/CoC/CoCDice.gd")
const RULES := preload("res://Sctipt/CoC/CoCRules.gd")
const RunnerScript = preload("res://Sctipt/SceneInteraction/InteractionRunner.gd")
const HOTSPOT_SCRIPT := preload("res://Dode/tutorial_hotspot.gd")
const SKILL_SCRIPT := preload("res://Dode/tutorial_skill_button.gd")
const DIRECTOR := preload("res://Sctipt/SceneDirector.gd")
const EXPLORATION_SESSION := preload("res://Sctipt/RoomExploration/RoomExplorationSession.gd")
const SCENE_ID := "accidental_home"
## 主动检定成功文本的停留时间，确保玩家能读到“找到可乐”等结果再续接对话。
const SKILL_TEXT_HOLD := 1.2

## 房间触发/可见性变化，供探索 session 重新评估出口。
signal exploration_state_changed

const BASE_SKILLS := {"侦查": 25, "聆听": 20}

@export_file("*.json") var interaction_path := "res://Text/tutorial_home_interactions.json"

var _data: Dictionary = {}
var _runner
var _room: Control
var _objective: Label
var _desc_panel: PanelContainer
var _desc_title: Label
var _desc_text: RichTextLabel
var _tip_panel: PanelContainer
var _tip_label: Label
var _tip_timer: Timer
var _skill_panel: PanelContainer
var _result_popup
var _fade: ColorRect
var _transition: Label
var _panel
var _hotspots: Dictionary = {}
var _skill_buttons: Dictionary = {}
var _tip_queue: Array[String] = []

var _interaction_signature := ""
var _locked := false
var _transitioning := false
var _graph_running := false
var _spot_unlocked := false
var _listen_unlocked := false
var _seen: Dictionary = {}
## 主动检定成功后要执行的热点动作：hotspot_id -> actions。
## 如果玩家还没点击过该热点，先缓存，等首次点击、显示描述后再执行。
var _pending_skill_actions: Dictionary = {}
## 房间探索会话（事件驱动，无“结束探索”UI）。
var _exploration_session = null
## 探索代次：开始/结束时递增，用于丢弃过期的 await 回调。
var _exploration_generation := 0
## 统一锁源：source -> true。_locked 由它和探索 session 状态计算得出。
var _lock_sources: Dictionary = {}
## 通过 unlock_hotspot 动作解锁的热点 ID。
var _unlocked_hotspots: Dictionary = {}
var _active_hotspot := ""
var _active_label := ""
var _pending_skill := ""
var _pending_success := false
var _pending_graph_check := false
var _pending_check_runner = null
var _last_found_keys := false
var _last_heard_message := false
## 当前对话会话 ID；所有对话回调按它过滤旧会话。
var _current_dialogue_sid := 0
## 当前对话会话对应的回调；只在 session_id 匹配时执行。
var _after_dialogue: Callable
var _after_dialogue_cancel: Callable
var _after_dialogue_sid := 0
## start_dialogue 之前暂存，等 dialogue_session_started 到达后绑定会话 ID。
var _pending_dialogue_after: Callable
var _pending_dialogue_cancel: Callable


func _ready() -> void:
	var input_manager := get_node_or_null("/root/InputManager")
	if input_manager != null:
		input_manager.set_process(false)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	if not _bind_nodes():
		return
	_connect_hotspots()
	_connect_skill_buttons()
	if _panel.has_signal("dialogue_finished_session"):
		_panel.dialogue_finished_session.connect(_on_dialogue_finished_session)
	else:
		_panel.dialogue_finished.connect(_on_dialogue_finished)
	if _panel.has_signal("dialogue_session_started"):
		_panel.dialogue_session_started.connect(_on_dialogue_session_started)
	if _panel.has_signal("dialogue_terminated"):
		_panel.dialogue_terminated.connect(_on_dialogue_terminated)
	_panel.dialogue_paused.connect(_on_dialogue_paused)
	_panel.dialogue_wait_ready.connect(_on_dialogue_wait_ready)
	_panel.dialogue_resumed.connect(_on_dialogue_resumed)
	if _panel.has_signal("exploration_requested"):
		_panel.exploration_requested.connect(_on_exploration_requested)
	_result_popup.dismissed.connect(_on_result_dismissed)
	_tip_timer.timeout.connect(_on_tip_timeout)
	# 用 Text/States 里的默认值补齐剧情变量，否则 “flag == false” 这类条件永远不成立。
	GameState.apply_state_defaults(SCENE_ID)
	if not _load_interactions():
		return
	_apply_interactions()
	_show_default()
	_tip(_tip_cfg("initial"))

	# 从主场景按场景流切换过来时，播放入口对话。
	var pending := DIRECTOR.consume_pending()
	if str(pending.get("scene_id", "")) == SCENE_ID and not str(pending.get("entry", "")).is_empty():
		_play_dialogue(str(pending["entry"]), Callable())


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("show_cursor_switch"):
		if _locked or _transitioning:
			return
		_skill_panel.visible = not _skill_panel.visible
		get_viewport().set_input_as_handled()


func _bind_nodes() -> bool:
	_room = get_node_or_null("Room")
	_objective = get_node_or_null("Room/Objective")
	_desc_panel = get_node_or_null("DescPanel")
	_desc_title = get_node_or_null("DescPanel/Margin/VBox/DescTitle")
	_desc_text = get_node_or_null("DescPanel/Margin/VBox/DescText")
	_tip_panel = get_node_or_null("TipPanel")
	_tip_label = get_node_or_null("TipPanel/Margin/TipLabel")
	_tip_timer = get_node_or_null("TipTimer")
	_skill_panel = get_node_or_null("SkillPanel")
	_fade = get_node_or_null("Fade")
	_transition = get_node_or_null("Transition")
	_panel = get_node_or_null("DialoguePanel")
	_result_popup = get_node_or_null("ResultPopup")
	var missing: Array[String] = []
	for pair in [
		[_room, "Room"], [_objective, "Room/Objective"],
		[_desc_panel, "DescPanel"], [_desc_title, "DescPanel/.../DescTitle"],
		[_desc_text, "DescPanel/.../DescText"], [_tip_panel, "TipPanel"],
		[_tip_label, "TipPanel/.../TipLabel"], [_tip_timer, "TipTimer"],
		[_skill_panel, "SkillPanel"], [_fade, "Fade"], [_transition, "Transition"],
		[_panel, "DialoguePanel"], [_result_popup, "ResultPopup"],
	]:
		if pair[0] == null:
			missing.append(str(pair[1]))
	if not missing.is_empty():
		push_error("tutorial_home 缺少节点: " + ", ".join(missing))
		return false
	return true


func _connect_hotspots() -> void:
	for child in _room.get_children():
		if not (child is Button) or child.get_script() != HOTSPOT_SCRIPT:
			continue
		var id := str(child.get("interaction_id"))
		if id.is_empty():
			id = str(child.name)
		_hotspots[id] = child
		child.pressed.connect(_on_hotspot.bind(id))


func _connect_skill_buttons() -> void:
	for child in _skill_panel.find_children("*", "Button", true, false):
		if child.get_script() != SKILL_SCRIPT:
			continue
		var id := str(child.get("skill_id"))
		_skill_buttons[id] = child
		child.pressed.connect(_on_skill_pressed.bind(id))
		child.text = "%s    %d%%" % [id, _skill_value(id)]


# ---------- 数据 ----------

func _load_interactions() -> bool:
	var raw = JsonHelper.read_json_file(interaction_path)
	if not (raw is Dictionary):
		push_error("交互图读取失败: " + interaction_path)
		return false
	_data = raw
	_interaction_signature = FileAccess.get_md5(interaction_path)
	return true


## 编辑器里保存交互文件后，点击热点时按文件内容热重载，避免游戏显示旧文本。
func _reload_interactions_if_changed() -> void:
	if FileAccess.get_md5(interaction_path) == _interaction_signature:
		return
	if not _load_interactions():
		return
	_apply_interactions()
	# 保留本次游戏里已经完成的主动检定，避免热重载把已解锁热点重新隐藏。
	if _spot_unlocked:
		_reveal_for_skill("侦查")
	if _listen_unlocked:
		_reveal_for_skill("聆听")
	_refresh_objective(
		bool(GameState.vars.get("home_found_keys", false)),
		bool(GameState.vars.get("home_heard_message", false)))


func _apply_interactions() -> void:
	_objective.text = "目标：" + _obj("initial")
	var hotspots: Dictionary = _data.get("hotspots", {})
	for id in _hotspots:
		var button: Button = _hotspots[id]
		var info: Dictionary = hotspots.get(id, {})
		var label := str(info.get("label", button.text))
		if not label.is_empty():
			button.text = label
		var desc := str(info.get("description", ""))
		button.tooltip_text = desc
		button.visible = not bool(info.get("initially_hidden", false))
	for skill_id in _skill_buttons:
		var skill_button: Button = _skill_buttons[skill_id]
		skill_button.text = "%s    %d%%" % [skill_id, _skill_value(skill_id)]
	_notify_exploration_state_changed()


func _hs(id: String) -> Dictionary:
	return _data.get("hotspots", {}).get(id, {})


func _meta(key: String) -> Dictionary:
	var meta: Dictionary = _data.get("meta", {})
	var value = meta.get(key, {})
	return value if value is Dictionary else {}


func _obj(key: String) -> String:
	return str(_meta("objectives").get(key, ""))


func _tip_cfg(key: String) -> String:
	return str(_meta("tips").get(key, ""))


func _home_dialogue_path() -> String:
	return str(_data.get("meta", {}).get("home_dialogue_path", "res://Text/Accidental home.json"))


func _check_bonus() -> int:
	return int(_data.get("meta", {}).get("check_bonus", 1))


func _door_transition_text() -> String:
	return str(_data.get("meta", {}).get("door_transition_text", ""))


# ---------- UI ----------

func _show_default() -> void:
	_show_observation("客厅", "你站在客厅中央。雨还没下，空气闷得发沉。")


## 物件观察文本改到对话框里显示；DescPanel 保留但默认隐藏，方便随时改回来。
func _show_observation(title: String, text: String) -> void:
	if text.strip_edges().is_empty():
		return
	_desc_panel.visible = false
	_panel.show_narration(title, text)


func _describe(title: String, text: String) -> void:
	_desc_title.text = title
	_desc_text.text = text
	_desc_panel.visible = true


func _set_objective(text: String) -> void:
	_objective.text = "目标：" + text


func _tip(text: String) -> void:
	if text.is_empty():
		return
	if _tip_timer.time_left > 0.01:
		_tip_queue.append(text)
		return
	_tip_label.text = text
	_tip_panel.show()
	_tip_timer.start()


func _on_tip_timeout() -> void:
	if _tip_queue.is_empty():
		_tip_panel.hide()
		return
	_tip_label.text = str(_tip_queue.pop_front())
	_tip_timer.start()


# ---------- 主动检定 ----------

func _skill_value(skill_name: String) -> int:
	var sheet = CharacterDB.active_sheet()
	if sheet != null:
		return int(sheet.skill_value(skill_name))
	return int(BASE_SKILLS.get(skill_name, 0))


func _on_skill_pressed(skill_name: String) -> void:
	if _locked or _transitioning:
		return
	if _is_skill_unlocked(skill_name):
		_tip("你已经用%s检查过房间了。" % skill_name)
		return
	_skill_panel.hide()
	_set_lock("check", true)
	_pending_skill = skill_name
	_pending_graph_check = false
	_roll_and_show(skill_name, "regular")


func _roll_and_show(skill_name: String, difficulty: String) -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var dice: Dictionary = DICE.d100(rng, _check_bonus(), 0)
	var result: Dictionary = RULES.level_for(int(dice["value"]), _skill_value(skill_name), difficulty)
	result["skill"] = skill_name
	result["roll"] = int(dice["value"])
	result["difficulty"] = difficulty
	_pending_success = bool(result["success"])
	_result_popup.show_result(result)


func _on_result_dismissed() -> void:
	var success := _pending_success
	_pending_success = false
	_set_lock("check", false)
	if _transitioning:
		_pending_graph_check = false
		_pending_check_runner = null
		_pending_skill = ""
		return
	if _pending_graph_check:
		_pending_graph_check = false
		var runner = _pending_check_runner
		_pending_check_runner = null
		if runner != null:
			runner.resume_check(success)
		return
	var skill_name := _pending_skill
	_pending_skill = ""
	if not success:
		_tip("没有发现明显的东西。可以再试一次。")
		return
	_unlock_skill(skill_name)


func _unlock_skill(skill_name: String) -> void:
	if skill_name == "侦查" and not _spot_unlocked:
		_spot_unlocked = true
		GameState.apply_effects([["bool", "home_investigated_spot", "set", true]])
		_reveal_for_skill(skill_name)
		_mark_skill_used(skill_name)
		_tip(_tip_cfg("spot_success"))
	elif skill_name == "聆听" and not _listen_unlocked:
		_listen_unlocked = true
		GameState.apply_effects([["bool", "home_investigated_listen", "set", true]])
		_reveal_for_skill(skill_name)
		_mark_skill_used(skill_name)
		_tip(_tip_cfg("listen_success"))
	_apply_skill_success_actions(skill_name)
	_notify_exploration_state_changed()


## 主动检定成功：执行热点里配置的 skill_success_actions。
## 如果热点还没被点击过，先缓存，等玩家首次点击、显示描述后再执行。
func _apply_skill_success_actions(skill_name: String) -> void:
	for id in _hotspots.keys():
		var hotspot_id := str(id)
		var info := _hs(hotspot_id)
		if str(info.get("requires_skill", "")) != skill_name:
			continue
		var actions = info.get("skill_success_actions", [])
		if not (actions is Array) or actions.is_empty():
			continue
		if _seen.get(hotspot_id, false):
			_run_hotspot_actions(hotspot_id, actions)
		else:
			_pending_skill_actions[hotspot_id] = actions.duplicate(true)


## 执行热点动作数组（主动检定成功、缓存后补执行）。
func _run_hotspot_actions(hotspot_id: String, actions: Array) -> void:
	var gen := _exploration_generation
	for action in actions:
		if not (action is Dictionary):
			continue
		var type := str(action.get("type", ""))
		Debug.narrative("hotspot", "skill success action %s %s" % [type, JSON.stringify(action)])
		match type:
			"show_text":
				var text := str(action.get("text", ""))
				if not text.is_empty():
					_show_observation(_hotspot_label(hotspot_id), text)
					# 真实游戏里停留一小段时间，让“找到可乐”先于后续对话被看到。
					# 测试里 home 不在场景树中，直接同步执行，避免测试需要等待。
					if is_inside_tree():
						_set_lock("skill_text", true)
						await get_tree().create_timer(SKILL_TEXT_HOLD).timeout
						_set_lock("skill_text", false)
						if gen != _exploration_generation or _transitioning:
							return
			"set_flag":
				var var_name := str(action.get("name", "")).strip_edges()
				if var_name.is_empty():
					Debug.narrative("hotspot", "skill success set_flag 变量名为空，已跳过")
					push_warning("[tutorial_home] skill_success_actions 的 set_flag 变量名为空，已跳过")
				else:
					GameState.apply_effects([[
						str(action.get("kind", "bool")),
						var_name,
						str(action.get("op", "set")),
						action.get("value", true),
					]])
			"unlock_hotspot":
				_unlock_hotspot(str(action.get("hotspot", action.get("id", ""))))
			"play_dialogue":
				_play_dialogue(str(action.get("entry", "")), Callable(), Callable())
				return
			"change_transition":
				_run_transition(str(action.get("transition_id", "")))
				return
			"leave_scene":
				_run_transition("leave_home")
				return
			_:
				push_warning("[tutorial_home] skill_success_actions 不支持的动作: " + type)


func _reveal_for_skill(skill_name: String) -> void:
	for id in _hotspots:
		var info := _hs(id)
		if str(info.get("requires_skill", "")) != skill_name:
			continue
		var button: Button = _hotspots[id]
		if bool(info.get("initially_hidden", false)):
			button.visible = true
		var new_text := str(info.get("unlocked_text", ""))
		if not new_text.is_empty():
			button.text = new_text


func _mark_skill_used(skill_name: String) -> void:
	var button: Button = _skill_buttons.get(skill_name, null)
	if button == null:
		return
	button.text = "✓ %s    %d%%" % [skill_name, _skill_value(skill_name)]
	button.disabled = true


func _is_skill_unlocked(skill_name: String) -> bool:
	if skill_name == "侦查":
		return _spot_unlocked
	if skill_name == "聆听":
		return _listen_unlocked
	return false


# ---------- 热点 → 交互图 ----------

## 每次点击热点创建一个独立 runner：对话暂停时旧 runner 可以继续等待，
## 同时允许玩家用新 runner 与场景互动。
func _make_runner():
	var runner = RunnerScript.new()
	add_child(runner)
	runner.show_text.connect(_on_runner_text)
	runner.play_dialogue.connect(_on_runner_dialogue.bind(runner))
	if runner.has_signal("play_dialogue_file"):
		runner.play_dialogue_file.connect(_on_runner_dialogue_file.bind(runner))
	runner.skill_check.connect(_on_runner_check.bind(runner))
	runner.unlock_hotspot.connect(_unlock_hotspot)
	runner.change_transition.connect(_on_runner_change_transition.bind(runner))
	runner.leave_scene.connect(_on_runner_leave)
	runner.finished.connect(_on_runner_finished.bind(runner))
	return runner


func _on_hotspot(id: String) -> void:
	if _locked or _transitioning:
		return
	if _skill_panel.visible:
		_skill_panel.hide()
	var button: Button = _hotspots.get(id, null)
	if button == null:
		return
	_reload_interactions_if_changed()
	button = _hotspots.get(id, null)
	if button == null:
		return
	_active_hotspot = id
	_active_label = button.text
	_seen[id] = true
	Debug.narrative("hotspot", "click %s (%s)" % [id, button.text])
	_last_found_keys = bool(GameState.vars.get("home_found_keys", false))
	_last_heard_message = bool(GameState.vars.get("home_heard_message", false))
	_set_lock("runner", true)
	_graph_running = true
	var runner = _make_runner()
	_runner = runner
	var sheet = CharacterDB.active_sheet()
	runner.setup(_data, {
		"vars": GameState.vars,
		"sheet": sheet,
		"unlocked": {"spot": _spot_unlocked, "listen": _listen_unlocked},
	})
	var started: bool = runner.run(id)
	# 主动检定成功时如果热点还没被看过，成功动作会在首次点击、显示描述后补执行。
	if _pending_skill_actions.has(id):
		var pending: Array = _pending_skill_actions[id]
		_pending_skill_actions.erase(id)
		_run_hotspot_actions(id, pending)
	if not started:
		if runner == _runner:
			_runner = null
		_graph_running = false
		_set_lock("runner", false)
		runner.queue_free()


func _on_runner_text(text: String) -> void:
	_show_observation(_active_label, text)


func _on_runner_dialogue(entry: String, runner) -> void:
	Debug.narrative("interaction", "play_dialogue %s（热点 %s）" % [entry, _active_hotspot])
	# runner 在等待对话期间不锁门；等待节点暂停时场景应可操作。
	_set_lock("runner", false)
	_play_dialogue(
		entry,
		func() -> void:
			_set_lock("runner", true)
			runner.resume_dialogue(),
		func() -> void: runner.cancel())


func _on_runner_dialogue_file(path: String, entry: String, runner) -> void:
	Debug.narrative("interaction", "play_dialogue_file %s:%s（热点 %s）" % [path, entry, _active_hotspot])
	_set_lock("runner", false)
	_play_dialogue(
		entry,
		func() -> void:
			_set_lock("runner", true)
			runner.resume_dialogue(),
		func() -> void: runner.cancel(),
		path)


func _on_runner_check(skill_name: String, difficulty: String, runner) -> void:
	Debug.narrative("interaction", "skill_check %s/%s（热点 %s）" % [skill_name, difficulty, _active_hotspot])
	_set_lock("check", true)
	_pending_graph_check = true
	_pending_skill = ""
	_pending_check_runner = runner
	_roll_and_show(skill_name, difficulty)


func _hotspot_label(hotspot_id: String) -> String:
	var button = _hotspots.get(hotspot_id, null)
	if button is Button:
		return button.text
	return str(_hs(hotspot_id).get("label", hotspot_id))


func _unlock_hotspot(hotspot_id: String) -> void:
	var info := _hs(hotspot_id)
	var button: Button = _hotspots.get(hotspot_id, null)
	if button == null:
		return
	button.visible = true
	_unlocked_hotspots[hotspot_id] = true
	var new_text := str(info.get("unlocked_text", ""))
	if not new_text.is_empty():
		button.text = new_text
	_notify_exploration_state_changed()


func _on_runner_change_transition(transition_id: String, runner) -> void:
	Debug.narrative("interaction", "change_transition %s（热点 %s）" % [transition_id, _active_hotspot])
	if runner != _runner:
		runner.queue_free()
		return
	_run_transition(transition_id)


## 兼容旧数据：leave_scene 视为离开家的转场。
func _on_runner_leave() -> void:
	_run_transition("leave_home")


func _on_runner_finished(runner) -> void:
	if runner != _runner:
		runner.queue_free()
		return
	_runner = null
	_graph_running = false
	_set_lock("runner", false)
	if not _transitioning:
		var found := bool(GameState.vars.get("home_found_keys", false))
		var heard := bool(GameState.vars.get("home_heard_message", false))
		if found != _last_found_keys and found:
			_tip("已获得：车钥匙。")
		if heard != _last_heard_message and heard:
			_tip("留言已听完。")
		_refresh_objective(found, heard)
	runner.queue_free()


## 只有对话正在播放时才锁住场景；等待外部状态或无对话时都允许操作。
func _scene_can_interact() -> bool:
	return _panel == null or not _panel.is_active()


# ---------- 房间探索会话 ----------

func _set_lock(source: String, locked: bool) -> void:
	if locked:
		_lock_sources[source] = true
	else:
		_lock_sources.erase(source)
	_update_locked()


func _has_lock(source: String) -> bool:
	return bool(_lock_sources.get(source, false))


## _locked 只由锁源和探索 session 状态计算，避免多个回调互相覆盖。
func _update_locked() -> void:
	var was_locked := _locked
	var session_locked := false
	if _exploration_session != null:
		session_locked = bool(_exploration_session.is_input_blocked())
	_locked = not _lock_sources.is_empty() or session_locked
	# 解锁瞬间通知探索会话：锁定期间（检定/交互动作）设置的变量，解锁后立即补触发。
	if was_locked and not _locked and _exploration_session != null:
		_notify_exploration_state_changed()


func _on_exploration_requested(context: Dictionary) -> void:
	if _exploration_session != null:
		_exploration_session.force_end("superseded")
		_free_exploration_session()
	_exploration_generation += 1
	var gen := _exploration_generation
	var session = EXPLORATION_SESSION.new()
	add_child(session)
	_exploration_session = session
	session.exit_triggered.connect(_on_exploration_exit_triggered.bind(gen))
	session.resolved.connect(_on_exploration_resolved.bind(gen))
	session.ended.connect(_on_exploration_ended.bind(gen))
	session.exits_changed.connect(_on_exploration_exits_changed.bind(gen))
	session.dialogue_suspended.connect(_on_exploration_dialogue_suspended.bind(gen))
	session.dialogue_resumed.connect(_on_exploration_dialogue_resumed.bind(gen))
	session.config_error.connect(_on_exploration_config_error.bind(gen))
	if not exploration_state_changed.is_connected(session.notify_room_state_changed):
		exploration_state_changed.connect(session.notify_room_state_changed)
	var unlocked_provider := func() -> Dictionary:
		return exploration_unlocked_state()
	var can_end_provider := func() -> bool:
		return not _locked
	if not session.start(context, _panel, unlocked_provider, can_end_provider):
		_free_exploration_session()
		_update_locked()
		return
	var prompt := str(context.get("prompt", "")).strip_edges()
	if not prompt.is_empty():
		_tip(prompt)
	_update_locked()


func _free_exploration_session() -> void:
	if _exploration_session == null:
		return
	_exploration_generation += 1
	if exploration_state_changed.is_connected(_exploration_session.notify_room_state_changed):
		exploration_state_changed.disconnect(_exploration_session.notify_room_state_changed)
	var session = _exploration_session
	_exploration_session = null
	session.queue_free()


## 自动探索命中出口：立即用该出口的 links 播放对话，结束后由 session 回到 EXPLORING。
func _on_exploration_exit_triggered(_session_id: int, exit_id: String, target_link: String, gen: int) -> void:
	if gen != _exploration_generation or _exploration_session == null:
		return
	var session = _exploration_session
	Debug.narrative("explore", "exit triggered exit=%s link=%s" % [exit_id, target_link])
	if target_link.strip_edges().is_empty():
		_tip("探索出口没有目标剧情：" + exit_id)
		session.trigger_failed(exit_id)
		return
	var path := str(session.context.get("dialogue_path", ""))
	_play_dialogue(
		target_link,
		Callable(),
		func() -> void: session.trigger_failed(exit_id),
		path)


## 兼容旧的主动结算 API；自动探索路径不会调用。
func _on_exploration_resolved(session_id: int, exit_id: String, target_link: String, reason: String, gen: int) -> void:
	if gen != _exploration_generation or _exploration_session == null:
		return
	var context: Dictionary = _exploration_session.context.duplicate(true)
	Debug.narrative("explore", "resolved id=%d exit=%s link=%s reason=%s" % [
		session_id, exit_id, target_link, reason])
	_free_exploration_session()
	_update_locked()
	if not _panel.start_exploration_outcome(context, target_link):
		_tip("探索目标启动失败：" + target_link)


func _on_exploration_ended(_session_id: int, reason: String, gen: int) -> void:
	if gen != _exploration_generation:
		return
	# resolved 已经在 _on_exploration_resolved 里释放；这里只处理强制结束。
	if _exploration_session != null:
		Debug.narrative("explore", "ended reason=%s" % reason)
		_free_exploration_session()
	_update_locked()


func _on_exploration_exits_changed(_session_id: int, exits: Array, gen: int) -> void:
	if gen != _exploration_generation or _exploration_session == null:
		return
	Debug.narrative("explore", "exits changed count=%d" % exits.size())


func _on_exploration_dialogue_suspended(_session_id: int, _dialogue_session_id: int, gen: int) -> void:
	if gen != _exploration_generation:
		return
	_update_locked()


func _on_exploration_dialogue_resumed(_session_id: int, gen: int) -> void:
	if gen != _exploration_generation or _exploration_session == null:
		return
	_update_locked()


func _on_exploration_config_error(_session_id: int, message: String, gen: int) -> void:
	if gen != _exploration_generation:
		return
	push_warning("[RoomExploration] " + message)
	_tip(message)


func exploration_unlocked_state() -> Dictionary:
	var state := {"spot": _spot_unlocked, "listen": _listen_unlocked}
	for id in _hotspots:
		var button: Button = _hotspots[id]
		state[str(id)] = button != null and button.visible
	for id in _unlocked_hotspots:
		state[str(id)] = true
	return state


func _notify_exploration_state_changed() -> void:
	exploration_state_changed.emit()


func _refresh_objective(found: bool, heard: bool) -> void:
	if found:
		_set_objective(_obj("after_keys"))
	elif heard:
		_set_objective(_obj("after_message"))
	else:
		_set_objective(_obj("initial"))


# ---------- 对话 ----------

## 播放一段对话。after 只在“自然结束”时执行；on_cancel 在结局/转场/中断/启动失败时执行。
## dialogue_path 留空时使用房间默认对话文件；传入路径可播放独立 JSON。
func _play_dialogue(entry: String, after: Callable, on_cancel: Callable = Callable(), dialogue_path := "") -> void:
	if entry.is_empty():
		if after.is_valid():
			after.call()
		return
	_set_lock("dialogue", true)
	_desc_panel.visible = false
	_tip_panel.visible = false
	_skill_panel.visible = false
	_panel.visible = true
	_pending_dialogue_after = Callable()
	_pending_dialogue_cancel = Callable()

	# 先校验入口，再替换对话数据/终止旧会话：入口不存在时保留当前对话。
	var target_path := dialogue_path.strip_edges()
	if target_path.is_empty():
		target_path = _home_dialogue_path()
	if _panel.has_method("has_dialogue_entry"):
		var raw = JsonHelper.read_json_file(target_path)
		if not (raw is Array) or not _dialogue_array_has_entry(raw, entry):
			_fail_dialogue_start(entry, after, on_cancel)
			return
	if not bool(_panel.load_dialogue_file(target_path)):
		_fail_dialogue_start(entry, after, on_cancel)
		return
	if _panel.has_method("has_dialogue_entry") and not bool(_panel.has_dialogue_entry(entry)):
		_fail_dialogue_start(entry, after, on_cancel)
		return

	# 新对话启动前，显式中断旧会话；旧回调会在 _on_dialogue_terminated 里失效。
	if _panel.has_method("terminate_dialogue"):
		_panel.terminate_dialogue("interrupted")
	# 中断完成后再登记新会话回调，避免旧会话的终止事件误用新回调。
	_pending_dialogue_after = after
	_pending_dialogue_cancel = on_cancel
	if not _panel.start_dialogue(entry):
		_pending_dialogue_after = Callable()
		_pending_dialogue_cancel = Callable()
		_fail_dialogue_start(entry, after, on_cancel)


func _fail_dialogue_start(entry: String, after: Callable, on_cancel: Callable) -> void:
	_tip("对话加载失败：" + entry)
	if on_cancel.is_valid():
		on_cancel.call()
	elif after.is_valid():
		after.call()
	elif _panel != null and _scene_can_interact():
		_panel.visible = false
		_desc_panel.visible = true
		_set_lock("dialogue", false)


func _dialogue_array_has_entry(data: Array, entry: String) -> bool:
	for item in data:
		if item is Dictionary and str(item.get("DialogueName", "")) == entry:
			return true
	return false


## 新会话建立：把 pending 回调绑定到会话 ID，保证空文本同步结束时回调已就绪。
func _on_dialogue_session_started(session_id: int, _entry: String) -> void:
	_current_dialogue_sid = session_id
	_set_lock("dialogue", true)
	if _pending_dialogue_after.is_valid() or _pending_dialogue_cancel.is_valid():
		_after_dialogue_sid = session_id
		_after_dialogue = _pending_dialogue_after
		_after_dialogue_cancel = _pending_dialogue_cancel
	else:
		# 不是由 _play_dialogue 发起的会话（例如转场）：清掉可能残留的旧回调。
		_after_dialogue = Callable()
		_after_dialogue_cancel = Callable()
		_after_dialogue_sid = 0
	_pending_dialogue_after = Callable()
	_pending_dialogue_cancel = Callable()


## 只有同一会话的终止事件才执行回调；自然结束续接，其余取消。
## 锁更新对所有会话生效；旧会话回调只对匹配 session_id 生效。
func _on_dialogue_terminated(session_id: int, reason: String) -> void:
	# 只处理当前/最近一个会话，旧会话的迟到终止不能影响新会话。
	if _current_dialogue_sid != 0 and session_id != _current_dialogue_sid:
		return
	_current_dialogue_sid = 0
	_set_lock("dialogue", false)
	if reason == "ending":
		# 结局保留横幅，场景保持锁定。
		_set_lock("ending", true)
	if session_id != _after_dialogue_sid:
		_update_locked()
		return
	var after := _after_dialogue
	var cancel := _after_dialogue_cancel
	_after_dialogue = Callable()
	_after_dialogue_cancel = Callable()
	_after_dialogue_sid = 0
	if reason == "natural":
		if after.is_valid():
			after.call()
		_update_locked()
		return
	if cancel.is_valid():
		cancel.call()
	if reason == "start_failed":
		_set_lock("dialogue", false)
	_update_locked()


func _on_dialogue_paused(entry: String) -> void:
	# 对话等待外部状态变化时，释放场景操作
	Debug.narrative("hotspot", "dialogue paused %s -> 解锁场景操作" % entry)
	_set_lock("dialogue", false)


func _on_dialogue_wait_ready(entry: String) -> void:
	# 多分支等待在条件满足后会立即自动进入对应分支，这里只保持场景锁定。
	Debug.narrative("hotspot", "dialogue wait_ready %s -> 保持锁定" % entry)
	_set_lock("dialogue", true)


func _on_dialogue_resumed(entry: String) -> void:
	Debug.narrative("hotspot", "dialogue resumed %s -> 锁定场景" % entry)
	_set_lock("dialogue", true)


func _on_dialogue_finished_session(_session_id: int, _entry: String) -> void:
	_panel.visible = false
	_desc_panel.visible = false
	_update_locked()


func _on_dialogue_finished(_entry: String) -> void:
	_panel.visible = false
	_desc_panel.visible = false
	_update_locked()


# ---------- 过渡 ----------

## 场景表现：淡出 → 过渡文字 → 真正切章节（TransitionController）→ 淡入。
func _run_transition(transition_id: String) -> void:
	if _transitioning:
		return
	var exp_session = _exploration_session
	_transitioning = true
	_set_lock("transition", true)
	GameState.apply_effects([["bool", "home_tutorial_done", "set", true]])
	_fade.visible = true
	var fade_in := create_tween()
	fade_in.tween_property(_fade, "modulate:a", 1.0, 0.8)
	await fade_in.finished

	_transition.text = _transition_text(transition_id)
	_transition.visible = true
	await get_tree().create_timer(2.2).timeout

	_room.visible = false
	_desc_panel.visible = false
	_tip_panel.visible = false
	_skill_panel.visible = false
	_panel.visible = true
	if not _apply_transition(transition_id):
		_restore_after_transition_failure()
		return

	# 章节切换成功：只销毁开始时的那一个探索会话，避免误伤新 session。
	if exp_session != null and exp_session == _exploration_session:
		exp_session.force_end("chapter_transition")

	var fade_out := create_tween()
	fade_out.tween_property(_fade, "modulate:a", 0.0, 0.8)
	await fade_out.finished
	_fade.visible = false
	_transition.visible = false
	_transitioning = false
	_set_lock("transition", false)


## 转场失败：恢复房间，保留 session 和出口集合。
func _restore_after_transition_failure() -> void:
	_transitioning = false
	_set_lock("transition", false)
	_fade.visible = false
	_fade.modulate.a = 0.0
	_transition.visible = false
	_room.visible = true
	_panel.visible = false
	_desc_panel.visible = true
	_skill_panel.visible = false
	_tip(_transition.text)


## 真正的章节切换：目标文件/入口由 Scenes.json 的转场决定。
func _apply_transition(transition_id: String) -> bool:
	var result: Dictionary = TransitionController.request(transition_id, _panel)
	if bool(result.get("ok", false)):
		return true
	_transition.text = "剧情文件加载失败：" + str(result.get("error", ""))
	return false


func _exit_tree() -> void:
	var session = _exploration_session
	_exploration_session = null
	if session != null:
		session.force_end("scene_exit")


func _transition_text(transition_id: String) -> String:
	var text := str(TransitionController.get_transition(transition_id).get("transition_text", "")).strip_edges()
	if not text.is_empty():
		return text
	return _door_transition_text()
