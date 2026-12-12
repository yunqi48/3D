extends Control

## 解析后的对话数据列表，每个元素形如：
## { "index": int, "scene": String, "dialogue_name": String, "pid": int, "name": String, "text": String,
##   "links": String, "choices": Array, "set": Array, "if": Array, "ending": Dictionary, "avatar": String }
var dialogues: Array = []
## 当前显示的是第几条对话（数组下标）
var current_index: int = 0
## 打字机：每秒显示的字符数
const TYPING_SPEED: float = 40.0
## 当前是否正在逐字打印
var _typing: bool = false
## 当前打字 Tween（跳过/切句时取消）
var _typing_tween: Tween
## 手柄刚选中选项的那一帧置位，用来挡住同帧的推进逻辑（防止把新台词立刻跳过）
var _choice_just_selected: bool = false

## 统一结束原因。
const END_NATURAL := "natural"
const END_ENDING := "ending"
const END_TRANSITION := "transition"
const END_INTERRUPTED := "interrupted"
const END_START_FAILED := "start_failed"
## 主线对话被房间探索接管：不是剧情终止，探索结束后会启动新对话。
const END_EXPLORATION := "exploration"

## 结局横幅展示后，游戏层可用它感知结局
signal dialogue_ended(ending_id: String)

## 对话开始（含从外部重新启动）时发出，便于游戏层冻结角色输入
signal dialogue_started(entry_name: String)
## 一段对话正常结束（走到无 links/无选项/无结局的节点）时发出
signal dialogue_finished(entry_name: String)
## 带会话 ID 的自然结束，供探索/房间按会话过滤过期事件。
signal dialogue_finished_session(session_id: int, entry_name: String)

## 新会话建立：在真正显示第一条台词之前发出，便于外部先绑定回调（含空文本同步结束的情况）。
signal dialogue_session_started(session_id: int, entry_name: String)
## 统一终止通知：携带会话 ID 与结束原因。旧信号继续保留。
signal dialogue_terminated(session_id: int, reason: String)
## 启动失败：入口为空、文件读取失败或找不到 DialogueName。
signal dialogue_start_failed(entry_name: String)

## 对话等待外部状态变化：面板暂停、释放场景操作；任一分支条件满足后自动续接
signal dialogue_paused(entry_name: String)
signal dialogue_wait_ready(entry_name: String)
signal dialogue_resumed(entry_name: String)

## 房间级自由探索：主线暂停，房间创建 RoomExplorationSession。
signal exploration_requested(context: Dictionary)
signal exploration_resolved(session_id: int, target_link: String)
signal exploration_cancelled(session_id: int, reason: String)

## 面板加载完后自动播放的入口；留空则由外部显式调用 start_dialogue
@export var auto_start_entry: String = ""
## 对话数据文件（换文件时改这里，或调用 load_dialogue_file）
@export_file("*.json") var dialogue_path: String = "res://Text/Text.json"

## 当前加载的对话文件（调试/换文件用）
var current_dialogue_path: String = ""

## 结局横幅展示后是否自动跳转到 next_scene（暂无目标场景，先保持 false）
const AUTO_NEXT_SCENE: bool = false

## 说话人颜色/默认名字统一从 CharacterDB（Text/Characters.json）读取

## 结局已展示：锁住推进
var _dialogue_over: bool = false
## 当前是否有对话在播放（供外部判断是否冻结角色输入）
var _active: bool = false
## 当前对话会话 ID；每次 start_dialogue 递增。
var _session_id := 0
## 是否有一个尚未终止的会话（结局也算已终止，但保留展示）。
var _session_open := false
## 当前说话人立绘路径（已解析，暂未渲染）
var _current_avatar: String = ""
## 检定结果卡（GameState.check_resolved）
var _check_popup: Control
## 结果卡显示期间锁住推进
var _awaiting_check: bool = false
## 关闭结果卡的那一帧挡住 ADVANCE，避免跳句
var _skip_advance_frame: bool = false
## 推进键必须“按下一次”才推进一句；按住时的系统重复不会连续跳文本。
var _advance_armed: bool = true
## 被动检定：本节点台词打完后自动掷
var _pending_check: Dictionary = {}
## 结果卡关闭后要执行的跳转
var _check_after: Callable
## 等待外部状态变化：支持多个「条件 -> 后续对话」分支，任一条件满足后自动续接
var _waiting := false
var _wait_ready := false
## [{ "if": Array, "links": String }, ...]
var _wait_branches: Array = []
var _wait_resume_name := ""
var _wait_entry := ""
## 房间探索请求的递增 ID，供 session/UI/日志区分。
var _exploration_id := 0

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	add_to_group("dialogue_panel")
	# 场景里保留占位文本便于在编辑器里定位；运行时先隐藏并清空。
	hide()
	$DialogueBox/Margin/VBox/Line/SpeakerText.text = ""
	$DialogueBox/Margin/VBox/Line/SpeakText.text = ""
	_check_popup = preload("res://Dode/CheckPopup.gd").new()
	add_child(_check_popup)
	_check_popup.dismissed.connect(func() -> void:
		_awaiting_check = false
		_skip_advance_frame = true
		var cont := _check_after
		_check_after = Callable()
		if cont.is_valid():
			cont.call())
	GameState.check_resolved.connect(_on_check_resolved)
	GameState.state_changed.connect(_on_state_changed)
	load_dialogue_file(dialogue_path)
	if not auto_start_entry.is_empty() and not dialogues.is_empty():
		start_dialogue(auto_start_entry)

