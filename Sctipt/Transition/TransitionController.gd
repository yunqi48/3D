extends Node

## 统一转场入口。第一版只执行 target_type = chapter。
## 场景索引复用 Text/Scenes.json；旧转场没有 transition_id 时用 from->to 回退。

signal transition_started(transition_id: String)
signal transition_finished(transition_id: String)
signal transition_failed(transition_id: String, reason: String)

const DEFAULT_SCENES := "res://Text/Scenes.json"

@export_file("*.json") var scenes_path := DEFAULT_SCENES

var data: Dictionary = {}
var scenes: Dictionary = {}
var transitions: Dictionary = {}
## 测试可替换场景切换实现；为空时走 get_tree().change_scene_to_file。
var scene_changer: Callable = Callable()
var _transitioning := false


func _ready() -> void:
	reload()


func reload(path := "") -> bool:
	var target := path if not path.is_empty() else scenes_path
	scenes_path = target
	var raw = JsonHelper.read_json_file(target)
	if not (raw is Dictionary):
		return false
	data = raw
	scenes.clear()
	transitions.clear()
	var scene_list = data.get("scenes", [])
	if scene_list is Array:
		for item in scene_list:
			if item is Dictionary:
				var id := str(item.get("scene_id", ""))
				if not id.is_empty():
					scenes[id] = item
	var transition_list = data.get("transitions", [])
	if transition_list is Array:
		for item in transition_list:
			if item is Dictionary:
				var id := fallback_id(item)
				if not id.is_empty():
					transitions[id] = item
	Debug.narrative("transition", "reload %s scenes=%d transitions=%d" % [
		target, scenes.size(), transitions.size()])
	return true


static func fallback_id(t: Dictionary) -> String:
	var id := str(t.get("transition_id", "")).strip_edges()
	if not id.is_empty():
		return id
	var from_id := str(t.get("from", "")).strip_edges()
	var to_id := str(t.get("to", "")).strip_edges()
	if from_id.is_empty() or to_id.is_empty():
		return ""
	return "%s->%s" % [from_id, to_id]


func is_transitioning() -> bool:
	return _transitioning


func transition_exists(id: String) -> bool:
	return transitions.has(id)


func get_transition(id: String) -> Dictionary:
	return transitions.get(id, {})


## 返回 {ok, transition_id, scene_id, changed_scene?, error}
func request(id: String, panel = null) -> Dictionary:
	if data.is_empty():
		reload()
	if _transitioning:
		return _fail(id, "busy")
	var tr: Dictionary = get_transition(id)
	if tr.is_empty():
		return _fail(id, "unknown_transition")
	var conds = tr.get("if", [])
	if conds is Array and not GameState.evaluate_conditions(conds):
		Debug.narrative("transition", "condition_failed %s if=%s vars=%s" % [
			id, JSON.stringify(conds), JSON.stringify(GameState.vars)])
		return _fail(id, "condition_failed")
	var target_type := str(tr.get("target_type", "chapter"))
	if not ["chapter", "scene", "both"].has(target_type):
		return _fail(id, "unsupported_target_type")
	Debug.narrative("transition", "request %s %s -> %s type=%s" % [
		id, str(tr.get("from", "")), str(tr.get("to", "")), target_type])

	var to_id := str(tr.get("to", "")).strip_edges()
	var scene: Dictionary = scenes.get(to_id, {}) if not to_id.is_empty() else {}
	var files = scene.get("files", {})
	var states_path := str(files.get("states", "")).strip_edges() if files is Dictionary else ""
	var entry := str(tr.get("entry_dialogue_id", "")).strip_edges()
	if entry.is_empty():
		entry = str(scene.get("entry_dialogue_id", "")).strip_edges()
	if target_type in ["chapter", "both"]:
		if scene.is_empty():
			return _fail(id, "target_scene_missing")
		if entry.is_empty():
			return _fail(id, "target_dialogue_missing")

	var target_scene_path := str(tr.get("target_scene_path", "")).strip_edges()
	if target_type in ["scene", "both"]:
		if target_scene_path.is_empty():
			return _fail(id, "missing_target_scene")
		if not ResourceLoader.exists(target_scene_path):
			return _fail(id, "target_scene_file_missing")

	if target_type == "chapter":
		var dialogue_path := str(files.get("dialogue", "")).strip_edges() if files is Dictionary else ""
		if dialogue_path.is_empty():
			return _fail(id, "target_dialogue_missing")
		var target_panel = panel if panel != null else _active_panel()
		if target_panel == null or not target_panel.has_method("load_dialogue_file") or not target_panel.has_method("start_dialogue"):
			return _fail(id, "no_dialogue_panel")

		# 先校验目标入口，失败时不破坏当前对话（不替换面板里的 dialogues）。
		if target_panel.has_method("has_dialogue_entry"):
			var raw = JsonHelper.read_json_file(dialogue_path)
			if not (raw is Array):
				return _fail(id, "load_failed")
			var found := false
			for item in raw:
				if item is Dictionary and str(item.get("DialogueName", "")) == entry:
					found = true
					break
			if not found:
				return _fail(id, "target_dialogue_missing")

		var loaded := bool(target_panel.load_dialogue_file(dialogue_path))
		if not loaded:
			return _fail(id, "load_failed")

		_transitioning = true
		transition_started.emit(id)
		GameState.apply_state_defaults(to_id, states_path)
		# 必须在启动新对话之前终止旧会话，旧 Runner 才能在转场时被取消。
		if target_panel.has_method("terminate_dialogue"):
			target_panel.terminate_dialogue("transition")
		var started := bool(target_panel.start_dialogue(entry))
		_transitioning = false
		if not started:
			return _fail(id, "load_failed")
		transition_finished.emit(id)
		Debug.narrative("transition", "ok %s chapter -> %s entry=%s" % [id, to_id, entry])
		return {"ok": true, "transition_id": id, "scene_id": to_id}

	# scene / both：写入跨场景 pending 后切换 Godot 场景。
	if target_type == "both":
		NarrativeSceneDirector.pending_scene_id = to_id
		NarrativeSceneDirector.pending_entry = entry
	_transitioning = true
	transition_started.emit(id)
	if not to_id.is_empty():
		GameState.apply_state_defaults(to_id, states_path)
	# 场景切换前终止旧会话，避免旧场景 Runner 在新场景继续运行。
	var old_panel = panel if panel != null else _active_panel()
	if old_panel != null and old_panel.has_method("terminate_dialogue"):
		old_panel.terminate_dialogue("transition")
	var changed := _change_scene(target_scene_path)
	_transitioning = false
	if not changed:
		if target_type == "both":
			NarrativeSceneDirector.consume_pending()
		return _fail(id, "scene_change_failed")
	transition_finished.emit(id)
	Debug.narrative("transition", "ok %s %s -> scene %s" % [id, target_type, target_scene_path])
	return {"ok": true, "transition_id": id, "scene_id": to_id, "changed_scene": true}


func _change_scene(path: String) -> bool:
	if scene_changer.is_valid():
		return bool(scene_changer.call(path))
	var tree := get_tree()
	if tree == null:
		return false
	return tree.change_scene_to_file(path) == OK


func _active_panel():
	var tree := get_tree()
	if tree == null:
		return null
	return tree.get_first_node_in_group("dialogue_panel")


func _fail(id: String, reason: String) -> Dictionary:
	Debug.narrative("transition", "fail %s: %s" % [id, reason])
	transition_failed.emit(id, reason)
	return {"ok": false, "transition_id": id, "error": reason}
