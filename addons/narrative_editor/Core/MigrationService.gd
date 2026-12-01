class_name NarrativeMigrationService
extends RefCounted

## M6 数据迁移与兼容检查。
## 采用兼容迁移：不拆现有对话文件；补齐 Scenes.json 场景、状态文件路径和变量定义。
## apply=false 时只在传入的数据库副本上演练，不写任何文件。

const STATE_DB := preload("res://addons/narrative_editor/Core/StateDatabase.gd")
const SCENE_VALIDATOR := preload("res://addons/narrative_editor/Core/SceneValidator.gd")
const STATE_VALIDATOR := preload("res://addons/narrative_editor/Core/StateValidator.gd")
const JSON_SERVICE := preload("res://addons/narrative_editor/Core/JsonService.gd")
const JSON_HELPER := preload("res://Text/JsonHelper.gd")

const DIALOGUE_SOURCES: Array[String] = [
	"res://Text/Text.json",
	"res://Text/Accidental discharge of firearms.json",
	"res://Text/Accidental home.json",
]

const BACKUP_ROOT := "res://Text/Backups"


static func default_backup_root() -> String:
	return BACKUP_ROOT


static func migrate(db, sources: Array = [], backup_root := "", apply := true) -> Dictionary:
	var report := {
		"applied": apply,
		"backup_dir": "",
		"added_scenes": 0,
		"assigned_state_paths": 0,
		"added_variables": 0,
		"state_files_created": [],
		"scene_issues": [],
		"state_issues": [],
		"runtime_issues": [],
		"error": "",
	}

	if apply and not backup_root.strip_edges().is_empty():
		var backup_dir := backup(db, backup_root)
		report["backup_dir"] = backup_dir
		if backup_dir.is_empty():
			report["error"] = "backup_failed"
			return report

	var list: Array = sources if not sources.is_empty() else DIALOGUE_SOURCES
	report["added_scenes"] = db.import_missing_from_sources(list)

	for scene in db.scenes:
		if not (scene is Dictionary):
			continue
		var scene_id := str(scene.get("scene_id", ""))
		var files = scene.get("files", {})
		if not (files is Dictionary):
			files = {}
			scene["files"] = files
		var states_path := str(files.get("states", "")).strip_edges()
		if states_path.is_empty():
			states_path = STATE_DB.default_scene_path(scene_id)
			files["states"] = states_path
			db.dirty = true
			report["assigned_state_paths"] = int(report["assigned_state_paths"]) + 1

		var existed := FileAccess.file_exists(states_path)
		var state_db = STATE_DB.new()
		state_db.load_for_scene(scene_id, states_path)
		var added: int = state_db.import_missing_from_sources(
			str(files.get("dialogue", "")),
			str(files.get("interactions", "")))
		report["added_variables"] = int(report["added_variables"]) + added
		if added > 0 or not existed:
			state_db.dirty_scene = true
		if apply and (added > 0 or not existed):
			if state_db.save():
				if not existed and not (report["state_files_created"] as Array).has(states_path):
					report["state_files_created"].append(states_path)
		for issue in STATE_VALIDATOR.validate(state_db, state_db.refs):
			var copy: Dictionary = issue.duplicate(true)
			copy["scene_id"] = scene_id
			report["state_issues"].append(copy)

	if apply and db.dirty:
		db.save()

	report["scene_issues"] = SCENE_VALIDATOR.validate(db)
	report["runtime_issues"] = runtime_check(db)

	if apply and not str(report["backup_dir"]).is_empty():
		_write_report(report)

	return report