# ===== 对外启动接口 =====

## 加载/切换对话数据文件；path 留空则用 dialogue_path
func load_dialogue_file(path: String = "") -> bool:
	var target := path.strip_edges()
	if target.is_empty():
		target = dialogue_path
	var data = JsonHelper.read_json_file(target)
	if not (data is Array):
		print("对话数据读取失败: ", target)
		return false
	dialogues = JsonHelper.parse_dialogue(data)
	current_dialogue_path = target
	return true

## 从指定 DialogueName 开始播放；找不到返回 false。
## 校验通过后才中断旧会话，避免“新入口不存在”把当前对话误终止。
func start_dialogue(entry_name: String) -> bool:
	if entry_name.is_empty():
		Debug.narrative("dialogue", "start failed: 入口为空")
		dialogue_start_failed.emit(entry_name)
		return false
	if dialogues.is_empty() and not load_dialogue_file():
		Debug.narrative("dialogue", "start failed: 对话文件读取失败 %s" % current_dialogue_path)
		dialogue_start_failed.emit(entry_name)
		return false
	var idx := _find_by_name(entry_name)
	if idx == -1:
		Debug.narrative("dialogue", "start failed: 找不到入口 %s（文件 %s）" % [entry_name, current_dialogue_path])
		push_warning("找不到对话入口: " + entry_name)
		dialogue_start_failed.emit(entry_name)
		return false
	if _session_open:
		terminate_dialogue(END_INTERRUPTED)
	_session_id += 1
	_session_open = true
	_reset_runtime()
	# 启动时按着推进键（例如刚用它关掉检定结果卡）则不武装，
	# 必须松开再按才推进第一句；没按着时正常武装。
	_advance_armed = not InputManager.is_pressed(InputManager.ADVANCE)
	show()
	Debug.narrative("dialogue", "start session=%d entry=%s file=%s" % [_session_id, entry_name, current_dialogue_path])
	# 先建立会话、再显示台词：空文本节点同步结束时，外部已经能按 session_id 绑定回调。
	dialogue_session_started.emit(_session_id, entry_name)
	_show_dialogue(idx)
	dialogue_started.emit(entry_name)
	return true


## 当前已加载的对话里是否有该入口。
func has_dialogue_entry(entry_name: String) -> bool:
	return _find_by_name(entry_name) != -1


## 统一终止入口：清理运行时并发 dialogue_terminated。
## 结局需要保留横幅时由 _show_ending() 内部以 keep_display 调用。
func terminate_dialogue(reason: String = END_INTERRUPTED) -> void:
	_end_session(reason, reason == END_ENDING)


## 播放某个 Scene（章节）的第一条对话（按数组顺序）
func start_scene(scene_name: String) -> bool:
	for i in dialogues.size():
		if str(dialogues[i].get("scene", "")) == scene_name:
			return start_dialogue(str(dialogues[i].get("dialogue_name", "")))
	push_warning("找不到章节: " + scene_name)
	return false


## 结束当前对话：清运行时状态、隐藏面板、发 dialogue_finished + dialogue_terminated。
func stop_dialogue() -> void:
	if not _session_open:
		# 兼容旧调用：没有活动会话时只清理残留展示。
		if _active or _waiting:
			_reset_runtime()
			_active = false
			hide()
		return
	_end_session(END_NATURAL)


