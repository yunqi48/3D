class_name NarrativeValidationService
extends RefCounted

## 汇总场景 / 对话 / 物品 / 状态四类校验结果，给工作区统一显示。
## 各领域校验器仍保持独立；这里只做归一化和排序。


static func collect(scene_issues: Array, dialogue_issues: Array, interaction_issues: Array, state_issues: Array) -> Array:
	var out: Array = []
	_tag(scene_issues, "scene", out)
	_tag(dialogue_issues, "dialogue", out)
	_tag(interaction_issues, "interaction", out)
	_tag(state_issues, "state", out)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return _level_rank(str(a.get("level", "warning"))) < _level_rank(str(b.get("level", "warning"))))
	return out


static func _tag(items: Array, domain: String, out: Array) -> void:
	for item in items:
		if not (item is Dictionary):
			continue
		var copy: Dictionary = item.duplicate(true)
		copy["domain"] = domain
		out.append(copy)


static func _level_rank(level: String) -> int:
	return 0 if level == "error" else 1
