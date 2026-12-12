extends Node

## 房间级自由探索会话（事件驱动）。
##
## - 进入后主线暂停，房间保持可交互，不显示“结束探索”按钮；
## - 出口 = 条件 + 目标对话；条件在探索期间从 false 变 true 时立即触发
##   exit_triggered，由房间宿主播放目标对话；
## - 对话自然结束后回到 EXPLORING，继续等待下一个出口；
## - 启动时已经满足的带条件出口会被标记为基线，不重复播放（避免读档/二次进入时刷屏）；
## - 场景/章节切换、结局、房间销毁时 force_end，不产生出口。
##
## 兼容保留旧的 request_end/choose_exit 主动结算 API（测试或特殊房间使用），
## 常规玩法不再需要它。

enum State { IDLE, EXPLORING, DIALOGUE, RESOLVING, ENDED }

signal started(session_id: int)
signal exits_changed(session_id: int, exits: Array)
## 自动探索：条件满足，立即请求房间播放 exit 对应的目标对话。
signal exit_triggered(session_id: int, exit_id: String, target_link: String)
signal dialogue_suspended(session_id: int, dialogue_session_id: int)
signal dialogue_resumed(session_id: int)
## 旧的主动结算：多出口时请求 UI 选择（自动探索不会发出）。
signal choice_required(session_id: int, options: Array)
signal resolved(session_id: int, exit_id: String, target_link: String, reason: String)
signal ended(session_id: int, reason: String)
signal config_error(session_id: int, message: String)

var session_id: int = 0
var context: Dictionary = {}
var state: int = State.IDLE
var eligible_exits: Array = []
var active_dialogue_session_id: int = 0
## true：条件满足立即触发对话；false：保留旧的“主动结束再选择”行为。
var auto_trigger := false

var _panel = null
var _unlocked_provider: Callable = Callable()
var _can_end_provider: Callable = Callable()
var _ended := false
var _choice_in_progress := false
var _connected := false
## 自动探索：等待触发的出口 id（条件满足且尚未播放）。
var _pending_exit_ids: Array = []
## 自动探索：本次会话已经播放/基线跳过的出口 id。
var _consumed_exits: Dictionary = {}
var _triggering := false


func start(ctx: Dictionary, panel = null, unlocked_provider: Callable = Callable(), can_end_provider: Callable = Callable()) -> bool:
	if state != State.IDLE:
		return false
	context = ctx.duplicate(true)
	session_id = int(context.get("exploration_id", 0))
	auto_trigger = bool(context.get("auto_trigger", false))
	_panel = panel
	_unlocked_provider = unlocked_provider
	_can_end_provider = can_end_provider
	state = State.EXPLORING
	_connect_signals()
	# 首次评估：带条件且已满足的出口只登记基线；无条件出口进入即触发。
	_reevaluate_exits(true)
	started.emit(session_id)
	if not auto_trigger and str(context.get("default_link", "")).strip_edges().is_empty():
		push_error("[RoomExploration] 探索节点缺少 default_link: " + str(context.get("node_name", "")))
		config_error.emit(session_id, "探索节点缺少默认剧情（default_link）")
	return true


func stop() -> void:
	force_end("stopped")


## 玩家主动结束探索。
func request_end() -> void:
	if state != State.EXPLORING or _ended:
		return
	if _can_end_provider.is_valid() and not bool(_can_end_provider.call()):
		return
	_reevaluate_exits()
	if eligible_exits.is_empty():
		_resolve_default("default")
		return
	if eligible_exits.size() == 1:
		_resolve_exit(eligible_exits[0], "single")
		return
	state = State.RESOLVING
	_choice_in_progress = false
	choice_required.emit(session_id, _options())


## 玩家从选择界面选择一个出口；必须二次验证条件。
func choose_exit(exit_id: String) -> void:
	if state != State.RESOLVING or _ended or _choice_in_progress:
		return
	_choice_in_progress = true
	var exit := _find_exit_if_satisfied(exit_id)
	if exit.is_empty():
		_choice_in_progress = false
		_reevaluate_exits()
		return
	_resolve_exit(exit, "chosen")


## 关闭选择界面，继续探索。
func cancel_choice() -> void:
	if state != State.RESOLVING or _ended:
		return
	state = State.EXPLORING
	_choice_in_progress = false
	exits_changed.emit(session_id, eligible_exits.duplicate(true))


## 场景/章节切换、房间销毁、结局等强制结束；不产生探索出口。
func force_end(reason: String) -> void:
	if _ended:
		return
	_ended = true
	state = State.ENDED
	_pending_exit_ids.clear()
	_disconnect_signals()
	ended.emit(session_id, reason)


