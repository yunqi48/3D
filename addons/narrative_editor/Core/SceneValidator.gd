class_name NarrativeSceneValidator
extends RefCounted

## 项目级场景校验：场景 ID、入口对话、对话文件、转场目标。
## issue 结构与旧 DialogueValidator 保持一致：level / code / scene_id / message。

const JSON_SERVICE := preload("res://addons/narrative_editor/Core/JsonService.gd")


static func validate(db) -> Array:
	var issues: Array = []
	var seen_ids: Dictionary = {}
	var seen_entries: Dictionary = {}
	var file_cache: Dictionary = {}

	if db.start_node().is_empty():
		_add(issues, "error", "missing_start", "", "缺少开始节点")
	if db.end_node().is_empty():
		_add(issues, "error", "missing_end", "", "缺少结束节点")
	if db.scenes.is_empty():
		_add(issues, "warning", "no_scenes", "", "项目还没有任何场景")
		return issues

	for scene in db.scenes:
		if not (scene is Dictionary):
			continue
		var scene_id := str(scene.get("scene_id", ""))
		var scene_name := str(scene.get("name", ""))
		if scene_id.is_empty():
			_add(issues, "error", "empty_scene_id", "", "场景缺少 scene_id")
			continue
		if seen_ids.has(scene_id):
			_add(issues, "error", "duplicate_scene_id", scene_id, "scene_id 重复: " + scene_id)
		else:
			seen_ids[scene_id] = true
		if scene_name.strip_edges().is_empty():
			_add(issues, "warning", "empty_scene_name", scene_id, "场景名称为空")

		var entry := str(scene.get("entry_dialogue_id", "")).strip_edges()
		if entry.is_empty():
			_add(issues, "warning", "no_entry_dialogue", scene_id, "场景没有设置入口对话")
		elif seen_entries.has(entry):
			_add(issues, "warning", "duplicate_entry_dialogue", scene_id,
				"入口对话 %s 也被场景 %s 使用" % [entry, seen_entries[entry]])
		else:
			seen_entries[entry] = scene_id

		var files = scene.get("files", {})
		var dialogue_file := ""
		if files is Dictionary:
			dialogue_file = str(files.get("dialogue", "")).strip_edges()
		if dialogue_file.is_empty():
			_add(issues, "warning", "no_dialogue_file", scene_id, "场景没有关联对话文件")
			continue
		if not FileAccess.file_exists(dialogue_file):
			_add(issues, "error", "dialogue_file_missing", scene_id, "对话文件不存在: " + dialogue_file)
			continue
		if not file_cache.has(dialogue_file):
			file_cache[dialogue_file] = JSON_SERVICE.read_file(dialogue_file)
		var dialogue_data = file_cache[dialogue_file]
		if not (dialogue_data is Array):
			_add(issues, "error", "dialogue_file_invalid", scene_id, "对话文件不是数组: " + dialogue_file)
			continue
		if not entry.is_empty() and not _has_entry(dialogue_data, entry):
			_add(issues, "error", "entry_missing", scene_id,
				"入口对话 %s 不在 %s 中" % [entry, dialogue_file])

	for item in db.transitions:
		if not (item is Dictionary):
			continue
		var from_id := str(item.get("from", ""))
		var to_id := str(item.get("to", ""))
		var target_type := str(item.get("target_type", "chapter"))
		if not db.has_graph_node(from_id):
			_add(issues, "error", "transition_from_missing", from_id, "转场起点不存在: " + from_id)
		# chapter / both 必须有可解析的剧情目标；scene 只切 Godot 场景，to 可留空。
		if target_type == "scene":
			if not to_id.is_empty() and not db.has_graph_node(to_id):
				_add(issues, "error", "transition_to_missing", to_id, "转场目标不存在: " + to_id)
		elif not db.has_graph_node(to_id):
			_add(issues, "error", "transition_to_missing", to_id, "转场目标不存在: " + to_id)
		if from_id == "__end__":
			_add(issues, "error", "end_has_exit", from_id, "结束节点不能有出口转场")
		if to_id == "__start__":
			_add(issues, "error", "start_has_entrance", to_id, "开始节点不能有入口转场")
		if from_id == to_id and not from_id.is_empty():
			_add(issues, "warning", "self_transition", from_id, "转场指向自己: " + from_id)
		if not ["chapter", "scene", "both"].has(target_type):
			_add(issues, "error", "bad_target_type", from_id,
				"转场 %s 的 target_type 非法: %s" % [from_id, target_type])
		var target_scene := str(item.get("target_scene_path", "")).strip_edges()
		if target_type in ["scene", "both"]:
			if target_scene.is_empty():
				_add(issues, "error", "missing_target_scene", from_id,
					"转场 %s 需要 target_scene_path" % from_id)
			elif not ResourceLoader.exists(target_scene):
				_add(issues, "error", "target_scene_file_missing", from_id,
					"转场 %s 的 Godot 场景不存在: %s" % [from_id, target_scene])
		var tid := str(item.get("transition_id", "")).strip_edges()
		if not tid.is_empty() and _transition_id_duplicated(db, tid):
			_add(issues, "error", "duplicate_transition_id", from_id,
				"转场 ID 重复: " + tid)

	return issues


static func _transition_id_duplicated(db, id: String) -> bool:
	var count := 0
	for item in db.transitions:
		if item is Dictionary and str(item.get("transition_id", "")) == id:
			count += 1
	return count > 1


static func _has_entry(dialogue_data: Array, entry: String) -> bool:
	for item in dialogue_data:
		if item is Dictionary and str(item.get("DialogueName", "")) == entry:
			return true
	return false


static func _add(issues: Array, level: String, code: String, scene_id: String, message: String) -> void:
	issues.append({
		"level": level,
		"code": code,
		"scene_id": scene_id,
		"message": message,
	})
