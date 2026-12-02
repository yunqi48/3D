# 通用场景跳转系统（对话编辑器优先）Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** 建立统一的转场数据与 `TransitionController`，并让对话编辑器可以直接给节点/选项配置转场；第一版只实现剧情章节跳转（`target_type = chapter`），门暂时保持原样。

**Architecture:** 复用 `Text/Scenes.json` 作为转场与章节索引；新增 `TransitionController` autoload 负责条件检查、目标解析和章节加载；对话节点/选项新增 `transition` 字段，`mainpanle` 在播完/选择后调用控制器；对话编辑器新增转场下拉。

**Tech Stack:** Godot 4.7 GDScript、`JsonHelper`、现有 `GameState`/`SceneDirector`/`mainpanle`、自定义 headless 测试运行器。

**审查依据:** `docs/audits/2026-12-03-transition-system-audit.md`

---

## 0. 范围与默认行为

### 本计划实现

- P1：`Scenes.json` 转场字段扩展（兼容旧数据）
- P2：`TransitionController` + 章节跳转
- P3：对话节点/选项 `transition` 字段 + 对话编辑器下拉 + 运行时接入

### 本计划不做

- `target_type = scene / both` 的真实执行（P5）
- 门迁移到 `change_transition`（P4）
- 物品编辑器 `change_transition` Action UI（P6）
- 区域触发器、NPC 组件等其他触发方式（P6）

### 默认行为（已确认）

1. 节点有 `transition` 时，文本播放完**自动跳转**；
2. 跳转失败时继续原 `links` / 选项 `links`，并在调用方 `push_warning`；
3. `transition_id` 全局唯一；
4. 对话编辑器第一版只允许选择已有转场，不新建；
5. 章节跳转直接复用当前对话面板加载目标对话文件和入口。

---

## 1. 测试命令

```bash
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --path "D:/Project/GodotProject/3D" \
  --script res://tests/run_tests.gd
```

预期结尾：

```text
checks=<N> failures=0
ALL TESTS PASSED
```

> 当前工作区有未提交改动（等待对话、状态动作等）。新会话请先确认 `git status`，不要覆盖现有修改。

---

## Task 0: 确认测试基线与现有转场

**Files:**
- Read: `Text/Scenes.json`
- Read: `addons/narrative_editor/Core/SceneDatabase.gd:203-235`
- Read: `addons/narrative_editor/Core/SceneValidator.gd:68-83`

**Step 1: 运行测试**

```bash
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --path "D:/Project/GodotProject/3D" \
  --script res://tests/run_tests.gd
```

Expected: `failures=0`。如果失败，先停下来报告，不要继续。

**Step 2: 记录当前转场**

当前 `Scenes.json` 的 `transitions[]` 没有 `transition_id`。本计划会给
`accidental_home → Accidental` 增加 `transition_id: "leave_home"`，其余转场由运行时生成回退 ID。

**Step 3: 提交基线（如果工作区干净）**

如果 `git status` 显示还有未提交改动，先由用户决定是否提交；不要擅自丢弃。

---

## Task 1: 扩展转场数据模型

**Files:**
- Modify: `Text/Scenes.json`
- Modify: `addons/narrative_editor/Core/SceneDatabase.gd`
- Modify: `addons/narrative_editor/Core/SceneValidator.gd`
- Modify: `tests/test_scene_database.gd`
- Modify: `tests/test_scene_validator.gd`

### Step 1: 写失败测试

在 `tests/test_scene_database.gd` 的 `run(t)` 末尾追加：

```gdscript
	# 转场扩展字段
	var db2 = DB.empty()
	var a = db2.add_scene("A", "A", "res://Text/Text.json", "Bunker.001")
	var b = db2.add_scene("B", "B", "res://Text/Accidental home.json", "accidental_home.001")
	t.expect_true(db2.add_transition("A", "B", "去 B"), "新增转场")
	var tr: Dictionary = db2.transitions_from("A")[0]
	t.expect_false(str(tr.get("transition_id", "")).is_empty(), "转场自动生成 ID")
	t.expect(tr.get("target_type"), "chapter", "默认章节跳转")
	t.expect(tr.get("target_scene_path"), "", "默认无 Godot 场景")
	t.expect(tr.has("entry_dialogue_id"), true, "有入口字段")
	t.expect(tr.has("transition_text"), true, "有过渡文字字段")
```

