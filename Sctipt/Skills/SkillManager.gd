extends Node

## 全局技能鉴定系统（autoload 单例）。
## 统一管理技能配置、状态机、资源扣除、目标注册、执行器、对话检定入口和唯一的检定结果卡。
## UI 只能调用 request_execute()；场景通过适配器注册对话桥接与目标。

const ExecutorScript := preload("res://Sctipt/Skills/SkillExecutor.gd")
const CheckPopupScript := preload("res://Dode/CheckPopup.gd")

enum State { IDLE, DRAGGING, EXECUTING, CANCELLING }

signal state_changed(state: int)
signal execution_started(skill_id: String, target_id: String)
signal execution_finished(skill_id: String, target_id: String, reason: String)
signal execution_failed(skill_id: String, reason: String)

var state := State.IDLE
var _adapter = null
var _test_adapter = null
var _target_detector: SkillTargetDetector
var _executor
var _current_skill := ""
var _current_target = null
var _paid := false
var _check_popup = null
var _toolbar = null
var _pending_check: Dictionary = {}
var _runtime_ready := false


func _ready() -> void:
	_ensure_runtime()


## 幂等初始化：--script 测试模式下 autoload 的 _ready 可能不会执行，公共入口会兜底调用。
func _ensure_runtime() -> void:
	if _runtime_ready:
		return
	_runtime_ready = true
	_target_detector = SkillTargetDetector.new()
	_target_detector.name = "SkillTargetDetector"
	add_child(_target_detector)

	_executor = ExecutorScript.new()
	_executor.name = "SkillExecutor"
	add_child(_executor)
	_executor.finished.connect(_on_executor_finished)

	InputManager.ui_open_gate = func() -> bool: return can_open_toolbar()
	TransitionController.transition_started.connect(_on_transition_started)

	var check_layer := CanvasLayer.new()
	check_layer.name = "SkillCheckLayer"
	check_layer.layer = 110
	add_child(check_layer)
	_check_popup = CheckPopupScript.new()
	check_layer.add_child(_check_popup)
	_check_popup.dismissed.connect(_on_check_dismissed)

	var ui_layer := CanvasLayer.new()
	ui_layer.name = "SkillUILayer"
	ui_layer.layer = 100
	add_child(ui_layer)
	_toolbar = preload("res://Dode/SkillToolbar.gd").new()
	ui_layer.add_child(_toolbar)


# ===== 场景适配器 / 目标注册 =====

func register_scene_adapter(adapter) -> void:
	_adapter = adapter


func unregister_scene_adapter(adapter) -> void:
	if _adapter != adapter:
		return
	cancel_current("scene_unregistered")
	clear_targets()
	_adapter = null


func get_scene_adapter():
	return _test_adapter if _test_adapter != null else _adapter


func register_target(target) -> void:
	_ensure_runtime()
	if _target_detector != null:
		_target_detector.register(target)


func unregister_target(target_id: String) -> void:
	_ensure_runtime()
	if _target_detector != null:
		_target_detector.unregister(target_id)


func clear_targets() -> void:
	_ensure_runtime()
	if _target_detector != null:
		_target_detector.clear()


func get_detector():
	_ensure_runtime()
	return _target_detector


func detect_target(screen_pos: Vector2):
	_ensure_runtime()
	return _target_detector.detect(screen_pos) if _target_detector != null else null


# ===== 状态查询 =====

func is_busy() -> bool:
	return state != State.IDLE


func get_state() -> int:
	return state


func is_input_blocked() -> bool:
	return state != State.IDLE or has_pending_check()


## Tab 打开技能栏前的闸门。
func can_open_toolbar() -> bool:
	_ensure_runtime()
	if state != State.IDLE:
		return false
	if is_inside_tree() and get_tree() != null and get_tree().paused:
		return false
	var adapter = get_scene_adapter()
	if adapter == null:
		return false
	if adapter.has_method("is_skill_blocked") and bool(adapter.is_skill_blocked()):
		return false
	var panel = adapter.get_dialogue_panel() if adapter.has_method("get_dialogue_panel") else null
	if panel != null and is_instance_valid(panel):
		if panel.has_method("is_active") and bool(panel.is_active()):
			return false
		if panel.has_method("is_waiting") and bool(panel.is_waiting()):
			return false
	if TransitionController.is_transitioning():
		return false
	return true


# ===== 执行入口 =====

