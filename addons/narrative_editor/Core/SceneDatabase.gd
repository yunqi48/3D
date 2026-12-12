class_name NarrativeSceneDatabase
extends RefCounted

## 项目级场景数据：Scenes.json。
## 场景用稳定 scene_id 标识，不依赖数组下标；场景转场是独立于对话链接的另一类引用。

const DEFAULT_PATH := "res://Text/Scenes.json"
const DEFAULT_DIALOGUE := "res://Text/Text.json"
const VERSION := 1
const START_ID := "__start__"
const END_ID := "__end__"

const JSON_SERVICE := preload("res://addons/narrative_editor/Core/JsonService.gd")

const DIALOGUE_SOURCES: Array[String] = [
	"res://Text/Text.json",
	"res://Text/Accidental discharge of firearms.json",
	"res://Text/Accidental home.json",
]

var path := DEFAULT_PATH
var data: Dictionary = {}
var scenes: Array = []
var transitions: Array = []
var dirty := false


static func empty() -> NarrativeSceneDatabase:
	var db := NarrativeSceneDatabase.new()
	db.data = _empty_data()
	db.scenes = db.data["scenes"]
	db.transitions = db.data["transitions"]
	return db


static func _empty_data() -> Dictionary:
	return {
		"version": VERSION,
		"start": _default_special(START_ID, "开始", "start", Vector2(-360, 0)),
		"end": _default_special(END_ID, "结束", "end", Vector2(0, 0)),
		"scenes": [],
		"transitions": [],
	}


static func _default_special(id: String, label: String, kind: String, pos: Vector2) -> Dictionary:
	return {
		"scene_id": id,
		"name": label,
		"kind": kind,
		"text": "",
		"pos": [int(pos.x), int(pos.y)],
	}


func load_from(file_path := "") -> bool:
	var target := file_path.strip_edges()
	if target.is_empty():
		target = DEFAULT_PATH
	var raw = JSON_SERVICE.read_file(target)
	data = raw if raw is Dictionary else _empty_data()
	data["version"] = int(data.get("version", VERSION))
	scenes = data.get("scenes", [])
	if not (scenes is Array):
		scenes = []
		data["scenes"] = scenes
	transitions = data.get("transitions", [])
	if not (transitions is Array):
		transitions = []
		data["transitions"] = transitions
	path = target
	dirty = false
	_ensure_special_nodes()
	return raw is Dictionary


func _ensure_special_nodes() -> void:
	if not (data.get("start") is Dictionary):
		data["start"] = _default_special(START_ID, "开始", "start", Vector2(-360, 0))
		dirty = true
	if not (data.get("end") is Dictionary):
		var end_x := (scenes.size() + 1) * 360
		data["end"] = _default_special(END_ID, "结束", "end", Vector2(end_x, 0))
		dirty = true


func copy() -> NarrativeSceneDatabase:
	var clone := NarrativeSceneDatabase.new()
	clone.data = data.duplicate(true)
	clone.path = path
	clone.scenes = clone.data.get("scenes", [])
	clone.transitions = clone.data.get("transitions", [])
	return clone


func save() -> bool:
	data["version"] = VERSION
	_ensure_special_nodes()
	data["start"] = start_node()
	data["end"] = end_node()
	data["scenes"] = scenes
	data["transitions"] = transitions
	if not JSON_SERVICE.save_file(path, data):
		return false
	dirty = false
	return true


func scene(scene_id: String) -> Dictionary:
	for item in scenes:
		if item is Dictionary and str(item.get("scene_id", "")) == scene_id:
			return item
	return {}


func has_scene(scene_id: String) -> bool:
	return not scene(scene_id).is_empty()


func start_node() -> Dictionary:
	var item = data.get("start", {})
	return item if item is Dictionary else {}


func end_node() -> Dictionary:
	var item = data.get("end", {})
	return item if item is Dictionary else {}


func has_graph_node(node_id: String) -> bool:
	return has_scene(node_id) or node_id == START_ID or node_id == END_ID