## 用运行时实际使用的 JsonHelper 再读一遍文件，确认游戏侧能加载。
static func runtime_check(db) -> Array:
	var issues: Array = []
	for scene in db.scenes:
		if not (scene is Dictionary):
			continue
		var scene_id := str(scene.get("scene_id", ""))
		var files = scene.get("files", {})
		if not (files is Dictionary):
			_add(issues, "error", "runtime_no_files", scene_id, "场景没有 files")
			continue
		var dialogue_path := str(files.get("dialogue", "")).strip_edges()
		var entry := str(scene.get("entry_dialogue_id", "")).strip_edges()
		if dialogue_path.is_empty():
			_add(issues, "warning", "runtime_no_dialogue", scene_id, "场景没有对话文件")
		elif not FileAccess.file_exists(dialogue_path):
			_add(issues, "error", "runtime_dialogue_missing", scene_id, "对话文件不存在: " + dialogue_path)
		else:
			var data = JSON_HELPER.read_json_file(dialogue_path)
			if not (data is Array):
				_add(issues, "error", "runtime_dialogue_invalid", scene_id, "运行时无法解析对话文件: " + dialogue_path)
			elif not entry.is_empty() and not _has_entry(data, entry):
				_add(issues, "error", "runtime_entry_missing", scene_id,
					"运行时找不到入口对话 %s" % entry)

		var interaction_path := str(files.get("interactions", "")).strip_edges()
		if not interaction_path.is_empty():
			if not FileAccess.file_exists(interaction_path):
				_add(issues, "error", "runtime_interaction_missing", scene_id,
					"交互文件不存在: " + interaction_path)
			else:
				var raw = JSON_HELPER.read_json_file(interaction_path)
				if not (raw is Dictionary):
					_add(issues, "error", "runtime_interaction_invalid", scene_id,
						"运行时无法解析交互文件: " + interaction_path)
	return issues


static func backup(db, root := "") -> String:
	var base := root.strip_edges()
	if base.is_empty():
		base = BACKUP_ROOT
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var dir := base.trim_suffix("/") + "/" + stamp
	var paths := _backup_paths(db)
	for src in paths:
		var dest := dir + "/" + str(src).trim_prefix("res://")
		var dest_abs := ProjectSettings.globalize_path(dest)
		DirAccess.make_dir_recursive_absolute(dest_abs.get_base_dir())
		if DirAccess.copy_absolute(ProjectSettings.globalize_path(str(src)), dest_abs) != OK:
			return ""
	return dir


static func _backup_paths(db) -> Array:
	var out: Array = []
	_append_if_exists(out, str(db.path))
	_append_if_exists(out, "res://Text/GlobalStates.json")
	for scene in db.scenes:
		if not (scene is Dictionary):
			continue
		var files = scene.get("files", {})
		if not (files is Dictionary):
			continue
		for key in ["dialogue", "interactions", "states"]:
			_append_if_exists(out, str(files.get(key, "")))
	return out


static func _append_if_exists(out: Array, path: String) -> void:
	var target := path.strip_edges()
	if target.is_empty() or out.has(target) or not FileAccess.file_exists(target):
		return
	out.append(target)


static func _write_report(report: Dictionary) -> void:
	var dir := str(report.get("backup_dir", ""))
	if dir.is_empty():
		return
	var lines: Array[String] = []
	lines.append("# 剧情编辑器迁移报告")
	lines.append("")
	lines.append("- 时间: " + Time.get_datetime_string_from_system())
	lines.append("- 新增场景: %d" % int(report.get("added_scenes", 0)))
	lines.append("- 分配状态路径: %d" % int(report.get("assigned_state_paths", 0)))
	lines.append("- 新增变量: %d" % int(report.get("added_variables", 0)))
	var created_files: Array = report.get("state_files_created", [])
	lines.append("- 新建状态文件: %d" % created_files.size())
	lines.append("")
	for key in ["scene_issues", "state_issues", "runtime_issues"]:
		var issues: Array = report.get(key, [])
		lines.append("## %s (%d)" % [key, issues.size()])
		for item in issues:
			lines.append("- [%s] %s" % [str(item.get("level", "warning")), str(item.get("message", ""))])
		lines.append("")
	var file := FileAccess.open(dir + "/report.md", FileAccess.WRITE)
	if file != null:
		file.store_string("\n".join(lines))
		file.close()


static func _has_entry(data: Array, entry: String) -> bool:
	for item in data:
		if item is Dictionary and str(item.get("DialogueName", "")) == entry:
			return true
	return false


static func _add(issues: Array, level: String, code: String, scene_id: String, message: String) -> void:
	issues.append({
		"level": level,
		"code": code,
		"domain": "runtime",
		"scene_id": scene_id,
		"message": message,
	})