## 统一会话结束：只对“尚未终止”的会话生效，避免重复通知。
## keep_display=true 时保留结局横幅等展示状态，只清运行时。
func _end_session(reason: String, keep_display := false) -> bool:
	if not _session_open:
		return false
	var sid := _session_id
	var last_name := _current_node_name()
	_session_open = false
	if keep_display:
		_clear_session_runtime()
	else:
		_reset_runtime()
		hide()
		_active = false
	if reason == END_NATURAL:
		dialogue_finished.emit(last_name)
		dialogue_finished_session.emit(sid, last_name)
	Debug.narrative("dialogue", "end session=%d reason=%s last=%s" % [sid, reason, last_name])
	dialogue_terminated.emit(sid, reason)
	return true


func _current_node_name() -> String:
	if current_index >= 0 and current_index < dialogues.size():
		return str(dialogues[current_index].get("dialogue_name", ""))
	return ""

func is_active() -> bool:
	return _active


func is_waiting() -> bool:
	return _waiting


## 显示一条不进入对话队列的观察/旁白文本（物件点击、房间初始描述等）。
## 不占用对话推进逻辑，玩家点其他物件时会直接替换。
func show_narration(speaker: String, text: String) -> void:
	var preview := text.replace("\n", " ⏎ ")
	if preview.length() > 120:
		preview = preview.substr(0, 120) + "…"
	Debug.narrative("narration", "%s: %s" % [speaker, preview])
	if _typing_tween:
		_typing_tween.kill()
		_typing_tween = null
	_typing = false
	_active = false
	_dialogue_over = false
	_awaiting_check = false
	_pending_check = {}
	_clear_choices()
	var speaker_text: Label = $DialogueBox/Margin/VBox/Line/SpeakerText
	var speak_text: RichTextLabel = $DialogueBox/Margin/VBox/Line/SpeakText
	speaker_text.text = "" if speaker.strip_edges().is_empty() else "%s:" % speaker
	speaker_text.add_theme_color_override("font_color", Color(1, 0.72, 0.30))
	speak_text.text = text
	speak_text.visible_ratio = 1.0
	show()

## 只清运行时逻辑，不动展示状态（结局横幅由调用方决定是否保留）。
func _clear_session_runtime() -> void:
	if _typing_tween:
		_typing_tween.kill()
		_typing_tween = null
	_typing = false
	_choice_just_selected = false
	_awaiting_check = false
	_skip_advance_frame = false
	_pending_check = {}
	_check_after = Callable()
	_waiting = false
	_wait_ready = false
	_wait_branches = []
	_wait_resume_name = ""
	_wait_entry = ""
	if _check_popup != null:
		_check_popup.hide()
	_clear_choices()


## 重新开始前清掉上一次的运行时残留（含展示状态）。
func _reset_runtime() -> void:
	_clear_session_runtime()
	_dialogue_over = false
	if has_node("EndingBanner"):
		$EndingBanner.hide()

func _process(_delta: float) -> void:
	var advance := _consume_advance_press()
	if _awaiting_check:
		return
	if _skip_advance_frame:
		_skip_advance_frame = false
		return
	# 手柄选中选项的那一帧跳过推进，避免把新台词立刻跳过
	if _choice_just_selected:
		_choice_just_selected = false
	elif _wait_ready and advance:
		_resume_from_wait()
	elif _active and not _dialogue_over and advance:
		_advance()


## 空格/回车/手柄 A：一次物理按下只推进一句。
## 触发对话时如果按键还按着（例如刚才用它关掉检定结果卡），必须松开再按，
## 避免系统按键重复把整段对话自动播完。
func _consume_advance_press() -> bool:
	var pressed_now := InputManager.is_pressed(InputManager.ADVANCE)
	var just := InputManager.just_pressed(InputManager.ADVANCE)
	if not pressed_now:
		# 已经松开：重新武装。这里不看 just_pressed——松开后它可能还会迟到一帧，
		# 不能把它当成一次新的按下。
		_advance_armed = true
		return false
	if not _advance_armed or not just:
		return false
	_advance_armed = false
	return true

func _on_check_resolved(result: Dictionary) -> void:
	_awaiting_check = true
	if _check_popup != null:
		_check_popup.show_result(result)