在 `tests/test_scene_validator.gd` 的 `run(t)` 末尾追加：

```gdscript
	# 非法 target_type
	var bad = DB.empty()
	var s1 = bad.add_scene("A", "A", "res://Text/Text.json", "Bunker.001")
	var s2 = bad.add_scene("B", "B", "res://Text/Accidental home.json", "accidental_home.001")
	bad.add_transition("A", "B")
	bad.transitions[0]["target_type"] = "teleport"
	var issues: Array = VALIDATOR.validate(bad)
	t.expect_true(_has_code(issues, "bad_target_type"), "非法 target_type")

	# scene / both 缺少 target_scene_path
	bad.transitions[0]["target_type"] = "scene"
	issues = VALIDATOR.validate(bad)
	t.expect_true(_has_code(issues, "missing_target_scene"), "scene 缺少路径")
```

如果 `_has_code` 不存在，在测试文件末尾加：

```gdscript
func _has_code(issues: Array, code: String) -> bool:
	for issue in issues:
		if str(issue.get("code", "")) == code:
			return true
	return false
```

### Step 2: 运行测试，确认失败

Expected: FAIL，缺少 `transition_id` / 校验码。

### Step 3: `SceneDatabase.add_transition()` 扩展

把 `add_transition()` 改成：

```gdscript
func add_transition(from_id: String, to_id: String, label := "", condition: Array = []) -> bool:
	if from_id == to_id or not has_graph_node(from_id) or not has_graph_node(to_id):
		return false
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
```

> 旧转场没有 `transition_id` 时不在这里补写；运行时用回退 ID
> `from + "->" + to` 兼容，避免迁移现有 `Scenes.json`。

### Step 4: `SceneValidator` 增加校验

在 `for item in db.transitions:` 循环内、现有检查之后加入：

```gdscript
		var target_type := str(item.get("target_type", "chapter"))
		if not ["chapter", "scene", "both"].has(target_type):
			_add(issues, "error", "bad_target_type", from_id,
				"转场 %s 的 target_type 非法: %s" % [from_id, target_type])
		var target_scene := str(item.get("target_scene_path", "")).strip_edges()
		if target_type in ["scene", "both"] and target_scene.is_empty():
			_add(issues, "error", "missing_target_scene", from_id,
				"转场 %s 需要 target_scene_path" % from_id)
		var tid := str(item.get("transition_id", "")).strip_edges()
		if not tid.is_empty() and _transition_id_duplicated(db, tid):
			_add(issues, "error", "duplicate_transition_id", from_id,
				"转场 ID 重复: " + tid)
```

在 `SceneValidator` 内部加：

```gdscript
static func _transition_id_duplicated(db, id: String) -> bool:
	var count := 0
	for item in db.transitions:
		if item is Dictionary and str(item.get("transition_id", "")) == id:
			count += 1
	return count > 1
```

### Step 5: 修改 `Text/Scenes.json`

给 `accidental_home → Accidental` 的转场增加字段：

```json
{
  "transition_id": "leave_home",
  "from": "accidental_home",
  "to": "Accidental",
  "label": "",
  "target_type": "chapter",
  "target_scene_path": "",
  "entry_dialogue_id": "",
  "transition_text": "你抓起钥匙，推开门。闷热的夜风扑面而来。",
  "if": []
}
```

其他两条转场可以保持原样，运行时用回退 ID。

### Step 6: 运行测试

Expected: `failures=0`。

### Step 7: 提交

```bash
git add Text/Scenes.json addons/narrative_editor/Core/SceneDatabase.gd addons/narrative_editor/Core/SceneValidator.gd tests/test_scene_database.gd tests/test_scene_validator.gd
git commit -m "feat: extend scene transition data model"
```

---

## Task 2: 新增 TransitionController（章节跳转）