## 房间热点解锁/可见性变化后调用，触发重新评估。
func notify_room_state_changed() -> void:
	if _ended:
		return
	_reevaluate_exits()


func current_exits() -> Array:
	return eligible_exits.duplicate(true)


func is_exploring() -> bool:
	return state == State.EXPLORING and not _ended


func is_dialogue_active() -> bool:
	return state == State.DIALOGUE and not _ended


func is_resolving() -> bool:
	return state == State.RESOLVING and not _ended


func is_ended() -> bool:
	return _ended


func is_input_blocked() -> bool:
	return _ended or state == State.DIALOGUE or state == State.RESOLVING


# ---------- 独立对话 ----------

func _on_dialogue_started(dialogue_session_id: int, _entry: String) -> void:
	if _ended:
		return
	if dialogue_session_id == int(context.get("source_dialogue_session_id", -1)):
		return
	if state == State.ENDED:
		return
	active_dialogue_session_id = dialogue_session_id
	state = State.DIALOGUE
	dialogue_suspended.emit(session_id, dialogue_session_id)


func _on_dialogue_terminated(dialogue_session_id: int, reason: String) -> void:
	if _ended:
		return
	if dialogue_session_id != active_dialogue_session_id:
		return
	active_dialogue_session_id = 0
	if reason in ["natural", "interrupted", "start_failed"]:
		state = State.EXPLORING
		dialogue_resumed.emit(session_id)
		_reevaluate_exits()
	elif reason in ["ending", "transition"]:
		force_end("dialogue_" + reason)


# ---------- 状态变化 ----------

func _on_state_changed(_var_name: String, _old_value, _new_value) -> void:
	if _ended:
		return
	_reevaluate_exits()


func _on_check_resolved(_result: Dictionary) -> void:
	if _ended:
		return
	_reevaluate_exits()


func _on_sheet_changed() -> void:
	if _ended:
		return
	_reevaluate_exits()


# ---------- 评估/解析 ----------

func _reevaluate_exits(is_initial := false) -> void:
	if _ended:
		return
	var new_exits := _compute_eligible()
	var changed: bool = new_exits != eligible_exits
	eligible_exits = new_exits
	if changed:
		exits_changed.emit(session_id, eligible_exits.duplicate(true))
	if auto_trigger:
		_track_pending_exits(is_initial)
		_try_auto_trigger()
	if state == State.RESOLVING:
		if eligible_exits.is_empty():
			_resolve_default("all_invalid")
		else:
			choice_required.emit(session_id, _options())


## 自动探索：把新满足的出口加入待触发队列。
## 首次评估时，带条件的既有出口只登记为基线（不重播）；无条件出口视为“进入即触发”。
func _track_pending_exits(is_initial: bool) -> void:
	for exit in eligible_exits:
		if not (exit is Dictionary):
			continue
		var exit_id := str(exit.get("id", ""))
		if exit_id.is_empty() or _consumed_exits.has(exit_id):
			continue
		if is_initial and _exit_has_conditions(exit):
			_consumed_exits[exit_id] = true
			continue
		if not _pending_exit_ids.has(exit_id):
			_pending_exit_ids.append(exit_id)


func _exit_has_conditions(exit: Dictionary) -> bool:
	var conds = exit.get("if", [])
	return conds is Array and not conds.is_empty()


## 自动探索：条件满足且房间允许操作时，立即请求播放第一段待触发对话。
func _try_auto_trigger() -> void:
	if not auto_trigger or _ended or _triggering:
		return
	if state != State.EXPLORING:
		return
	if _can_end_provider.is_valid() and not bool(_can_end_provider.call()):
		return
	while not _pending_exit_ids.is_empty():
		var exit_id := str(_pending_exit_ids.pop_front())
		var exit := _find_exit_if_satisfied(exit_id)
		if exit.is_empty():
			# 条件已经失效；之后再次满足时会被重新加入队列。
			continue
		var link := str(exit.get("links", "")).strip_edges()
		_consumed_exits[exit_id] = true
		if link.is_empty():
			config_error.emit(session_id, "探索出口 %s 缺少目标剧情（links）" % exit_id)
			continue
		_triggering = true
		# 先进入 DIALOGUE，避免触发到对话真正开始之间的空档可以继续点房间。
		state = State.DIALOGUE
		exit_triggered.emit(session_id, exit_id, link)
		_triggering = false
		Debug.narrative("explore", "auto trigger id=%s exit=%s link=%s" % [session_id, exit_id, link])
		# 目标对话可能在 start_dialogue 内同步结束（空节点），此时继续处理下一个待触发出口。
		if state == State.EXPLORING and not _pending_exit_ids.is_empty():
			_try_auto_trigger()
		return