# 空格/回车/手柄 A 键：打字中跳过，无选项时推进（有选项时由选项按钮接管）
func _advance() -> void:
	if not _active or _dialogue_over:
		return
	if _typing:
		_skip_typing()
	elif _has_choices():
		return
	elif _is_at_end():
		stop_dialogue()
	else:
		_show_next()

## 当前节点是不是自然的结束点：无结局、无下一句、无可见选项
func _is_at_end() -> bool:
	if current_index < 0 or current_index >= dialogues.size():
		return true
	var d: Dictionary = dialogues[current_index]
	var ending = d.get("ending", {})
	if ending is Dictionary and not ending.is_empty():
		return false
	if not str(d.get("links", "")).is_empty():
		return false
	return _get_visible_choices(d).is_empty()

# 根据当前对话的 links 字段（下一条对话的名字）跳转
func _show_next() -> void:
	_goto_name(str(dialogues[current_index].get("links", "")))


func _goto_name(target_name: String) -> void:
	if target_name.is_empty():
		Debug.narrative("dialogue", "goto 空目标 -> 结束对话")
		stop_dialogue()
		return
	var next_index := _find_by_name(target_name)
	if next_index == -1:
		Debug.narrative("dialogue", "goto 找不到目标 %s（当前文件 %s）" % [target_name, current_dialogue_path])
		push_warning("找不到对话目标: " + target_name)
		stop_dialogue()
		return
	_show_dialogue(next_index)


## 执行节点级（被动）或选项级（主动）检定；结果卡关闭后跳 success/failure。
func _run_dialogue_check(check: Dictionary, fallback_target: String) -> void:
	var skill := str(check.get("skill", ""))
	var difficulty := str(check.get("difficulty", "regular"))
	var bonus := int(check.get("bonus", 0))
	var penalty := int(check.get("penalty", 0))
	var result := GameState.roll_check(skill, difficulty, bonus, penalty)
	Debug.narrative("dialogue", "check skill=%s difficulty=%s success=%s roll=%s" % [
		skill, difficulty, str(result.get("success", false)), str(result.get("roll", ""))])
	var success_target := str(check.get("success", ""))
	var failure_target := str(check.get("failure", ""))
	if success_target.is_empty():
		success_target = fallback_target
	if failure_target.is_empty():
		failure_target = fallback_target
	if result.has("error"):
		_goto_name(failure_target)
		return
	var ok := bool(result.get("success", false))
	_check_after = func() -> void:
		_goto_name(success_target if ok else failure_target)

# 在对话列表中按 DialogueName 查找，找不到返回 -1
func _find_by_name(target_name: String) -> int:
	for i in dialogues.size():
		if dialogues[i]["dialogue_name"] == target_name:
			return i
	return -1


## 把当前节点写入叙事日志：名称、场景、文本预览、wait/transition/ending 等。
func _log_node(d: Dictionary, index: int) -> void:
	var preview := str(d.get("text", "")).replace("\n", " ")
	if preview.length() > 60:
		preview = preview.substr(0, 60) + "…"
	var extra: Array[String] = []
	var wait_data = d.get("wait", {})
	if wait_data is Dictionary and not wait_data.is_empty():
		extra.append("wait")
	var transition := str(d.get("transition", "")).strip_edges()
	if not transition.is_empty():
		extra.append("transition=" + transition)
	var ending = d.get("ending", {})
	if ending is Dictionary and not ending.is_empty():
		extra.append("ending=" + str(ending.get("id", "")))
	var choices = d.get("choices", [])
	if choices is Array and not choices.is_empty():
		extra.append("choices=%d" % choices.size())
	Debug.narrative("dialogue", "show #%d %s scene=%s text=\"%s\" %s" % [
		index, str(d.get("dialogue_name", "")), str(d.get("scene", "")), preview,
		" ".join(extra)])
	if wait_data is Dictionary and not wait_data.is_empty():
		Debug.narrative("wait", "node %s wait=%s" % [str(d.get("dialogue_name", "")), JSON.stringify(wait_data)])

