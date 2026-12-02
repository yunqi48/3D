extends Node
class_name NPCInteract

## 挂在 NPC / 终端上，负责"该说哪一段"：
##   - met_flag 未设置 -> first_entry
##   - met_flag 已设置 -> repeat_entry
## 交互时调用 interact()（由 Area3D、射线、按键等触发）。
##
## 约定：met_flag 由第一次对话的**结尾节点**通过节点级 set 写入，
## 例如 ["flag","met_lin","set",true]，这样中途退出不会误判"已见过"。

@export var first_entry: String = ""
@export var repeat_entry: String = ""
## 是否已见过该 NPC 的变量名；留空则永远使用 repeat_entry
@export var met_flag: String = ""
## 对话面板；留空则自动找 group "dialogue_panel"
@export var panel_path: NodePath
## 非空时不再播 first_entry/repeat_entry，而是执行 Scenes.json 里的转场。
@export var transition_id: String = ""


func pick_entry() -> String:
	var entry := repeat_entry
	if not met_flag.is_empty() and not bool(GameState.vars.get(met_flag, false)):
		entry = first_entry
	if entry.is_empty():
		entry = first_entry
	if entry.is_empty():
		entry = repeat_entry
	return entry


func interact() -> bool:
	var panel := _panel()
	if panel == null:
		push_warning("NPCInteract: 找不到对话面板")
		return false
	if panel.has_method("is_active") and panel.is_active():
		return false
	if not transition_id.is_empty():
		var result: Dictionary = TransitionController.request(transition_id, panel)
		if not bool(result.get("ok", false)):
			push_warning("NPCInteract: 转场失败 %s: %s" % [transition_id, str(result.get("error", ""))])
			return false
		return true
	var entry := pick_entry()
	if entry.is_empty():
		push_warning("NPCInteract: first_entry / repeat_entry 都为空")
		return false
	return bool(panel.start_dialogue(entry))


func _panel() -> Node:
	if not panel_path.is_empty():
		return get_node_or_null(panel_path)
	return get_tree().get_first_node_in_group("dialogue_panel")