**Files:**
- Create: `Sctipt/Transition/TransitionController.gd`
- Modify: `project.godot`（autoload）
- Modify: `tests/run_tests.gd`
- Create: `tests/test_transition_controller.gd`

### Step 1: 写失败测试

创建 `tests/test_transition_controller.gd`：

```gdscript
extends RefCounted

const TEMP_SCENES := "user://transition_test_scenes.json"


func run(t) -> void:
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
				"entry_dialogue_id": "B.001",
				"files": {"dialogue": "res://Text/Accidental home.json", "interactions": "", "states": ""},
			},
		],
		"transitions": [
			{
				"transition_id": "go_b",
				"from": "A",
				"to": "B",
				"target_type": "chapter",
				"entry_dialogue_id": "",
				"transition_text": "",
				"if": [],
			},
			{
				"transition_id": "blocked",
				"from": "A",
				"to": "B",
				"target_type": "chapter",
				"if": [["flag", "no_way", "==", true]],
			},
		],
	})
	TransitionController.reload(TEMP_SCENES)

	var mock := MockPanel.new()
	t.expect_true(TransitionController.transition_exists("go_b"), "识别转场 ID")
	t.expect_true(TransitionController.get_transition("go_b").get("to"), "B", "解析转场目标")
	t.expect(TransitionController.fallback_id({"from": "A", "to": "B"}), "A->B", "回退 ID")

	var result: Dictionary = TransitionController.request("go_b", mock)
	t.expect_true(bool(result.get("ok", false)), "章节跳转成功")
	t.expect(mock.loaded_path, "res://Text/Accidental home.json", "加载目标对话")
	t.expect(mock.started_entry, "B.001", "使用目标默认入口")

	GameState.vars["no_way"] = false
	var blocked: Dictionary = TransitionController.request("blocked", mock)
	t.expect_false(bool(blocked.get("ok", true)), "条件不满足时失败")
	t.expect(blocked.get("error"), "condition_failed", "失败原因")

	var missing: Dictionary = TransitionController.request("not_exists", mock)
	t.expect(missing.get("error"), "unknown_transition", "未知转场")

	GameState.vars.erase("no_way")
	TransitionController.reload("res://Text/Scenes.json")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_SCENES))


class MockPanel extends Node:
	var loaded_path := ""
	var started_entry := ""

	func load_dialogue_file(path: String) -> bool:
		loaded_path = path
		return true

	func start_dialogue(entry: String) -> bool:
		started_entry = entry
		return true
```

在 `tests/run_tests.gd` 注册。

### Step 2: 运行测试，确认失败

Expected: FAIL，`TransitionController` 不存在。

### Step 3: 创建 `TransitionController.gd`

```gdscript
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


func transition_exists(id: String) -> bool:
	return transitions.has(id)


func get_transition(id: String) -> Dictionary:
	return transitions.get(id, {})


## 返回 {ok, transition_id, scene_id, error}
func request(id: String, panel = null) -> Dictionary:
	if _transitioning:
		return _fail(id, "busy")
	var tr: Dictionary = get_transition(id)
	if tr.is_empty():
		return _fail(id, "unknown_transition")
	var conds = tr.get("if", [])
	if conds is Array and not GameState.evaluate_conditions(conds):
		return _fail(id, "condition_failed")
	if str(tr.get("target_type", "chapter")) != "chapter":
		return _fail(id, "unsupported_target_type")

	var to_id := str(tr.get("to", "")).strip_edges()
	var scene: Dictionary = scenes.get(to_id, {})
	if scene.is_empty():
		return _fail(id, "target_scene_missing")
	var files = scene.get("files", {})
	var dialogue_path := str(files.get("dialogue", "")).strip_edges() if files is Dictionary else ""
	var entry := str(tr.get("entry_dialogue_id", "")).strip_edges()
	if entry.is_empty():
		entry = str(scene.get("entry_dialogue_id", "")).strip_edges()
	if dialogue_path.is_empty() or entry.is_empty():
		return _fail(id, "target_dialogue_missing")

	var target_panel = panel if panel != null else _active_panel()
	if target_panel == null or not target_panel.has_method("load_dialogue_file") or not target_panel.has_method("start_dialogue"):
		return _fail(id, "no_dialogue_panel")

	_transitioning = true
	transition_started.emit(id)
	GameState.apply_state_defaults(to_id, str(files.get("states", "")) if files is Dictionary else "")
	var loaded := bool(target_panel.load_dialogue_file(dialogue_path))
	var started := loaded and bool(target_panel.start_dialogue(entry))
	_transitioning = false
	if not started:
		return _fail(id, "load_failed")
	transition_finished.emit(id)
	return {"ok": true, "transition_id": id, "scene_id": to_id}


func _active_panel():
	var tree := get_tree()
	if tree == null:
		return null
	return tree.get_first_node_in_group("dialogue_panel")


func _fail(id: String, reason: String) -> Dictionary:
	transition_failed.emit(id, reason)
	return {"ok": false, "transition_id": id, "error": reason}
```