# 显示第 index 条对话（index 是对话在数组中的下标）
func _show_dialogue(index: int) -> void:
	if index < 0 or index >= dialogues.size():
		print("没有第 %d 条对话（共 %d 条）" % [index, dialogues.size()])
		return
	current_index = index
	var d: Dictionary = dialogues[current_index]
	_log_node(d, index)

	_active = true
	_dialogue_over = false
	# 节点级 set：先于台词展示生效，本节点选项与后续节点都能读到
	GameState.apply_effects(d.get("set", []))
	var node_check = d.get("check", {})
	_pending_check = node_check if node_check is Dictionary else {}
	$EndingBanner.hide()

	# 空的 wait 节点：保留上一句的说话人和文本，作为暂停提示
	var wait_data = d.get("wait", {})
	var keep_previous: bool = str(d.text).strip_edges().is_empty() and wait_data is Dictionary and not wait_data.is_empty()

	# pid 配色：说话人名字着色（角色表优先，节点里的 name 可覆盖）
	var pid := int(d.get("pid", -1))
	var speaker_name := str(d.get("name", ""))
	if speaker_name.is_empty():
		speaker_name = CharacterDB.name_for(pid)
	if not keep_previous:
		$DialogueBox/Margin/VBox/Line/SpeakerText.add_theme_color_override("font_color", CharacterDB.color_for(pid))
		# 空名字 = 旁白：不显示说话人，也不要留下一个孤立的冒号。
		var display_name := speaker_name.strip_edges()
		$DialogueBox/Margin/VBox/Line/SpeakerText.text = "" if display_name.is_empty() else "%s:" % display_name

	# 立绘：节点里没写就用角色表里的默认立绘
	_current_avatar = str(d.get("avatar", ""))
	if _current_avatar.is_empty():
		_current_avatar = str(CharacterDB.get_character(pid).get("avatar", ""))

	if not keep_previous:
		$DialogueBox/Margin/VBox/Line/SpeakText.text = d.text
	_clear_choices()
	_start_typing(d)
	print("显示第 %d 条: %s" % [current_index, d.text])

# 开始逐字打印当前台词（支持 BBCode 富文本）
func _start_typing(d: Dictionary) -> void:
	if _typing_tween:
		_typing_tween.kill()
	var chars: int = _plain_length(d.text)
	$DialogueBox/Margin/VBox/Line/SpeakText.visible_ratio = 0.0
	if chars <= 0:
		# 空文本直接显示完成，无需打字
		$DialogueBox/Margin/VBox/Line/SpeakText.visible_ratio = 1.0
		_typing = false
		_typing_finished()
		return
	_typing = true
	var duration: float = float(chars) / TYPING_SPEED
	_typing_tween = create_tween()
	_typing_tween.tween_property($DialogueBox/Margin/VBox/Line/SpeakText, "visible_ratio", 1.0, duration)
	_typing_tween.tween_callback(_typing_finished)

# 空格跳过：立即显示全文
func _skip_typing() -> void:
	if _typing_tween:
		_typing_tween.kill()
	$DialogueBox/Margin/VBox/Line/SpeakText.visible_ratio = 1.0
	_typing = false
	_typing_finished()

# 一句话打印完毕（打完或跳过都会走到这里），此时才弹出选项
func _typing_finished() -> void:
	_typing = false
	var d: Dictionary = dialogues[current_index]
	Debug.narrative("dialogue", "typing_finished %s" % str(d.get("dialogue_name", "")))
	var ending: Dictionary = d.get("ending", {})
	if not ending.is_empty():
		_show_ending(ending)
		return
	if not _pending_check.is_empty():
		var check := _pending_check
		_pending_check = {}
		_run_dialogue_check(check, str(d.get("links", "")))
		return
	if _begin_exploration_if_present(d):
		return
	if _pause_if_waiting(d):
		return
	var transition_id := str(d.get("transition", "")).strip_edges()
	if not transition_id.is_empty():
		var result: Dictionary = TransitionController.request(transition_id, self)
		if bool(result.get("ok", false)):
			return
		Debug.narrative("transition", "节点 %s 跳转失败 %s: %s" % [
			str(d.get("dialogue_name", "")), transition_id, str(result.get("error", ""))])
		push_warning("[Dialogue] 节点跳转失败 %s: %s" % [transition_id, str(result.get("error", ""))])
	_update_choices(d)