## 房间启动目标对话失败时调用：回到探索，避免卡在 DIALOGUE。
func trigger_failed(exit_id: String) -> void:
	if _ended:
		return
	if active_dialogue_session_id != 0 or state != State.DIALOGUE:
		return
	Debug.narrative("explore", "auto trigger failed id=%s exit=%s" % [session_id, exit_id])
	state = State.EXPLORING
	_reevaluate_exits()


func _compute_eligible() -> Array:
	var out: Array = []
	var cond_context := _condition_context()
	for exit in context.get("exits", []):
		if not (exit is Dictionary):
			continue
		if GameState.evaluate_conditions(exit.get("if", []), cond_context):
			out.append(exit.duplicate(true))
	return out


func _find_exit_if_satisfied(exit_id: String) -> Dictionary:
	var cond_context := _condition_context()
	for exit in context.get("exits", []):
		if not (exit is Dictionary):
			continue
		if str(exit.get("id", "")) != exit_id:
			continue
		if GameState.evaluate_conditions(exit.get("if", []), cond_context):
			return exit.duplicate(true)
		return {}
	return {}


func _condition_context() -> Dictionary:
	if _unlocked_provider.is_valid():
		var unlocked = _unlocked_provider.call()
		if unlocked is Dictionary:
			return {"unlocked": unlocked}
	return {}


func _options() -> Array:
	var out: Array = []
	for exit in eligible_exits:
		if exit is Dictionary:
			out.append({
				"id": str(exit.get("id", "")),
				"label": str(exit.get("label", exit.get("id", ""))),
				"links": str(exit.get("links", "")),
			})
	return out


func _resolve_default(reason: String) -> void:
	var link := str(context.get("default_link", "")).strip_edges()
	if link.is_empty():
		push_error("[RoomExploration] 没有可用出口且缺少 default_link: " + str(context.get("node_name", "")))
		config_error.emit(session_id, "没有可用出口，且缺少默认剧情（default_link）")
		if state == State.RESOLVING:
			state = State.EXPLORING
			_choice_in_progress = false
			exits_changed.emit(session_id, eligible_exits.duplicate(true))
		return
	_resolve_exit({"id": "", "label": "", "links": link}, reason)


func _resolve_exit(exit: Dictionary, reason: String) -> void:
	if _ended:
		return
	_ended = true
	state = State.ENDED
	_pending_exit_ids.clear()
	_disconnect_signals()
	var exit_id := str(exit.get("id", ""))
	var link := str(exit.get("links", ""))
	resolved.emit(session_id, exit_id, link, reason)
	ended.emit(session_id, "resolved")


# ---------- 连接 ----------

func _connect_signals() -> void:
	if _connected:
		return
	_connected = true
	if not GameState.state_changed.is_connected(_on_state_changed):
		GameState.state_changed.connect(_on_state_changed)
	if not GameState.check_resolved.is_connected(_on_check_resolved):
		GameState.check_resolved.connect(_on_check_resolved)
	if not GameState.sheet_changed.is_connected(_on_sheet_changed):
		GameState.sheet_changed.connect(_on_sheet_changed)
	if _panel != null and _panel.has_signal("dialogue_session_started"):
		if not _panel.dialogue_session_started.is_connected(_on_dialogue_started):
			_panel.dialogue_session_started.connect(_on_dialogue_started)
	if _panel != null and _panel.has_signal("dialogue_terminated"):
		if not _panel.dialogue_terminated.is_connected(_on_dialogue_terminated):
			_panel.dialogue_terminated.connect(_on_dialogue_terminated)


func _disconnect_signals() -> void:
	if not _connected:
		return
	_connected = false
	if GameState.state_changed.is_connected(_on_state_changed):
		GameState.state_changed.disconnect(_on_state_changed)
	if GameState.check_resolved.is_connected(_on_check_resolved):
		GameState.check_resolved.disconnect(_on_check_resolved)
	if GameState.sheet_changed.is_connected(_on_sheet_changed):
		GameState.sheet_changed.disconnect(_on_sheet_changed)
	if _panel != null and _panel.has_signal("dialogue_session_started"):
		if _panel.dialogue_session_started.is_connected(_on_dialogue_started):
			_panel.dialogue_session_started.disconnect(_on_dialogue_started)
	if _panel != null and _panel.has_signal("dialogue_terminated"):
		if _panel.dialogue_terminated.is_connected(_on_dialogue_terminated):
			_panel.dialogue_terminated.disconnect(_on_dialogue_terminated)