### Step 4: 注册 autoload

在 `project.godot` 的 `[autoload]` 下加入：

```ini
TransitionController="*res://Sctipt/Transition/TransitionController.gd"
```

### Step 5: 运行测试

Expected: `failures=0`。如果 `TransitionController` 未注册，先运行一次：

```bash
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --editor --quit --path "D:/Project/GodotProject/3D"
```

### Step 6: 提交

```bash
git add Sctipt/Transition/TransitionController.gd project.godot tests/test_transition_controller.gd tests/run_tests.gd
git commit -m "feat: add transition controller for chapter switching"
```

---

## Task 3: 对话节点/选项接入 transition

**Files:**
- Modify: `Text/JsonHelper.gd`
- Modify: `Dode/mainpanle.gd`
- Modify: `tests/run_tests.gd`
- Create: `tests/test_dialogue_transition.gd`

### Step 1: 写失败测试

创建 `tests/test_dialogue_transition.gd`：

```gdscript
extends RefCounted

const TEMP_DIALOGUE := "user://dialogue_transition_test.json"
const TEMP_SCENES := "user://dialogue_transition_scenes.json"


func run(t) -> void:
	JsonHelper.save_json_file(TEMP_SCENES, {
		"version": 1,
		"scenes": [
			{
				"scene_id": "B",
				"name": "B",
				"entry_dialogue_id": "B.001",
				"files": {"dialogue": TEMP_DIALOGUE, "interactions": "", "states": ""},
			},
		],
		"transitions": [
			{
				"transition_id": "go_b",
				"from": "A",
				"to": "B",
				"target_type": "chapter",
				"if": [],
			},
		],
	})
	JsonHelper.save_json_file(TEMP_DIALOGUE, [
		{"Scene": "A", "DialogueName": "A.001", "content": "走", "transition": "go_b"},
		{"Scene": "B", "DialogueName": "B.001", "content": "到了"},
	])
	TransitionController.reload(TEMP_SCENES)

	var panel = load("res://Scene/mainpanle.tscn").instantiate()
	panel.set("dialogue_path", TEMP_DIALOGUE)
	panel._ready()
	t.expect_true(panel.start_dialogue("A.001"), "启动节点转场对话")
	panel.call("_skip_typing")
	t.expect(panel.get("current_index"), 1, "节点 transition 跳到目标章节")
	var speak: RichTextLabel = panel.get_node("DialogueBox/Margin/VBox/Line/SpeakText")
	t.expect(speak.text, "到了", "显示目标入口文本")
	panel.free()

	# 选项转场
	JsonHelper.save_json_file(TEMP_DIALOGUE, [
		{"Scene": "A", "DialogueName": "A.001", "content": "", "choices": [
			{"text": "走", "transition": "go_b"},
		]},
		{"Scene": "B", "DialogueName": "B.001", "content": "到了"},
	])
	var panel2 = load("res://Scene/mainpanle.tscn").instantiate()
	panel2.set("dialogue_path", TEMP_DIALOGUE)
	panel2._ready()
	panel2.start_dialogue("A.001")
	panel2.call("_typing_finished")
	panel2.call("_on_choice_selected", {"text": "走", "transition": "go_b"})
	t.expect(panel2.get("current_index"), 1, "选项 transition 跳到目标章节")
	panel2.free()

	TransitionController.reload("res://Text/Scenes.json")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_SCENES))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_DIALOGUE))
```