## 房间级自由探索：主线不自动恢复，交给房间创建 RoomExplorationSession。
func _begin_exploration_if_present(d: Dictionary) -> bool:
	var explore = d.get("explore", {})
	if not (explore is Dictionary) or explore.is_empty():
		return false
	var existing_wait = d.get("wait", {})
	if existing_wait is Dictionary and not existing_wait.is_empty():
		push_warning("[Dialogue] 节点 %s 同时配置了 wait 和 explore，优先 explore"
			% str(d.get("dialogue_name", "")))
	var context := _build_exploration_context(d, explore)
	context["source_dialogue_session_id"] = _session_id
	context["dialogue_path"] = current_dialogue_path
	context["node_name"] = str(d.get("dialogue_name", ""))
	_exploration_id += 1
	context["exploration_id"] = _exploration_id
	Debug.narrative("explore", "request id=%d node=%s exits=%d default=%s" % [
		_exploration_id, context["node_name"], context.get("exits", []).size(),
		str(context.get("default_link", ""))])
	if exploration_requested.get_connections().is_empty():
		# 没有房间宿主：不能静默卡死，按默认出口继续并明确报错。
		push_error("[Dialogue] explore 节点没有房间监听: " + context["node_name"])
		var fallback := str(context.get("default_link", ""))
		if not fallback.is_empty():
			_goto_name(fallback)
		else:
			stop_dialogue()
		return true
	# 先结束主线会话，再交给房间：房间可能在 exploration_requested 的同步回调里
	# 立即播放“无条件出口”，此时绝不能把新对话会话当成旧主线结束掉。
	_end_session(END_EXPLORATION, false)
	exploration_requested.emit(context)
	return true


func _build_exploration_context(d: Dictionary, explore: Dictionary) -> Dictionary:
	var exits: Array = []
	var raw_exits = explore.get("exits", [])
	if raw_exits is Array:
		for raw in raw_exits:
			if not (raw is Dictionary):
				continue
			var conds = raw.get("if", [])
			if not (conds is Array):
				push_warning("[Dialogue] explore 分支条件不是数组: " + str(raw))
				continue
			var links := str(raw.get("links", "")).strip_edges()
			if links.is_empty():
				push_warning("[Dialogue] explore 分支缺少 links，已跳过: " + str(raw))
				continue
			var id := str(raw.get("id", links)).strip_edges()
			if id.is_empty():
				id = links
			var label := str(raw.get("label", id)).strip_edges()
			if label.is_empty():
				label = id
			exits.append({
				"id": id,
				"label": label,
				"if": conds.duplicate(true),
				"links": links,
			})
	var default_link := str(explore.get("default_link", "")).strip_edges()
	if default_link.is_empty():
		var node_links := str(d.get("links", "")).strip_edges()
		if not node_links.is_empty():
			push_error("[Dialogue] explore 节点缺少 default_link，使用节点 links 回退: "
				+ str(d.get("dialogue_name", "")))
			default_link = node_links
		else:
			push_error("[Dialogue] explore 节点缺少 default_link: "
				+ str(d.get("dialogue_name", "")))
	var end_label := str(explore.get("end_label", "")).strip_edges()
	if end_label.is_empty():
		end_label = "结束探索"
	return {
		"prompt": str(explore.get("prompt", "")).strip_edges(),
		"end_label": end_label,
		"default_link": default_link,
		"exits": exits,
		# 默认事件驱动：条件满足立即播放对应对话，不再显示“结束探索”。
		"auto_trigger": bool(explore.get("auto_trigger", true)),
	}


## 探索结束后由房间调用：恢复源对话文件并启动选中的剧情。
func start_exploration_outcome(context: Dictionary, target_link: String) -> bool:
	if context.is_empty():
		push_error("[Dialogue] exploration outcome: context 为空")
		return false
	var path := str(context.get("dialogue_path", "")).strip_edges()
	if not path.is_empty() and current_dialogue_path != path:
		if not load_dialogue_file(path):
			push_error("[Dialogue] exploration outcome: 无法加载源对话文件 " + path)
			return false
	var target := target_link.strip_edges()
	exploration_resolved.emit(int(context.get("exploration_id", 0)), target)
	if target.is_empty():
		push_error("[Dialogue] exploration outcome 目标为空，拒绝静默结束: "
			+ str(context.get("node_name", "")))
		return false
	if _find_by_name(target) == -1:
		var fallback := str(context.get("default_link", "")).strip_edges()
		push_error("[Dialogue] exploration outcome 目标不存在: %s，尝试默认 %s" % [target, fallback])
		if fallback.is_empty() or fallback == target or _find_by_name(fallback) == -1:
			return false
		target = fallback
	return start_dialogue(target)


## 探索被取消/场景切换时清理（不由 mainpanle 评估出口）。
func cancel_exploration(reason: String) -> void:
	exploration_cancelled.emit(_exploration_id, reason)


