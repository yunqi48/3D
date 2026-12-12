extends Node

## 技能图执行器：接管 InteractionRunner 的技能图信号，把节点动作转发给场景适配器。
## UI 不能直接驱动 runner；所有技能图都经由 SkillManager → SkillExecutor。

signal finished(reason: String)

var _runner = null
var _started := false


func start(request: Dictionary) -> bool:
	if _runner != null:
		return false
	var adapter = SkillManager.get_scene_adapter()
	if adapter == null or not adapter.has_method("create_skill_runner"):
		return false
	_runner = adapter.create_skill_runner()
	if _runner == null or not is_instance_valid(_runner):
		_runner = null
		return false
	_started = false
	# 信号接线统一由 executor 负责；create_skill_runner 只负责创建并挂到场景上。
	_runner.show_text.connect(_on_show_text.bind(adapter))
	_runner.play_dialogue.connect(_on_play_dialogue.bind(adapter))
	if _runner.has_signal("play_dialogue_file"):
		_runner.play_dialogue_file.connect(_on_play_dialogue_file.bind(adapter))
	_runner.skill_check.connect(_on_skill_check)
	_runner.unlock_hotspot.connect(_on_unlock_hotspot.bind(adapter))
	_runner.change_transition.connect(_on_change_transition.bind(adapter))
	_runner.leave_scene.connect(_on_leave_scene.bind(adapter))
	_runner.terminated.connect(_on_terminated)

	var context: Dictionary = request.get("context", {})
	context["skill"] = str(request.get("skill", ""))
	context["target_id"] = str(request.get("target_id", ""))
	context["target_kind"] = str(request.get("target_kind", ""))
	var ok: bool = _runner.run_skill_graph(request.get("graph", {}), context)
	if not ok:
		_cleanup()
		return false
	_started = true
	return true


func cancel(reason: String) -> void:
	if _runner != null and is_instance_valid(_runner):
		_runner.cancel(reason)


func _on_terminated(run_id: int, reason: String) -> void:
	if _runner == null or not is_instance_valid(_runner):
		return
	if run_id != _runner.run_id:
		return
	var suppress := reason == "start_failed" and not _started
	_cleanup()
	if not suppress:
		finished.emit(reason)


func _cleanup() -> void:
	_started = false
	if _runner != null and is_instance_valid(_runner):
		_runner.queue_free()
	_runner = null


func _on_show_text(text: String, adapter) -> void:
	if adapter.has_method("show_skill_text"):
		adapter.show_skill_text(text)


func _on_play_dialogue(entry: String, adapter) -> void:
	if adapter.has_method("play_skill_dialogue"):
		adapter.play_skill_dialogue(entry, "", _on_dialogue_done, _on_dialogue_cancelled)


func _on_play_dialogue_file(path: String, entry: String, adapter) -> void:
	if adapter.has_method("play_skill_dialogue"):
		adapter.play_skill_dialogue(entry, path, _on_dialogue_done, _on_dialogue_cancelled)


func _on_dialogue_done() -> void:
	if _runner != null and is_instance_valid(_runner):
		_runner.resume_dialogue()


func _on_dialogue_cancelled() -> void:
	cancel("dialogue_cancelled")


func _on_skill_check(skill: String, difficulty: String) -> void:
	if _runner != null and is_instance_valid(_runner):
		SkillManager.present_check(_runner, skill, difficulty)


func _on_unlock_hotspot(hotspot_id: String, adapter) -> void:
	if adapter.has_method("unlock_skill_hotspot"):
		adapter.unlock_skill_hotspot(hotspot_id)


func _on_change_transition(transition_id: String, adapter) -> void:
	if adapter.has_method("run_skill_transition"):
		adapter.run_skill_transition(transition_id)


func _on_leave_scene(adapter) -> void:
	if adapter.has_method("leave_skill_scene"):
		adapter.leave_skill_scene()
