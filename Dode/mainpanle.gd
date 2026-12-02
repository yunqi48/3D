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

## 结局横幅展示后，游戏层可用它感知结局
signal dialogue_ended(ending_id: String)

## 对话开始（含从外部重新启动）时发出，便于游戏层冻结角色输入
signal dialogue_started(entry_name: String)
## 一段对话正常结束（走到无 links/无选项/无结局的节点）时发出
signal dialogue_finished(entry_name: String)

## 对话等待外部状态变化：面板暂停、释放场景操作；条件满足后等待玩家继续
signal dialogue_paused(entry_name: String)
signal dialogue_wait_ready(entry_name: String)
signal dialogue_resumed(entry_name: String)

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
## 当前说话人立绘路径（已解析，暂未渲染）
var _current_avatar: String = ""
## 检定结果卡（GameState.check_resolved）
var _check_popup: Control
## 结果卡显示期间锁住推进
var _awaiting_check: bool = false
## 关闭结果卡的那一帧挡住 ADVANCE，避免跳句
var _skip_advance_frame: bool = false
## 被动检定：本节点台词打完后自动掷
var _pending_check: Dictionary = {}
## 结果卡关闭后要执行的跳转
var _check_after: Callable
## 等待外部状态变化：条件满足后自动继续到 links
var _waiting := false
var _wait_ready := false
var _wait_conditions: Array = []
var _wait_resume_name := ""
var _wait_entry := ""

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

## 从指定 DialogueName 开始播放；找不到返回 false
func start_dialogue(entry_name: String) -> bool:
	if entry_name.is_empty():
		return false
	if dialogues.is_empty() and not load_dialogue_file():
		return false
	var idx := _find_by_name(entry_name)
	if idx == -1:
		push_warning("找不到对话入口: " + entry_name)
		return false
	_reset_runtime()
	show()
	_show_dialogue(idx)
	dialogue_started.emit(entry_name)
	return true

## 播放某个 Scene（章节）的第一条对话（按数组顺序）
func start_scene(scene_name: String) -> bool:
	for i in dialogues.size():
		if str(dialogues[i].get("scene", "")) == scene_name:
			return start_dialogue(str(dialogues[i].get("dialogue_name", "")))
	push_warning("找不到章节: " + scene_name)
	return false

## 结束当前对话：清运行时状态、隐藏面板、发 dialogue_finished
func stop_dialogue() -> void:
	if not _active and not _waiting:
		return
	var finished_name := ""
	if current_index >= 0 and current_index < dialogues.size():
		finished_name = str(dialogues[current_index].get("dialogue_name", ""))
	_reset_runtime()
	_active = false
	hide()
	dialogue_finished.emit(finished_name)

func is_active() -> bool:
	return _active


func is_waiting() -> bool:
	return _waiting


## 显示一条不进入对话队列的观察/旁白文本（物件点击、房间初始描述等）。
## 不占用对话推进逻辑，玩家点其他物件时会直接替换。
func show_narration(speaker: String, text: String) -> void:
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

## 重新开始前清掉上一次的运行时残留
func _reset_runtime() -> void:
	if _typing_tween:
		_typing_tween.kill()
		_typing_tween = null
	_typing = false
	_choice_just_selected = false
	_dialogue_over = false
	_awaiting_check = false
	_skip_advance_frame = false
	_pending_check = {}
	_check_after = Callable()
	_waiting = false
	_wait_ready = false
	_wait_conditions = []
	_wait_resume_name = ""
	_wait_entry = ""
	if _check_popup != null:
		_check_popup.hide()
	_clear_choices()
	if has_node("EndingBanner"):
		$EndingBanner.hide()

func _process(_delta: float) -> void:
	if _awaiting_check:
		return
	if _skip_advance_frame:
		_skip_advance_frame = false
		return
	# 手柄选中选项的那一帧跳过推进，避免把新台词立刻跳过
	if _choice_just_selected:
		_choice_just_selected = false
	elif _wait_ready and InputManager.just_pressed(InputManager.ADVANCE):
		_resume_from_wait()
	elif _active and not _dialogue_over and InputManager.just_pressed(InputManager.ADVANCE):
		_advance()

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
		stop_dialogue()
		return
	var next_index := _find_by_name(target_name)
	if next_index == -1:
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

# 显示第 index 条对话（index 是对话在数组中的下标）
func _show_dialogue(index: int) -> void:
	if index < 0 or index >= dialogues.size():
		print("没有第 %d 条对话（共 %d 条）" % [index, dialogues.size()])
		return
	current_index = index
	var d: Dictionary = dialogues[current_index]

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
		$DialogueBox/Margin/VBox/Line/SpeakerText.text = "%s:" % speaker_name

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
	var ending: Dictionary = d.get("ending", {})
	if not ending.is_empty():
		_show_ending(ending)
		return
	if not _pending_check.is_empty():
		var check := _pending_check
		_pending_check = {}
		_run_dialogue_check(check, str(d.get("links", "")))
		return
	if _pause_if_waiting(d):
		return
	var transition_id := str(d.get("transition", "")).strip_edges()
	if not transition_id.is_empty():
		var result: Dictionary = TransitionController.request(transition_id, self)
		if bool(result.get("ok", false)):
			return
		push_warning("[Dialogue] 节点跳转失败 %s: %s" % [transition_id, str(result.get("error", ""))])
	_update_choices(d)


## 节点带 wait 条件且当前不满足时：暂停对话，释放场景操作。
func _pause_if_waiting(d: Dictionary) -> bool:
	var wait = d.get("wait", {})
	if not (wait is Dictionary) or wait.is_empty():
		return false
	var conds = wait.get("if", [])
	if not (conds is Array) or conds.is_empty():
		return false
	if GameState.evaluate_conditions(conds):
		return false
	_waiting = true
	_wait_ready = false
	_wait_conditions = conds.duplicate(true)
	_wait_resume_name = str(d.get("links", ""))
	_wait_entry = str(d.get("dialogue_name", ""))
	_active = false
	_clear_choices()
	dialogue_paused.emit(_wait_entry)
	return true


## 外部状态变化：条件满足后先等玩家继续，保留当前物件描述可见。
func _on_state_changed(_var_name: String, _old_value, _new_value) -> void:
	if not _waiting or _wait_ready:
		return
	if GameState.evaluate_conditions(_wait_conditions):
		_wait_ready = true
		dialogue_wait_ready.emit(_wait_entry)


func _resume_from_wait() -> void:
	if not _waiting:
		return
	_waiting = false
	_wait_ready = false
	_active = true
	show()
	var resume_name := _wait_resume_name
	var entry := _wait_entry
	_wait_conditions = []
	_wait_resume_name = ""
	_wait_entry = ""
	dialogue_resumed.emit(entry)
	if resume_name.is_empty():
		stop_dialogue()
	else:
		_goto_name(resume_name)

# 结局节点：显示标题横幅、锁推进、发信号、记录结局并存档
func _show_ending(ending: Dictionary) -> void:
	var ending_id := str(ending.get("id", ""))
	$EndingBanner/EndingCenter/EndingTitle.text = str(ending.get("title", ""))
	$EndingBanner/EndingCenter/EndingSubtitle.text = str(ending.get("subtitle", ""))
	$EndingBanner.show()
	_dialogue_over = true
	dialogue_ended.emit(ending_id)
	GameState.record_ending(ending_id)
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