## 读取等待分支，兼容旧的 wait.if（单条件 + 节点 links）。
## 返回 [{ "if": Array, "links": String }, ...]，links 已回退到节点 links。
func _wait_branches_of(d: Dictionary) -> Array:
	var wait = d.get("wait", {})
	if not (wait is Dictionary) or wait.is_empty():
		return []
	var node_links := str(d.get("links", ""))
	var out: Array = []
	var raw_branches = wait.get("branches", [])
	if raw_branches is Array:
		for raw in raw_branches:
			if not (raw is Dictionary):
				continue
			var conds = raw.get("if", [])
			if not (conds is Array) or conds.is_empty():
				continue
			var target := str(raw.get("links", ""))
			if target.is_empty():
				target = node_links
			out.append({"if": conds.duplicate(true), "links": target})
	if out.is_empty():
		var legacy_conds = wait.get("if", [])
		if legacy_conds is Array and not legacy_conds.is_empty():
			var legacy_target := str(wait.get("links", ""))
			if legacy_target.is_empty():
				legacy_target = node_links
			out.append({"if": legacy_conds.duplicate(true), "links": legacy_target})
	return out


## 节点带 wait 分支：任一条件已满足就直接续接到对应分支；
## 都不满足时暂停对话、释放场景操作，等状态变化后自动续接。
func _pause_if_waiting(d: Dictionary) -> bool:
	var branches := _wait_branches_of(d)
	if branches.is_empty():
		return false
	_wait_entry = str(d.get("dialogue_name", ""))
	_wait_branches = branches
	Debug.narrative("wait", "eval %s branches=%d" % [_wait_entry, branches.size()])
	for i in branches.size():
		var branch: Dictionary = branches[i]
		var matched := GameState.evaluate_conditions(branch.get("if", []))
		Debug.narrative("wait", "branch %d if=%s => %s links=%s" % [
			i, JSON.stringify(branch.get("if", [])), str(matched), str(branch.get("links", ""))])
		if matched:
			# 进入节点时条件已满足：直接进入该分支，不再暂停。
			_waiting = true
			_wait_ready = true
			_wait_resume_name = str(branch.get("links", ""))
			dialogue_wait_ready.emit(_wait_entry)
			_resume_from_wait()
			return true
	_waiting = true
	_wait_ready = false
	_wait_resume_name = ""
	_active = false
	_clear_choices()
	Debug.narrative("wait", "pause %s（所有分支都不满足） vars=%s" % [
		_wait_entry, JSON.stringify(GameState.vars)])
	dialogue_paused.emit(_wait_entry)
	return true


## 外部状态变化：任一分支条件满足就自动进入该分支的后续对话。
func _on_state_changed(_var_name: String, _old_value, _new_value) -> void:
	if not _waiting or _wait_ready:
		return
	Debug.narrative("wait", "state_changed while waiting %s: %s %s -> %s" % [
		_wait_entry, _var_name, _old_value, _new_value])
	for i in _wait_branches.size():
		var branch = _wait_branches[i]
		if not (branch is Dictionary):
			continue
		var matched := GameState.evaluate_conditions(branch.get("if", []))
		Debug.narrative("wait", "branch %d if=%s => %s links=%s" % [
			i, JSON.stringify(branch.get("if", [])), str(matched), str(branch.get("links", ""))])
		if matched:
			_wait_ready = true
			_wait_resume_name = str(branch.get("links", ""))
			dialogue_wait_ready.emit(_wait_entry)
			_resume_from_wait()
			return


func _resume_from_wait() -> void:
	if not _waiting:
		return
	_waiting = false
	_wait_ready = false
	_active = true
	show()
	var resume_name := _wait_resume_name
	var entry := _wait_entry
	_wait_branches = []
	_wait_resume_name = ""
	_wait_entry = ""
	Debug.narrative("wait", "resume %s -> %s" % [entry, "(无后续，结束)" if resume_name.is_empty() else resume_name])
	dialogue_resumed.emit(entry)
	if resume_name.is_empty():
		stop_dialogue()
	else:
		_goto_name(resume_name)

