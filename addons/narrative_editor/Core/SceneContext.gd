class_name NarrativeSceneContext
extends RefCounted

## 第二层工作区共享的当前场景上下文。
## 只暴露场景元数据和文件路径，不直接操作任何编辑器 UI。

signal scene_changed(scene_id: String)

var db
var scene_id := ""
var scene: Dictionary = {}


func set_scene(database, id: String) -> void:
	db = database
	scene_id = id
	scene = db.scene(id) if db != null and db.has_scene(id) else {}
	if scene.is_empty():
		scene = {"scene_id": id}
	scene_changed.emit(scene_id)


func is_valid() -> bool:
	return not scene_id.is_empty()


func scene_name() -> String:
	return str(scene.get("name", scene_id))


func file_path(key: String) -> String:
	var files = scene.get("files", {})
	if files is Dictionary:
		return str(files.get(key, "")).strip_edges()
	return ""


func dialogue_path() -> String:
	return file_path("dialogue")


func interaction_path() -> String:
	return file_path("interactions")


func states_path() -> String:
	return file_path("states")


func entry_dialogue_id() -> String:
	return str(scene.get("entry_dialogue_id", "")).strip_edges()


func scene_path() -> String:
	return str(scene.get("path", "")).strip_edges()