func request_execute(skill_id: String, target = null) -> bool:
	_ensure_runtime()
	if state != State.IDLE:
		return false
	if SkillConfig.get_skill(skill_id).is_empty():
		execution_failed.emit(skill_id, "unknown_skill")
		return false
	var mode := SkillConfig.mode(skill_id)
	var kind := _target_kind(target)
	if mode == "drag" and (target == null or not SkillConfig.accepts_target(skill_id, kind)):
		execution_failed.emit(skill_id, "invalid_target")
		return false
	var graph := _resolve_graph(skill_id, target)
	if graph.is_empty():
		execution_failed.emit(skill_id, "missing_graph")
		return false
	var sheet = CharacterDB.active_sheet()
	if sheet == null:
		execution_failed.emit(skill_id, "no_sheet")
		return false
	var cost := SkillConfig.cost(skill_id)
	var resource := str(cost.get("resource", ""))
	var amount := int(cost.get("amount", 0))
	if not resource.is_empty() and amount > 0 and sheet.resource_value(resource) < amount:
		execution_failed.emit(skill_id, "insufficient_resource")
		return false

	# 先占住互斥：runner 可能在 start() 内同步发出 skill_check。
	_current_skill = skill_id
	_current_target = target
	_paid = false
	state = State.EXECUTING
	state_changed.emit(state)
	if _adapter != null and _adapter.has_method("set_skill_lock"):
		_adapter.set_skill_lock(true)

	var adapter = get_scene_adapter()
	var context := {
		"vars": GameState.vars,
		"sheet": sheet,
		"unlocked": {},
	}
	if adapter != null and adapter.has_method("get_skill_context"):
		var extra = adapter.get_skill_context()
		if extra is Dictionary:
			for key in extra:
				context[key] = extra[key]
	context["skill"] = skill_id
	context["target_id"] = _target_id(target)
	context["target_kind"] = kind

	var request := {
		"skill": skill_id,
		"graph": graph,
		"target_id": _target_id(target),
		"target_kind": kind,
		"context": context,
	}
	if _executor == null or not _executor.start(request):
		if _adapter != null and _adapter.has_method("set_skill_lock"):
			_adapter.set_skill_lock(false)
		state = State.IDLE
		_current_skill = ""
		_current_target = null
		state_changed.emit(state)
		execution_failed.emit(skill_id, "start_failed")
		return false

	# runner 已接受请求：此时扣费；之后失败/取消/场景切换都不退款。
	if not resource.is_empty() and amount > 0:
		if not sheet.spend_resource(resource, amount):
			cancel_current("resource_race")
			return false
		if not CharacterDB.save_runtime():
			push_warning("[SkillManager] 资源已扣除，但运行时存档写入失败: " + resource)
		Debug.narrative("state", "skill_cost %s %s %d" % [skill_id, resource, amount])
		_paid = state != State.IDLE
	execution_started.emit(skill_id, _target_id(target))
	return true


func cancel_current(reason := "cancelled") -> void:
	if state != State.EXECUTING and state != State.CANCELLING:
		return
	state = State.CANCELLING
	state_changed.emit(state)
	if _executor != null:
		_executor.cancel(reason)
	# runner 有效时，terminated → finished 会同步把状态复位；否则强制收尾。
	if state == State.CANCELLING:
		_on_executor_finished(reason)


func _on_executor_finished(reason: String) -> void:
	var skill_id := _current_skill
	var target_id := _target_id(_current_target)
	state = State.IDLE
	_paid = false
	if _adapter != null and _adapter.has_method("set_skill_lock"):
		_adapter.set_skill_lock(false)
	clear_pending_check()
	_current_skill = ""
	_current_target = null
	state_changed.emit(state)
	execution_finished.emit(skill_id, target_id, reason)


func _resolve_graph(skill_id: String, target) -> Dictionary:
	if target != null:
		var graph = target.graph_for(skill_id)
		if graph is Dictionary and not graph.is_empty():
			return graph
	var graph_id := SkillConfig.default_graph_id(skill_id)
	if graph_id.is_empty():
		return {}
	var adapter = get_scene_adapter()
	if adapter != null and adapter.has_method("get_skill_graph"):
		var graph = adapter.get_skill_graph(graph_id)
		if graph is Dictionary:
			return graph
	return {}


func _target_id(target) -> String:
	return "" if target == null else str(target.id)


func _target_kind(target) -> String:
	return "" if target == null else str(target.kind)


func _on_transition_started(_transition_id: String) -> void:
	cancel_current("scene_changed")
	clear_pending_check()
	clear_targets()
	if _toolbar != null and is_instance_valid(_toolbar):
		_toolbar.hide()


# ===== 唯一的检定入口与结果卡 =====

## 所有检定的唯一入口。on_resolved(success: bool) 在玩家关闭结果卡后执行。
func request_check(skill: String, difficulty: String, bonus := 0, penalty := 0, on_resolved: Callable = Callable()) -> bool:
	_ensure_runtime()
	if not _pending_check.is_empty():
		# 同一时间只允许一个结果卡；仍回调 false，避免 runner/对话卡死。
		if on_resolved.is_valid():
			on_resolved.call(false)
		return true
	var result := GameState.roll_check(skill, difficulty, bonus, penalty)
	if result.has("error"):
		if on_resolved.is_valid():
			on_resolved.call(false)
		return true
	_pending_check = {
		"callback": on_resolved,
		"result": result,
	}
	if _check_popup != null:
		_check_popup.show_result(result)
	return true


func _on_check_dismissed() -> void:
	var pending := _pending_check
	_pending_check = {}
	var result: Dictionary = pending.get("result", {})
	var callback: Callable = pending.get("callback", Callable())
	if callback.is_valid():
		callback.call(bool(result.get("success", false)))


## 场景切换、runner 被取消、对话会话被替换时调用：丢弃未完成的结果卡。
func clear_pending_check() -> void:
	_pending_check = {}
	if _check_popup != null:
		_check_popup.hide()


## InteractionRunner 的 skill_check 节点专用包装。
func present_check(runner, skill: String, difficulty: String, bonus := 0, penalty := 0) -> void:
	if runner == null or not is_instance_valid(runner):
		return
	request_check(skill, difficulty, bonus, penalty, func(success: bool) -> void:
		if runner != null and is_instance_valid(runner) and runner.has_method("resume_check"):
			runner.resume_check(success))


func has_pending_check() -> bool:
	return not _pending_check.is_empty()


func force_resolve_check_for_test(success: bool) -> void:
	var pending := _pending_check
	_pending_check = {}
	var callback: Callable = pending.get("callback", Callable())
	if callback.is_valid():
		callback.call(success)


# ===== 测试辅助（生产路径不要调用） =====

func set_test_target(target) -> void:
	clear_targets()
	if target != null:
		register_target(target)


func set_test_adapter(adapter) -> void:
	_test_adapter = adapter


func reset_for_test() -> void:
	_ensure_runtime()
	if _executor != null:
		_executor.cancel("test_reset")
	state = State.IDLE
	_current_skill = ""
	_current_target = null
	_paid = false
	_test_adapter = null
	clear_pending_check()
	clear_targets()