# 结局节点：显示标题横幅、锁推进、发信号、记录结局并存档
func _show_ending(ending: Dictionary) -> void:
	var ending_id := str(ending.get("id", ""))
	Debug.narrative("dialogue", "ending id=%s title=%s" % [ending_id, str(ending.get("title", ""))])
	$EndingBanner/EndingCenter/EndingTitle.text = str(ending.get("title", ""))
	$EndingBanner/EndingCenter/EndingSubtitle.text = str(ending.get("subtitle", ""))
	$EndingBanner.show()
	_dialogue_over = true
	dialogue_ended.emit(ending_id)
	GameState.record_ending(ending_id)
	# 结局纳入统一生命周期：会话终止，但保留结局横幅展示。
	_end_session(END_ENDING, true)
	# 结局节点可用 transition 自动进入下一章节；失败时保留结局横幅。
	var transition_id := str(ending.get("transition", "")).strip_edges()
	if not transition_id.is_empty():
		var result: Dictionary = TransitionController.request(transition_id, self)
		if bool(result.get("ok", false)):
			$EndingBanner.hide()
			return
		push_warning("[Dialogue] 结局跳转失败 %s: %s" % [transition_id, str(result.get("error", ""))])
	if AUTO_NEXT_SCENE and not str(ending.get("next_scene", "")).is_empty():
		get_tree().change_scene_to_file(str(ending["next_scene"]))

# 统计去掉 BBCode 标签后的可见字符数，用来算打字时长
static func _plain_length(bbcode_text: String) -> int:
	var regex := RegEx.new()
	regex.compile("\\[[^\\]]*\\]")
	return regex.sub(bbcode_text, "").length()

# 当前对话是否有分支选项（有选项时不允许空格线性推进）
func _has_choices() -> bool:
	if current_index < 0 or current_index >= dialogues.size():
		return false
	return not _get_visible_choices(dialogues[current_index]).is_empty()

# 按选项级 if 条件过滤可见选项；无 if / 空数组 = 无条件（旧选项始终显示）
func _get_visible_choices(d: Dictionary) -> Array:
	var raw: Array = d.get("choices", [])
	if raw.is_empty():
		return []
	var visible_choices: Array = []
	for c in raw:
		if c is Dictionary and GameState.evaluate_conditions(c.get("if", [])):
			visible_choices.append(c)
	return visible_choices

# 根据当前对话的可见选项刷新按钮；没有选项则清空并隐藏
func _update_choices(d: Dictionary) -> void:
	_clear_choices()
	var raw: Array = d.get("choices", [])
	var visible_choices := _get_visible_choices(d)
	if visible_choices.is_empty():
		if not raw.is_empty():
			# 有选项但全被条件过滤掉：回退到线性 links 推进，避免软锁
			print("全部选项被条件过滤掉，回退到线性 links 推进")
		return
	var buttons: Array[Button] = []
	for c in visible_choices:
		var btn := Button.new()
		btn.text = c.get("text", "")
		btn.pressed.connect(_on_choice_selected.bind(c))
		$DialogueBox/Margin/VBox/ChoiceBox.add_child(btn)
		buttons.append(btn)
	# 手柄/方向键支持：上下键在选项间移动焦点，A/空格 选中；鼠标点击照常可用
	for i in buttons.size():
		if i > 0:
			buttons[i].focus_neighbor_top = buttons[i - 1].get_path()
		if i < buttons.size() - 1:
			buttons[i].focus_neighbor_bottom = buttons[i + 1].get_path()
	buttons[0].grab_focus()
	$DialogueBox/Margin/VBox/ChoiceBox.show()

# 清空并隐藏选项按钮
func _clear_choices() -> void:
	for child in $DialogueBox/Margin/VBox/ChoiceBox.get_children():
		child.queue_free()
	$DialogueBox/Margin/VBox/ChoiceBox.hide()

# 点击某个选项：先应用选项级 set，再跳到它指向的对话
func _on_choice_selected(choice: Dictionary) -> void:
	_choice_just_selected = true
	Debug.narrative("dialogue", "choice \"%s\" links=%s transition=%s" % [
		str(choice.get("text", "")), str(choice.get("links", "")), str(choice.get("transition", ""))])
	GameState.apply_effects(choice.get("set", []))
	var transition_id := str(choice.get("transition", "")).strip_edges()
	if not transition_id.is_empty():
		var result: Dictionary = TransitionController.request(transition_id, self)
		if bool(result.get("ok", false)):
			return
		push_warning("[Dialogue] 选项跳转失败 %s: %s" % [transition_id, str(result.get("error", ""))])
	var check = choice.get("check", {})
	if check is Dictionary and not check.is_empty():
		_run_dialogue_check(check, str(choice.get("links", "")))
		return
	_goto_name(str(choice.get("links", "")))
