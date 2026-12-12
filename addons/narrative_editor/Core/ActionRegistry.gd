class_name NarrativeActionRegistry
extends RefCounted

## 第一版动作元数据。数据结构仍沿用现有 set_flag 格式：
## {"type":"set_flag","kind":"bool|num|str","name":"变量","op":"set|add|toggle","value":...}
## 旧数据里的 "flag" 仍按 bool 处理。后续新增动作类型时，在这里登记参数和校验规则。

const KIND_OPS := {
	"bool": ["set", "toggle"],
	"flag": ["set", "toggle"],
	"num": ["set", "add"],
	"str": ["set"],
}

const SET_FLAG := "set_flag"
const CHANGE_TRANSITION := "change_transition"


static func ops_for(kind: String) -> Array:
	return KIND_OPS.get(kind, ["set"])


static func normalize_kind(kind: String) -> String:
	return "bool" if kind == "flag" else kind


static func default_value(kind: String):
	match normalize_kind(kind):
		"bool":
			return false
		"num":
			return 0
		_:
			return ""


static func normalize_set_flag(action: Dictionary) -> Dictionary:
	var kind := normalize_kind(str(action.get("kind", "bool")))
	if not KIND_OPS.has(kind):
		kind = "bool"
	var ops := ops_for(kind)
	var op := str(action.get("op", "set"))
	if not ops.has(op):
		op = ops[0]
	return {
		"type": SET_FLAG,
		"kind": kind,
		"name": str(action.get("name", "")),
		"op": op,
		"value": action.get("value", default_value(kind)),
	}


static func validate(action) -> Array:
	var issues: Array = []
	if not (action is Dictionary):
		return [_issue("error", "bad_action", "动作必须是对象")]
	var type := str(action.get("type", ""))
	if type.is_empty():
		return [_issue("error", "action_no_type", "动作缺少 type")]
	if type == CHANGE_TRANSITION:
		if str(action.get("transition_id", "")).strip_edges().is_empty():
			issues.append(_issue("error", "action_no_transition", "场景切换缺少 transition_id"))
		return issues
	if type != SET_FLAG:
		return issues
	var kind := normalize_kind(str(action.get("kind", "bool")))
	if not KIND_OPS.has(kind):
		issues.append(_issue("error", "bad_action_kind", "未知变量类型: " + kind))
	elif not ops_for(kind).has(str(action.get("op", "set"))):
		issues.append(_issue("error", "bad_action_op",
			"类型 %s 不支持操作 %s" % [kind, str(action.get("op", ""))]))
	if str(action.get("name", "")).strip_edges().is_empty():
		issues.append(_issue("error", "action_no_variable", "状态修改缺少变量名"))
	return issues


static func _issue(level: String, code: String, message: String) -> Dictionary:
	return {"level": level, "code": code, "message": message}