注册到 `tests/run_tests.gd`。

### Step 2: 运行测试，确认失败

Expected: FAIL，节点没有 `transition` 解析/执行。

### Step 3: `JsonHelper.parse_dialogue()` 加入字段

在返回字典中加入：

```gdscript
			"transition": raw.get("transition", ""),
```

### Step 4: `mainpanle._typing_finished()` 接入节点转场

在 `if _pause_if_waiting(d): return` 之后、`_update_choices(d)` 之前加入：

```gdscript
	var transition_id := str(d.get("transition", "")).strip_edges()
	if not transition_id.is_empty():
		var result: Dictionary = TransitionController.request(transition_id, self)
		if bool(result.get("ok", false)):
			return
		push_warning("[Dialogue] 节点跳转失败 %s: %s" % [transition_id, str(result.get("error", ""))])
```

### Step 5: `mainpanle._on_choice_selected()` 接入选项转场

在 `GameState.apply_effects(choice.get("set", []))` 之后、处理 `check` 之前加入：

```gdscript
	var transition_id := str(choice.get("transition", "")).strip_edges()
	if not transition_id.is_empty():
		var result: Dictionary = TransitionController.request(transition_id, self)
		if bool(result.get("ok", false)):
			return
		push_warning("[Dialogue] 选项跳转失败 %s: %s" % [transition_id, str(result.get("error", ""))])
```

> 如果选项同时有 `check`，当前实现会先尝试转场。若希望“检定后再跳转”，把转场判断放到
> `_run_dialogue_check` 的成功/失败回调之后；第一版先按“选项 set → transition → check”顺序。

### Step 6: 运行测试

Expected: `failures=0`。

### Step 7: 提交

```bash
git add Text/JsonHelper.gd Dode/mainpanle.gd tests/test_dialogue_transition.gd tests/run_tests.gd
git commit -m "feat: support dialogue node and choice transitions"
```

---

## Task 4: 对话编辑器转场下拉

**Files:**
- Modify: `addons/dialogue_graph/dialogue_editor.gd`

### Step 1: 增加读取转场选项的 helper

在 `dialogue_editor.gd` 中加：

```gdscript
func _transition_options() -> Array:
	var out: Array = []
	var raw = JsonHelper.read_json_file("res://Text/Scenes.json")
	if not (raw is Dictionary):
		return out
	var list = raw.get("transitions", [])
	if not (list is Array):
		return out
	for item in list:
		if not (item is Dictionary):
			continue
		var id := str(item.get("transition_id", "")).strip_edges()
		if id.is_empty():
			var from_id := str(item.get("from", "")).strip_edges()
			var to_id := str(item.get("to", "")).strip_edges()
			if not from_id.is_empty() and not to_id.is_empty():
				id = "%s->%s" % [from_id, to_id]
		if id.is_empty():
			continue
		out.append({
			"id": id,
			"to": str(item.get("to", "")),
			"type": str(item.get("target_type", "chapter")),
		})
	return out


func _build_transition_picker(target: Dictionary, hint: String) -> void:
	var options := _transition_options()
	var row := HBoxContainer.new()
	inspector.add_child(row)
	var label := Label.new()
	label.text = "跳转"
	label.custom_minimum_size = Vector2(96, 0)
	row.add_child(label)
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.add_item("（不跳转）")
	for i in options.size():
		var item: Dictionary = options[i]
		opt.add_item("%s → %s (%s)" % [item["id"], item["to"], item["type"]])
	var current := str(target.get("transition", ""))
	var selected := 0
	for i in options.size():
		if str(options[i]["id"]) == current:
			selected = i + 1
			break
	opt.select(selected)
	opt.item_selected.connect(func(idx: int) -> void:
		_begin_edit()
		if idx == 0:
			target.erase("transition")
		else:
			target["transition"] = str(options[idx - 1]["id"])
		_mark_dirty()
		_commit_edit("编辑场景跳转"))
	row.add_child(opt)
	if options.is_empty():
		var hint_label := Label.new()
		hint_label.text = "  Scenes.json 里还没有转场"
		hint_label.add_theme_color_override("font_color", Color("9aa0a6"))
		inspector.add_child(hint_label)
	elif not hint.is_empty():
		var hint_label := Label.new()
		hint_label.text = "  " + hint
		hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint_label.add_theme_color_override("font_color", Color("9aa0a6"))
		inspector.add_child(hint_label)
```

