class_name TransitionTrigger
extends Area3D

## 区域触发器：玩家进入区域时执行 Scenes.json 里的转场。
## 也可以由射线/NPC/按键手动调用 trigger()。

@export var transition_id: String = ""
@export var one_shot := true
@export var ignore_when_dialogue_active := true

var _fired := false


func _ready() -> void:
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)


func trigger() -> bool:
	if _fired or transition_id.is_empty():
		return false
	var panel = null
	if is_inside_tree():
		panel = get_tree().get_first_node_in_group("dialogue_panel")
	if ignore_when_dialogue_active and panel != null and panel.has_method("is_active") and panel.is_active():
		return false
	var result: Dictionary = TransitionController.request(transition_id, panel)
	if not bool(result.get("ok", false)):
		push_warning("[TransitionTrigger] 转场失败 %s: %s" % [transition_id, str(result.get("error", ""))])
		return false
	if one_shot:
		_fired = true
	return true


func _on_body_entered(_body: Node3D) -> void:
	trigger()
