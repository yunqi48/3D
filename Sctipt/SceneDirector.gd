class_name NarrativeSceneDirector
extends Node

## 运行时场景导演：读取 Text/Scenes.json，把场景管理器的开始/转场/结束接入对话面板。
## 默认不启用；Main.gd 通过 use_scene_flow 控制。
## 只切换对话文件与入口，不切换 Godot 场景，避免销毁现有对话 UI。

signal scene_entered(scene_id: String)
signal scene_change_started(path: String)
signal flow_finished

const START_ID := "__start__"
const END_ID := "__end__"

## 跨 Godot 场景切换时传递待播放的入口对话（静态变量不随场景销毁）。
static var pending_scene_id := ""
static var pending_entry := ""

@export_file("*.json") var scenes_path := "res://Text/Scenes.json"

var data: Dictionary = {}
var scenes: Dictionary = {}
var current_scene_id := ""
var _finished := false


func load_scenes(path := "") -> bool:
	var target := path.strip_edges()
	if target.is_empty():
		target = scenes_path
	var raw = JsonHelper.read_json_file(target)
	if not (raw is Dictionary):
		return false
	data = raw
	scenes.clear()
	var list = data.get("scenes", [])
	if list is Array:
		for item in list:
			if item is Dictionary:
				var scene_id := str(item.get("scene_id", ""))
				if not scene_id.is_empty():
					scenes[scene_id] = item
	return true


func scene_count() -> int:
	return scenes.size()


func has_scene(scene_id: String) -> bool:
	return scenes.has(scene_id)


func start(panel) -> bool:
	_finished = false
	current_scene_id = ""
	var next := _pick_transition(START_ID)
	Debug.narrative("scene", "start from %s -> %s" % [START_ID, next])
	if next.is_empty() or next == END_ID:
		return false
	return _enter_scene(panel, next)


## 当前场景的对话自然结束（无 links、无选项、非结局）后调用。
func on_dialogue_finished(panel) -> bool:
	if _finished or current_scene_id.is_empty():
		return false
	var next := _pick_transition(current_scene_id)
	Debug.narrative("scene", "dialogue_finished %s -> %s" % [current_scene_id, next])
	if next.is_empty():
		return false
	if next == current_scene_id:
		return false
	if next == END_ID:
		_finished = true
		current_scene_id = ""
		flow_finished.emit()
		return true
	return _enter_scene(panel, next)


func _enter_scene(panel, scene_id: String) -> bool:
	var scene: Dictionary = scenes.get(scene_id, {})
	if scene.is_empty():
		return false
	var files = scene.get("files", {})
	var dialogue_path: String = str(files.get("dialogue", "")).strip_edges() if files is Dictionary else ""
	var states_path: String = str(files.get("states", "")).strip_edges() if files is Dictionary else ""
	var entry := str(scene.get("entry_dialogue_id", "")).strip_edges()
	Debug.narrative("scene", "enter %s godot_scene=%s dialogue=%s entry=%s" % [
		scene_id, str(scene.get("path", "")), dialogue_path, entry])

	# 进入场景时用状态定义文件的默认值补齐剧情变量。
	GameState.apply_state_defaults(scene_id, states_path)

	# 有 Godot 场景路径的叙述场景：切换场景，并把入口对话交给新场景。
	var godot_scene_path := str(scene.get("path", "")).strip_edges()
	if not godot_scene_path.is_empty() and ResourceLoader.exists(godot_scene_path):
		pending_scene_id = scene_id
		pending_entry = entry
		current_scene_id = scene_id
		Debug.narrative("scene", "switch godot scene %s (pending entry=%s)" % [godot_scene_path, entry])
		scene_entered.emit(scene_id)
		scene_change_started.emit(godot_scene_path)
		if is_inside_tree():
			get_tree().change_scene_to_file(godot_scene_path)
		return true

	if dialogue_path.is_empty() or entry.is_empty():
		Debug.narrative("scene", "enter failed %s: 缺少对话文件或入口" % scene_id)
		push_warning("[SceneDirector] 场景 %s 缺少对话文件或入口" % scene_id)
		return false
	if not panel.has_method("load_dialogue_file") or not panel.has_method("start_dialogue"):
		Debug.narrative("scene", "enter failed %s: 面板缺少接口" % scene_id)
		push_warning("[SceneDirector] 对话面板缺少 load_dialogue_file/start_dialogue")
		return false
	if not bool(panel.load_dialogue_file(dialogue_path)):
		Debug.narrative("scene", "enter failed %s: 对话文件加载失败 %s" % [scene_id, dialogue_path])
		push_warning("[SceneDirector] 对话文件加载失败: " + dialogue_path)
		return false
	if not bool(panel.start_dialogue(entry)):
		Debug.narrative("scene", "enter failed %s: 入口启动失败 %s" % [scene_id, entry])
		push_warning("[SceneDirector] 入口对话启动失败: " + entry)
		return false
	current_scene_id = scene_id
	scene_entered.emit(scene_id)
	return true


func _pick_transition(from_id: String) -> String:
	var transitions = data.get("transitions", [])
	if not (transitions is Array):
		return ""
	for item in transitions:
		if not (item is Dictionary):
			continue
		if str(item.get("from", "")) != from_id:
			continue
		var conds = item.get("if", [])
		var ok := _condition_ok(conds)
		Debug.narrative("scene", "candidate %s -> %s if=%s => %s" % [
			from_id, str(item.get("to", "")), JSON.stringify(conds), str(ok)])
		if not ok:
			continue
		return str(item.get("to", ""))
	return ""


func _condition_ok(conds) -> bool:
	if not (conds is Array) or conds.is_empty():
		return true
	return GameState.evaluate_conditions(conds)


## 新场景在 _ready 中取走待播放对话；取走后清空，避免重复播放。
static func consume_pending() -> Dictionary:
	var out := {
		"scene_id": pending_scene_id,
		"entry": pending_entry,
	}
	pending_scene_id = ""
	pending_entry = ""
	return out
