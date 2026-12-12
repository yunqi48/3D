class_name SkillTargetDetector
extends Node

## 已注册目标的命中检测。命中多个时取中心距离更小的目标，避免大背景抢焦点。

var _targets: Dictionary = {}
var _highlighted = null


func register(target) -> void:
	if target == null or str(target.id).is_empty():
		return
	_targets[str(target.id)] = target


func unregister(target_id: String) -> void:
	if _highlighted != null and _highlighted.id == target_id:
		_highlighted.set_highlight(false)
		_highlighted = null
	_targets.erase(target_id)


func clear() -> void:
	if _highlighted != null:
		_highlighted.set_highlight(false)
		_highlighted = null
	_targets.clear()


func detect(screen_pos: Vector2):
	var best = null
	var best_distance := INF
	for target in _targets.values():
		if not target.hit(screen_pos):
			continue
		var d: float = target.center().distance_to(screen_pos)
		if d < best_distance:
			best = target
			best_distance = d
	return best


func set_highlight(target) -> void:
	if _highlighted == target:
		return
	if _highlighted != null:
		_highlighted.set_highlight(false)
	_highlighted = target
	if _highlighted != null:
		_highlighted.set_highlight(true)


func target_count() -> int:
	return _targets.size()