### Step 2: 节点 Inspector 增加转场区块

在 `wait` 区块之后、`_build_check_editor(...)` 之前加入：

```gdscript
	# 场景跳转：线性节点播完后触发；分支节点请到选项里配置
	if not graph.has_choices(i) and graph.ending_of(i).is_empty():
		var tr_header := Label.new()
		tr_header.text = "— 场景跳转 —"
		inspector.add_child(tr_header)
		_build_transition_picker(d, "文本播放完后触发；失败时继续 links。")
```

### Step 3: 选项编辑器增加转场下拉

在 `_build_choice` / 选项编辑循环里，`_build_condition_editor(c)` 之后加入：

```gdscript
			var tr_header := Label.new()
			tr_header.text = "    场景跳转"
			inspector.add_child(tr_header)
			_build_transition_picker(c, "选中后触发；失败时继续选项 links。")
```

具体插入位置在当前「选项编辑器（仅分支节点）」循环中 `_build_condition_editor(c)` 之后。

### Step 4: 运行测试

```bash
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --path "D:/Project/GodotProject/3D" \
  --script res://tests/run_tests.gd
```

Expected: `failures=0`（测试不直接覆盖 UI，至少保证脚本可加载）。

### Step 5: 手动验证

打开对话编辑器，选中一个节点：

- 看到「— 场景跳转 —」和转场下拉；
- 选择 `leave_home` 后保存；
- 检查 JSON 中节点出现 `"transition": "leave_home"`；
- 选项里也能选择同一个转场。

### Step 6: 提交

```bash
git add addons/dialogue_graph/dialogue_editor.gd
git commit -m "feat: add transition picker to dialogue editor"
```

---

## Task 5: 文档与最终验证

**Files:**
- Modify: `docs/DATA_MAP.md`
- Modify: `docs/audits/2026-12-03-transition-system-audit.md`

**Step 1: 更新 DATA_MAP**

在对话 JSON 和运行时章节补充：

- `transition` 字段；
- `TransitionController` 职责；
- 节点/选项触发时机；
- 失败继续 `links`。

**Step 2: 更新审查文档**

在 `docs/audits/2026-12-03-transition-system-audit.md` 标记 P1/P2/P3 已实现，P4 门迁移仍待做。

**Step 3: 最终全量测试**

Expected: `failures=0`，`ALL TESTS PASSED`。

**Step 4: 提交**

```bash
git add docs/DATA_MAP.md docs/audits/2026-12-03-transition-system-audit.md
git commit -m "docs: document transition controller and dialogue transitions"
```

---

## 2. 第一版完成标准

- [ ] `Scenes.json` 转场支持 `transition_id / target_type / target_scene_path / entry_dialogue_id / transition_text`，旧数据兼容。
- [ ] `TransitionController` autoload 可解析转场并执行章节跳转。
- [ ] 对话节点 `transition` 在文本播放完后自动执行；失败继续 `links`。
- [ ] 对话选项 `transition` 在选择后执行；失败继续选项 `links`。
- [ ] 对话编辑器节点和选项都有转场下拉。
- [ ] 全量测试 `failures=0`。
- [ ] 门暂时保持原样（P4 再迁移）。

---

## 3. 后续（P4-P7，不在本计划）

- P4：门迁移为 `change_transition` + `leave_home`。
- P5：`scene / both` 类型、Godot 场景切换、pending 入口。
- P6：物品编辑器 `change_transition` Action UI、区域触发器、NPC 组件。
- P7：完整兼容性测试与文档。
