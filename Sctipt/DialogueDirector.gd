extends Node
class_name DialogueDirector

## 入口规则（按 tag 分组，从上到下取第一条匹配）：
##   tag        String  触发器名（NPC/区域 id）；留空则对所有 tag 生效
##   entry      String  要播放的 DialogueName
##   conditions Array   可选，GameState 条件数组（多条 AND），缺变量视为不满足
##   unset      Array   可选，列出的变量必须"从未设置过"才命中（用于首次见面）
## 状态变量读写统一走 GameState，规则文件只是"读"。

@export_file("*.json") var rules_path := "res://Text/DialogueEntries.json"
## 要调用的对话面板（主线里指向 Mainpanle）
@export var panel_path: NodePath
## 场景启动时自动触发的 tag；留空则不自动播放
@export var auto_start_tag := ""

var rules: Array = []

func _ready() -> void:
	var data = JsonHelper.read_json_file(rules_path)
	if data is Array:
		rules = data
	else:
		push_warning("DialogueDirector: 规则读取失败: " + rules_path)
	if not auto_start_tag.is_empty():
		call_deferred("start_for", auto_start_tag)

## 按 tag 选入口并播放
func start_for(tag: String) -> bool:
	var entry := pick_entry(tag)
	if entry.is_empty():
		push_warning("DialogueDirector: tag=%s 没有匹配的入口" % tag)
		return false
	var panel := get_node_or_null(panel_path)
	if panel == null or not panel.has_method("start_dialogue"):
		push_warning("DialogueDirector: 找不到对话面板: %s" % str(panel_path))
		return false
	return bool(panel.start_dialogue(entry))

## 只做选择，不播放
func pick_entry(tag: String) -> String:
	for rule in rules:
		if not (rule is Dictionary):
			continue
		if not tag.is_empty() and str(rule.get("tag", "")) != tag:
			continue
		if _matches(rule):
			return str(rule.get("entry", ""))
	return ""

func _matches(rule: Dictionary) -> bool:
	for var_name in rule.get("unset", []):
		if GameState.vars.has(str(var_name)):
			return false
	var conds = rule.get("conditions", [])
	if conds is Array and not conds.is_empty():
		return GameState.evaluate_conditions(conds)
	return true
