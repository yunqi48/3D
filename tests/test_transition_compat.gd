extends RefCounted

## P7：旧数据兼容 + 真实数据引用完整性。

const DIRECTOR := preload("res://Sctipt/SceneDirector.gd")
const RUNNER := preload("res://Sctipt/SceneInteraction/InteractionRunner.gd")
const DB := preload("res://addons/narrative_editor/Core/SceneDatabase.gd")
const SCENE_VALIDATOR := preload("res://addons/narrative_editor/Core/SceneValidator.gd")
const INTERACTION_VALIDATOR := preload("res://addons/narrative_editor/Core/InteractionValidator.gd")
const PANEL := preload("res://addons/dialogue_graph/scene_interaction_panel.gd")

const TEMP_SCENES := "user://transition_legacy_test.json"

const DIALOGUE_FILES: Array[String] = [
	"res://Text/Text.json",
	"res://Text/Accidental home.json",
	"res://Text/Accidental discharge of firearms.json",
]


class MockPanel extends Node:
	var loaded_path := ""
	var started_entry := ""

	func load_dialogue_file(path: String) -> bool:
		loaded_path = path
		return true

	func start_dialogue(entry: String) -> bool:
		started_entry = entry
		return true


func run(t) -> void:
	_test_legacy_scenes(t)
	_test_legacy_dialogue(t)
	_test_legacy_leave_scene(t)
	_test_real_scene_data(t)
	_test_real_dialogue_references(t)
	_test_real_interaction_references(t)
	_test_scene_director_compat(t)
	_test_editor_node_types(t)


## 旧转场没有 transition_id / target_type，也必须能按 from->to 执行。
func _test_legacy_scenes(t) -> void:
	JsonHelper.save_json_file(TEMP_SCENES, {
		"version": 1,
		"scenes": [
			{
				"scene_id": "A",
				"name": "A",
				"entry_dialogue_id": "A.001",
				"files": {"dialogue": "res://Text/Text.json", "interactions": "", "states": ""},
			},
			{
				"scene_id": "B",
				"name": "B",
				"entry_dialogue_id": "accidental_home.001",
				"files": {"dialogue": "res://Text/Accidental home.json", "interactions": "", "states": ""},
			},
		],
		"transitions": [
			{"from": "A", "to": "B", "label": "", "if": []},
		],
	})
	TransitionController.reload(TEMP_SCENES)
	t.expect_true(TransitionController.transition_exists("A->B"), "旧转场使用回退 ID")

	var mock := MockPanel.new()
	var result: Dictionary = TransitionController.request("A->B", mock)
	t.expect_true(bool(result.get("ok", false)), "旧转场可直接执行")
	t.expect(mock.loaded_path, "res://Text/Accidental home.json", "旧转场加载目标对话")
	t.expect(mock.started_entry, "accidental_home.001", "旧转场使用目标入口")
	mock.free()


## 旧对话节点没有 transition 字段时解析为安全空值。
func _test_legacy_dialogue(t) -> void:
	var parsed: Array = JsonHelper.parse_dialogue([
		{"Scene": "A", "DialogueName": "A.001", "content": "x"},
	])
	t.expect(parsed[0].get("transition"), "", "旧对话节点 transition 为空")
	var choices: Array = JsonHelper.parse_dialogue([
		{"Scene": "A", "DialogueName": "A.002", "content": "x",
			"choices": [{"text": "走", "links": "A.001"}]},
	])
	t.expect(choices[0].get("choices")[0].get("transition", ""), "", "旧选项没有 transition")


## 旧 leave_scene 动作仍由 InteractionRunner 支持（教程场景会转成 leave_home）。
func _test_legacy_leave_scene(t) -> void:
	var runner = RUNNER.new()
	var leaves: Array = []
	var done: Array = []
	runner.leave_scene.connect(func() -> void: leaves.append(true))
	runner.finished.connect(func() -> void: done.append(true))
	runner.setup({
		"hotspots": {
			"old": {
				"mode": "object",
				"states": [{"default": true, "text": "x", "actions": [{"type": "leave_scene"}]}],
			},
		},
	}, {"vars": {}, "sheet": null, "unlocked": {}})
	runner.run("old")
	t.expect(leaves.size(), 1, "旧 leave_scene 仍发出信号")
	t.expect(done.size(), 1, "旧 leave_scene 后结束")
	runner.free()