func graph_node(node_id: String) -> Dictionary:
	if node_id == START_ID:
		return start_node()
	if node_id == END_ID:
		return end_node()
	return scene(node_id)


## 场景图显示顺序：开始 → 所有场景 → 结束。
func graph_nodes() -> Array:
	var out: Array = []
	if not start_node().is_empty():
		out.append(start_node())
	for item in scenes:
		out.append(item)
	if not end_node().is_empty():
		out.append(end_node())
	return out


func add_scene(scene_id: String, display_name := "", dialogue_file := "", entry_dialogue_id := "", mark_dirty := true) -> Dictionary:
	var key := scene_id.strip_edges()
	if key.is_empty() or has_scene(key):
		return {}
	var item := {
		"scene_id": key,
		"name": display_name if not display_name.strip_edges().is_empty() else key,
		"path": "",
		"entry_dialogue_id": entry_dialogue_id,
		"files": {
			"dialogue": dialogue_file,
			"interactions": "",
			"states": "",
		},
		"pos": [scenes.size() * 360, 0],
		"notes": "",
	}
	scenes.append(item)
	if mark_dirty:
		dirty = true
	return item


## 返回阻塞删除的依赖描述；空数组表示可以删除。
func scene_dependencies(scene_id: String) -> Array:
	var out: Array = []
	for item in transitions:
		if not (item is Dictionary):
			continue
		var from_id := str(item.get("from", ""))
		var to_id := str(item.get("to", ""))
		if from_id == scene_id:
			out.append("转场 → %s" % to_id)
		elif to_id == scene_id:
			out.append("转场 %s →" % from_id)
	return out


func remove_scene(scene_id: String) -> bool:
	if not scene_dependencies(scene_id).is_empty():
		return false
	for i in scenes.size():
		if str(scenes[i].get("scene_id", "")) == scene_id:
			scenes.remove_at(i)
			dirty = true
			return true
	return false


func add_transition(from_id: String, to_id: String, label := "", condition: Array = []) -> bool:
	if from_id == to_id or not has_graph_node(from_id) or not has_graph_node(to_id):
		return false
	# 开始节点只有出口，结束节点只有入口。
	if from_id == END_ID or to_id == START_ID:
		return false
	if has_transition(from_id, to_id):
		return false
	transitions.append({
		"transition_id": _next_transition_id(from_id, to_id),
		"from": from_id,
		"to": to_id,
		"label": label,
		"target_type": "chapter",
		"target_scene_path": "",
		"entry_dialogue_id": "",
		"transition_text": "",
		"if": condition.duplicate(true),
	})
	dirty = true
	return true


func _next_transition_id(from_id: String, to_id: String) -> String:
	var base := "%s_%s" % [from_id, to_id]
	var candidate := base
	var i := 2
	while _transition_id_exists(candidate):
		candidate = "%s_%d" % [base, i]
		i += 1
	return candidate


func _transition_id_exists(id: String) -> bool:
	for item in transitions:
		if item is Dictionary and str(item.get("transition_id", "")) == id:
			return true
	return false


func transition_by_id(id: String) -> Dictionary:
	for item in transitions:
		if item is Dictionary and str(item.get("transition_id", "")) == id:
			return item
	return {}


func has_transition(from_id: String, to_id: String) -> bool:
	for item in transitions:
		if item is Dictionary and str(item.get("from", "")) == from_id and str(item.get("to", "")) == to_id:
			return true
	return false


func remove_transition(from_id: String, to_id: String) -> bool:
	for i in transitions.size():
		var item: Dictionary = transitions[i]
		if str(item.get("from", "")) == from_id and str(item.get("to", "")) == to_id:
			transitions.remove_at(i)
			dirty = true
			return true
	return false


func transitions_from(scene_id: String) -> Array:
	var out: Array = []
	for item in transitions:
		if item is Dictionary and str(item.get("from", "")) == scene_id:
			out.append(item)
	return out


