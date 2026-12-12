class_name SkillTarget
extends RefCounted

## 目标描述符。2D Button、3D NPC 都通过 Callable 适配，检测器不关心具体节点类型。

var id := ""
var kind := ""
var enabled := true
var hit_callable: Callable = Callable()
var center_callable: Callable = Callable()
var highlight_callable: Callable = Callable()
var graph_callable: Callable = Callable()


func hit(screen_pos: Vector2) -> bool:
	return enabled and hit_callable.is_valid() and bool(hit_callable.call(screen_pos))


func center() -> Vector2:
	return center_callable.call() if center_callable.is_valid() else Vector2.ZERO


func set_highlight(on: bool) -> void:
	if highlight_callable.is_valid():
		highlight_callable.call(on)


func graph_for(skill_id: String) -> Dictionary:
	if not graph_callable.is_valid():
		return {}
	var g = graph_callable.call(skill_id)
	return g if g is Dictionary else {}