## 真实 Scenes.json：转场 ID 唯一，新校验规则没有问题。
func _test_real_scene_data(t) -> void:
	t.expect_true(TransitionController.reload("res://Text/Scenes.json"), "重新加载真实 Scenes.json")
	var raw = JsonHelper.read_json_file("res://Text/Scenes.json")
	var seen: Dictionary = {}
	for item in raw.get("transitions", []):
		if not (item is Dictionary):
			continue
		var id := TransitionController.fallback_id(item)
		t.expect_false(id.is_empty(), "真实转场有稳定 ID")
		t.expect_false(seen.has(id), "真实转场 ID 唯一: " + id)
		seen[id] = true

	var db = DB.new()
	t.expect_true(db.load_from("res://Text/Scenes.json"), "SceneDatabase 读取真实场景")
	var issues: Array = SCENE_VALIDATOR.validate(db)
	for code in ["bad_target_type", "missing_target_scene", "target_scene_file_missing",
			"duplicate_transition_id", "transition_to_missing"]:
		t.expect_false(_has_code(issues, code), "真实 Scenes.json 无 " + code)


## 真实对话文件里引用的 transition 必须存在。
func _test_real_dialogue_references(t) -> void:
	for path in DIALOGUE_FILES:
		var raw = JsonHelper.read_json_file(path)
		t.expect_true(raw is Array, "可读取对话: " + path)
		if not (raw is Array):
			continue
		for item in raw:
			if not (item is Dictionary):
				continue
			_check_ref(t, str(item.get("transition", "")), "节点")
			var ending = item.get("ending", {})
			if ending is Dictionary:
				_check_ref(t, str(ending.get("transition", "")), "结局")
			var choices = item.get("choices", [])
			if choices is Array:
				for choice in choices:
					if choice is Dictionary:
						_check_ref(t, str(choice.get("transition", "")), "选项")


## 真实交互数据里引用的 transition 必须存在，且新校验没有报错。
func _test_real_interaction_references(t) -> void:
	var data = JsonHelper.read_json_file("res://Text/tutorial_home_interactions.json")
	t.expect_true(data is Dictionary, "可读取真实交互数据")
	if not (data is Dictionary):
		return
	for hotspot_id in data.get("hotspots", {}).keys():
		var hotspot = data["hotspots"][hotspot_id]
		for row in hotspot.get("states", []):
			if not (row is Dictionary):
				continue
			for action in row.get("actions", []):
				if action is Dictionary and str(action.get("type", "")) == "change_transition":
					_check_ref(t, str(action.get("transition_id", "")), "动作")
		var graph = hotspot.get("graph", {})
		if graph is Dictionary:
			for node in graph.get("nodes", []):
				if node is Dictionary and str(node.get("type", "")) == "change_transition":
					_check_ref(t, str(node.get("transition_id", "")), "图节点")

	var issues: Array = INTERACTION_VALIDATOR.validate(data)
	t.expect_false(_has_code(issues, "action_no_transition"), "真实动作都有 transition_id")
	t.expect_false(_has_code(issues, "transition_node_no_id"), "真实图节点都有 transition_id")
	t.expect_false(_has_code(issues, "action_no_variable"), "真实状态修改动作都有变量名")


## SceneDirector 仍能读取包含新字段的真实 Scenes.json。
func _test_scene_director_compat(t) -> void:
	var director = DIRECTOR.new()
	t.expect_true(director.load_scenes("res://Text/Scenes.json"), "SceneDirector 读取真实场景")
	t.expect(director.scene_count(), 2, "真实场景数量")
	t.expect(director.call("_pick_transition", "__start__"), "accidental_home", "开始节点转场")
	t.expect(director.call("_pick_transition", "accidental_home"), "Accidental", "教程出口转场")

	DIRECTOR.pending_scene_id = ""
	DIRECTOR.pending_entry = ""
	var panel := MockPanel.new()
	t.expect_true(director.start(panel), "真实场景流可启动")
	var pending: Dictionary = DIRECTOR.consume_pending()
	t.expect(pending.get("scene_id"), "accidental_home", "真实流进入教程场景")
	panel.free()
	director.free()


## 物品编辑器的节点类型下拉认识 change_transition。
func _test_editor_node_types(t) -> void:
	t.expect_true(PANEL.NODE_TYPES.has("change_transition"), "物品编辑器支持 change_transition")


func _check_ref(t, id: String, kind: String) -> void:
	var clean := id.strip_edges()
	if clean.is_empty():
		return
	t.expect_true(TransitionController.transition_exists(clean), "%s 转场存在: %s" % [kind, clean])


func _has_code(issues: Array, code: String) -> bool:
	for issue in issues:
		if str(issue.get("code", "")) == code:
			return true
	return false