func transitions_to(scene_id: String) -> Array:
	var out: Array = []
	for item in transitions:
		if item is Dictionary and str(item.get("to", "")) == scene_id:
			out.append(item)
	return out


## 某条转场是否能把目标改成 new_to：目标存在、不是自环、不能回到开始节点，
## 且不能与同起点的其它转场重复。
func can_retarget_transition(transition: Dictionary, new_to: String) -> bool:
	var from_id := str(transition.get("from", ""))
	var target := new_to.strip_edges()
	if target.is_empty() or target == from_id or not has_graph_node(target):
		return false
	if from_id == END_ID or target == START_ID:
		return false
	return not _transition_target_taken(from_id, target, transition)


## 修改转场目标；成功时标记 dirty。视图层负责刷新。
func set_transition_target(transition: Dictionary, new_to: String) -> bool:
	if not can_retarget_transition(transition, new_to):
		return false
	transition["to"] = new_to.strip_edges()
	dirty = true
	return true


## 某个起点可选的转场目标：现有场景（不含自己）+ 结束节点，过滤掉已被其它转场占用的目标。
## transition 传当前正在编辑的转场（新增时传空字典），用于排除它自己。
func available_targets(from_id: String, transition: Dictionary = {}) -> Array[String]:
	var out: Array[String] = []
	if from_id == END_ID:
		return out
	for item in scenes:
		if not (item is Dictionary):
			continue
		var id := str(item.get("scene_id", ""))
		if id.is_empty() or id == from_id:
			continue
		if _transition_target_taken(from_id, id, transition):
			continue
		out.append(id)
	if not _transition_target_taken(from_id, END_ID, transition):
		out.append(END_ID)
	return out


func _transition_target_taken(from_id: String, to_id: String, ignore: Dictionary) -> bool:
	for item in transitions:
		if not (item is Dictionary) or is_same(item, ignore):
			continue
		if str(item.get("from", "")) == from_id and str(item.get("to", "")) == to_id:
			return true
	return false


func set_scene_position(scene_id: String, pos: Vector2) -> void:
	set_node_position(scene_id, pos)


func scene_position(scene_id: String) -> Vector2:
	return node_position(scene_id)


func set_node_position(node_id: String, pos: Vector2) -> void:
	var item := graph_node(node_id)
	if item.is_empty():
		return
	item["pos"] = [int(pos.x), int(pos.y)]
	dirty = true


func node_position(node_id: String) -> Vector2:
	var item := graph_node(node_id)
	var pos = item.get("pos", [])
	if pos is Array and pos.size() == 2:
		return Vector2(float(pos[0]), float(pos[1]))
	return Vector2(NAN, NAN)


## 从对话 JSON 中补齐缺失的场景：只新增，不覆盖已有场景。
func import_missing_from_dialogue(dialogue_path: String) -> int:
	var raw = JSON_SERVICE.read_file(dialogue_path)
	if not (raw is Array):
		return 0
	var first_by_scene: Dictionary = {}
	var order: Array = []
	for item in raw:
		if not (item is Dictionary):
			continue
		var scene_id := str(item.get("Scene", "")).strip_edges()
		if scene_id.is_empty() or first_by_scene.has(scene_id):
			continue
		first_by_scene[scene_id] = str(item.get("DialogueName", ""))
		order.append(scene_id)
	var added := 0
	for scene_id in order:
		if has_scene(str(scene_id)):
			continue
		var item := add_scene(str(scene_id), str(scene_id), dialogue_path, str(first_by_scene[scene_id]))
		if not item.is_empty():
			added += 1
	return added


func import_missing_from_sources(sources: Array = []) -> int:
	var list: Array = sources if not sources.is_empty() else DIALOGUE_SOURCES
	var added := 0
	for p in list:
		added += import_missing_from_dialogue(str(p))
	return added


func next_scene_id(prefix := "scene") -> String:
	var index := 1
	var candidate := "%s_%03d" % [prefix, index]
	while has_scene(candidate):
		index += 1
		candidate = "%s_%03d" % [prefix, index]
	return candidate
