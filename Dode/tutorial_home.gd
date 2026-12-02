extends Control

## 2D 静态房间教程。热点行为由 Text/tutorial_home_interactions.json 的交互图驱动；
## 这里只负责：UI、主动检定面板、显示文本、播放对话、场景过渡。

const DICE := preload("res://Sctipt/CoC/CoCDice.gd")
const RULES := preload("res://Sctipt/CoC/CoCRules.gd")
const RunnerScript = preload("res://Sctipt/SceneInteraction/InteractionRunner.gd")
const HOTSPOT_SCRIPT := preload("res://Dode/tutorial_hotspot.gd")
const SKILL_SCRIPT := preload("res://Dode/tutorial_skill_button.gd")
const DIRECTOR := preload("res://Sctipt/SceneDirector.gd")
const SCENE_ID := "accidental_home"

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
var _active_hotspot := ""
var _active_label := ""
var _pending_skill := ""
var _pending_success := false
var _pending_graph_check := false
var _pending_check_runner = null
var _last_found_keys := false
var _last_heard_message := false
var _after_dialogue: Callable


func _ready() -> void:
	var input_manager := get_node_or_null("/root/InputManager")
	if input_manager != null:
		input_manager.set_process(false)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	if not _bind_nodes():
		return
	_connect_hotspots()
	_connect_skill_buttons()
	_panel.dialogue_finished.connect(_on_dialogue_finished)
	_panel.dialogue_paused.connect(_on_dialogue_paused)
	_panel.dialogue_wait_ready.connect(_on_dialogue_wait_ready)
	_panel.dialogue_resumed.connect(_on_dialogue_resumed)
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
	_locked = true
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
	if _pending_graph_check:
		_pending_graph_check = false
		var runner = _pending_check_runner
		_pending_check_runner = null
		if runner != null:
			runner.resume_check(success)
		return
	var skill_name := _pending_skill
	_pending_skill = ""
	_locked = false
	if not success:
		_tip("没有发现明显的东西。可以再试一次。")
		return
	_unlock_skill(skill_name)


func _unlock_skill(skill_name: String) -> void:
	if skill_name == "侦查" and not _spot_unlocked:
		_spot_unlocked = true
		GameState.apply_effects([["flag", "home_investigated_spot", "set", true]])
		_reveal_for_skill(skill_name)
		_mark_skill_used(skill_name)
		_tip(_tip_cfg("spot_success"))
	elif skill_name == "聆听" and not _listen_unlocked:
		_listen_unlocked = true
		GameState.apply_effects([["flag", "home_investigated_listen", "set", true]])
		_reveal_for_skill(skill_name)
		_mark_skill_used(skill_name)
		_tip(_tip_cfg("listen_success"))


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
	_last_found_keys = bool(GameState.vars.get("home_found_keys", false))
	_last_heard_message = bool(GameState.vars.get("home_heard_message", false))
	_locked = true
	_graph_running = true
	var runner = _make_runner()
	_runner = runner
	var sheet = CharacterDB.active_sheet()
	runner.setup(_data, {
		"vars": GameState.vars,
		"sheet": sheet,
		"unlocked": {"spot": _spot_unlocked, "listen": _listen_unlocked},
	})
	if not runner.run(id):
		if runner == _runner:
			_runner = null
		_graph_running = false
		if _panel == null or (not _panel.is_active() and not _panel.is_waiting()):
			_locked = false
		runner.queue_free()


func _on_runner_text(text: String) -> void:
	_show_observation(_active_label, text)


func _on_runner_dialogue(entry: String, runner) -> void:
	_play_dialogue(entry, func() -> void: runner.resume_dialogue())


func _on_runner_check(skill_name: String, difficulty: String, runner) -> void:
	_locked = true
	_pending_graph_check = true
	_pending_skill = ""
	_pending_check_runner = runner
	_roll_and_show(skill_name, difficulty)


func _unlock_hotspot(hotspot_id: String) -> void:
	var info := _hs(hotspot_id)
	var button: Button = _hotspots.get(hotspot_id, null)
	if button == null:
		return
	button.visible = true
	var new_text := str(info.get("unlocked_text", ""))
	if not new_text.is_empty():
		button.text = new_text


func _on_runner_change_transition(transition_id: String, runner) -> void:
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
	if not _transitioning:
		if _panel == null or (not _panel.is_active() and not _panel.is_waiting()):
			_locked = false
		var found := bool(GameState.vars.get("home_found_keys", false))
		var heard := bool(GameState.vars.get("home_heard_message", false))
		if found != _last_found_keys and found:
			_tip("已获得：车钥匙。")
		if heard != _last_heard_message and heard:
			_tip("留言已听完。")
		_refresh_objective(found, heard)
	runner.queue_free()


func _refresh_objective(found: bool, heard: bool) -> void:
	if found:
		_set_objective(_obj("after_keys"))
	elif heard:
		_set_objective(_obj("after_message"))
	else:
		_set_objective(_obj("initial"))


# ---------- 对话 ----------

func _play_dialogue(entry: String, after: Callable) -> void:
	if entry.is_empty():
		if after.is_valid():
			after.call()
		return
	_locked = true
	_after_dialogue = after
	_desc_panel.visible = false
	_tip_panel.visible = false
	_skill_panel.visible = false
	_panel.visible = true
	if not _panel.load_dialogue_file(_home_dialogue_path()) or not _panel.start_dialogue(entry):
		_panel.visible = false
		_desc_panel.visible = true
		_tip("对话加载失败：" + entry)
		if after.is_valid():
			after.call()
		else:
			_locked = false


func _on_dialogue_paused(_entry: String) -> void:
	# 对话等待外部状态变化时，释放场景操作
	_locked = false


func _on_dialogue_wait_ready(_entry: String) -> void:
	# 条件已满足：先让玩家看完当前物件描述，再按空格继续对话
	_locked = true
	_tip("条件已满足，按空格继续对话。")


func _on_dialogue_resumed(_entry: String) -> void:
	_locked = true


func _on_dialogue_finished(_entry: String) -> void:
	_panel.visible = false
	_desc_panel.visible = false
	var after := _after_dialogue
	_after_dialogue = Callable()
	if not _graph_running:
		_locked = false
	if after.is_valid():
		after.call()


# ---------- 过渡 ----------

## 场景表现：淡出 → 过渡文字 → 真正切章节（TransitionController）→ 淡入。
func _run_transition(transition_id: String) -> void:
	if _transitioning:
		return
	_transitioning = true
	_locked = true
	GameState.apply_effects([["flag", "home_tutorial_done", "set", true]])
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
		_transitioning = false
		_locked = false
		return

	var fade_out := create_tween()
	fade_out.tween_property(_fade, "modulate:a", 0.0, 0.8)
	await fade_out.finished
	_fade.visible = false
	_transition.visible = false
	_transitioning = false
	_locked = false


## 真正的章节切换：目标文件/入口由 Scenes.json 的转场决定。
func _apply_transition(transition_id: String) -> bool:
	var result: Dictionary = TransitionController.request(transition_id, _panel)
	if bool(result.get("ok", false)):
		return true
	_transition.text = "剧情文件加载失败：" + str(result.get("error", ""))
	return false


func _transition_text(transition_id: String) -> String:
	var text := str(TransitionController.get_transition(transition_id).get("transition_text", "")).strip_edges()
	if not text.is_empty():
		return text
	return _door_transition_text()
