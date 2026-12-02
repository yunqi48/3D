# 通用状态与动作系统第一版 Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** 打通「定义变量 → 编辑动作 → 设置条件 → 执行动作 → 更新状态 → 刷新物品描述」的第一条完整链路，以书桌/可乐为验收案例。

**Architecture:** 复用现有 `GameState` 作为运行时状态执行器，复用现有 `set_flag` 动作格式作为第一版动作模型；新增只读的 `ActionRegistry`（动作元数据/校验）、`StateSelector`（变量下拉）和 `GameState.state_changed` 信号；物品编辑器通过 `SceneWorkspace` 获取 `StateDatabase` 的变量列表，运行时由 `tutorial_home` 监听状态变化并刷新当前物件描述。

**Tech Stack:** Godot 4.7 GDScript、自定义 headless 测试运行器（`tests/run_tests.gd`）、现有 `JsonService` 无损 JSON 读写。

---

## 0. 现状与范围

### 审查结论

代码审查报告：`docs/audits/2026-12-02-state-system-audit.md`

审查结论：现有系统已经具备「状态定义 → 条件判断 → 动作执行 → 运行时更新」的主链路，
**不要重做 StateManager / ActionExecutor**。第一版只做：

- 统一变量读取与变量下拉；
- 动作元数据与编辑期校验；
- 状态变化信号与当前物件描述刷新；
- 测试数据隔离；
- 书桌/可乐纵向切片。

### 相对上一版计划的调整

1. `InteractionValidator` 动作校验从原 Task 8 提前并入 Task 2，与 `ActionRegistry` 一起完成。
2. 原 Task 8 收窄为纯文档收尾与最终验证。
3. 明确第一版书桌/可乐采用方案 A（只做 `cola_taken`，点击书桌拿取）。
4. P1 增加：对话编辑器动作接入、动作排序/启用、删除变量即时警告、`desk_inspected` + 独立可乐热点。
5. 关键设计决策补充：条件求值暂不合并、运行时 `vars` 扁平命名空间、保留“先文本后动作”语义。

### 已有能力（不要重复造）

- `StateDatabase` / `StateEditor`：变量增删改、类型、默认值、全局/场景作用域、引用扫描。
- `GameState`：`vars`、`evaluate_conditions()`、`apply_effects()`、`apply_state_defaults()`。
- `InteractionRunner`：物件动作 `set_flag`、`skill_check`、`play_dialogue`、`unlock_hotspot`、`leave_scene`。
- 物品编辑器：物件状态、条件、结构化 `set_flag` 编辑（类型/变量/操作/值）、技能检定、技能解锁字段。
- 条件编辑器：`flag / num / str / unlocked / skill / stat`，当前为隐式 AND。

### 审查发现的主要缺口

- 条件求值有两套：`GameState.evaluate_condition()` 与 `StateTable._cond_ok()`；`unlocked` 只在后者支持。第一版不合并，只记录差异。
- 动作编辑有两套：物品面板与对话编辑器；变量名都是手输。第一版先给物品面板加变量下拉，对话编辑器放 P1。
- `InteractionValidator` 不校验 `states[].actions[]`。第一版必须接入 `ActionRegistry`。
- `GameState` 没有状态变化信号，动作修改状态后当前物件描述不会立即刷新。
- 运行时 `vars` 是扁平命名空间，全局/场景同名变量可能冲突；第一版不改，作为 P2。
- 物件模式是“先显示文本、再执行动作”；保留该语义，另加显式刷新。

### 第一版范围

- P0：统一变量读取、Set State 动作、条件判断、状态驱动描述、运行时状态更新。
- 使用现有 `set_flag` 数据格式，不引入 `{id,type,parameters}` 新格式；`Set State` 只是 UI 名称。
- 条件先保持隐式 AND；OR / 嵌套 / 条件式动作放到后续版本。
- 第一版只接入物品编辑器；对话编辑器的 `set` 动作复用同一套格式，接入放 P1。
- **书桌/可乐第一版采用方案 A**：只做 `cola_taken`，点击书桌拿取可乐，验证“状态 → 动作 → 描述刷新”链路。
  `desk_inspected` 和独立可乐热点放到 P1。

### 已知问题（本计划先修）

- `tests/test_tutorial_home.gd` 直接读取 `Text/tutorial_home_interactions.json`，会被用户正在编辑的数据影响（当前 `coat` 状态为空，导致 1 个测试失败）。
- 物品编辑器的变量名是手输的，没有从「状态」页变量列表下拉选择。
- `GameState` 没有状态变化信号，物件描述不会在动作执行后立即刷新。
- `InteractionValidator` 不校验动作参数。

---

## 1. 测试命令

所有任务使用同一个 headless 命令：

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

如果新增 `class_name`，先执行一次编辑器扫描：

```bash
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --editor --quit --path "D:/Project/GodotProject/3D"
```

---

## Task 0: 用测试固定数据隔离 `test_tutorial_home`

**Files:**
- Create: `tests/fixtures/tutorial_home_interactions.json`
- Modify: `tests/test_tutorial_home.gd:6-60`
- Modify: `Text/States/accidental_home.json`

**Step 1: 创建测试固定数据**

用当前仓库 HEAD 版本的交互文件作为基础，加入书桌/可乐用例：

```bash
cd "D:/Project/GodotProject/3D"
mkdir -p tests/fixtures
git show HEAD:Text/tutorial_home_interactions.json > tests/fixtures/tutorial_home_interactions.json
```

然后在 `tests/fixtures/tutorial_home_interactions.json` 的 `hotspots` 里替换 `desk` 为：

```json
"desk": {
  "label": "书桌",
  "mode": "object",
  "description": "",
  "content": "一张桌子，上面有你昨天买的可乐",
  "states": [
    {
      "if": [["flag", "cola_taken", "==", false]],
      "text": "一张桌子，上面有你昨天买的可乐",
      "actions": [
        {"type": "set_flag", "kind": "flag", "name": "cola_taken", "op": "set", "value": true}
      ]
    },
    {
      "if": [["flag", "cola_taken", "==", true]],
      "text": "一张桌子"
    }
  ],
  "graph": {
    "nodes": [
      {"id": "evt", "type": "hotspot_event", "pos": [0, 0]},
      {"id": "end", "type": "end", "pos": [320, 0]}
    ],
    "edges": [
      {"from": "evt", "from_pin": "exec", "to": "end", "to_pin": "exec"}
    ]
  }
}
```

在 `Text/States/accidental_home.json` 里增加 `cola_taken`（保留 `kele` 以免破坏现有数据）：

```json
{
  "version": 1,
  "scene_id": "accidental_home",
  "variables": [
    {"name": "kele", "type": "flag", "default": false, "description": ""},
    {"name": "cola_taken", "type": "flag", "default": false, "description": "是否拿走可乐"}
  ]
}
```

**Step 2: 让测试使用固定数据**

在 `tests/test_tutorial_home.gd` 中：

```gdscript
const FIXTURE := "res://tests/fixtures/tutorial_home_interactions.json"

var home = packed.instantiate()
home.set("interaction_path", FIXTURE)
home._ready()
```

`home2` 同样在 `_ready()` 前设置：

```gdscript
var home2 = packed.instantiate()
home2.set("interaction_path", FIXTURE)
DIRECTOR.pending_scene_id = "accidental_home"
DIRECTOR.pending_entry = "accidental_home.001"
home2._ready()
```

**Step 3: 运行测试**

```bash
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --path "D:/Project/GodotProject/3D" \
  --script res://tests/run_tests.gd
```

Expected: `failures=0`（之前外套数据导致的失败消失）。

**Step 4: 提交**

```bash
git add tests/fixtures/tutorial_home_interactions.json tests/test_tutorial_home.gd Text/States/accidental_home.json
git commit -m "test: isolate tutorial interaction tests from live data"
```

---

## Task 1: 统一变量定义读取接口

**Files:**
- Modify: `addons/narrative_editor/Core/StateDatabase.gd:75-110`
- Modify: `addons/narrative_editor/SceneWorkspace/StateEditor/StateEditor.gd:133-166`
- Test: `tests/test_state_database.gd`

**Step 1: 写失败测试**

在 `tests/test_state_database.gd` 的 `run(t)` 末尾追加：

```gdscript
	# 统一变量选项：供物品/对话编辑器读取
	var options: Array = db.variable_options()
	t.expect_true(options.size() > 0, "变量选项列表")
	var trust_option: Dictionary = {}
	for opt in options:
		if str(opt.get("name", "")) == "trust_level":
			trust_option = opt
			break
	t.expect(trust_option.get("type"), "num", "变量选项包含类型")
	t.expect(trust_option.get("scope"), "scene", "变量选项包含作用域")
	t.expect(db.type_of("trust_level"), "num", "type_of")
	t.expect(db.scope_of("trust_level"), "scene", "scope_of")
```

**Step 2: 运行测试，确认失败**

```bash
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --path "D:/Project/GodotProject/3D" \
  --script res://tests/run_tests.gd
```

Expected: FAIL，提示 `Invalid call. Nonexistent function 'variable_options'`。

**Step 3: 实现 `StateDatabase` 接口**

在 `StateDatabase.gd` 的 `find_any()` 之后加入：

```gdscript
## 给编辑器（物品/对话）使用的只读变量选项。
func variable_options() -> Array:
	var out: Array = []
	for entry in entries():
		var item: Dictionary = entry.get("variable", {})
		var var_name := str(item.get("name", ""))
		if var_name.is_empty():
			continue
		out.append({
			"name": var_name,
			"type": str(item.get("type", "flag")),
			"default": item.get("default", false),
			"description": str(item.get("description", "")),
			"scope": str(entry.get("scope", "scene")),
		})
	return out


func type_of(name: String) -> String:
	var found: Dictionary = find_any(name)
	if found.is_empty():
		return ""
	return str(found.get("variable", {}).get("type", ""))


func scope_of(name: String) -> String:
	var found: Dictionary = find_any(name)
	if found.is_empty():
		return ""
	return str(found.get("scope", ""))


func display_name(name: String) -> String:
	var found: Dictionary = find_any(name)
	if found.is_empty():
		return name
	var item: Dictionary = found.get("variable", {})
	return str(item.get("label", item.get("name", name)))
```

**Step 4: `StateEditor` 转发**

在 `StateEditor.gd` 的 `has_unsaved_changes()` 之前加入：

```gdscript
func variable_options() -> Array:
	return db.variable_options() if db != null else []
```

**Step 5: 运行测试**

同 Task 0 命令。Expected: `failures=0`。

**Step 6: 提交**

```bash
git add addons/narrative_editor/Core/StateDatabase.gd addons/narrative_editor/SceneWorkspace/StateEditor/StateEditor.gd tests/test_state_database.gd
git commit -m "feat: expose state variable options to editors"
```

---

## Task 2: 新增 ActionRegistry + 动作校验

**Files:**
- Create: `addons/narrative_editor/Core/ActionRegistry.gd`
- Modify: `addons/narrative_editor/Core/InteractionValidator.gd`
- Modify: `tests/run_tests.gd:3-38`
- Create: `tests/test_action_registry.gd`
- Modify: `tests/test_interaction_validator.gd`

**Step 1: 写失败测试**

创建 `tests/test_action_registry.gd`：

```gdscript
extends RefCounted

const REGISTRY := preload("res://addons/narrative_editor/Core/ActionRegistry.gd")


func run(t) -> void:
	t.expect(REGISTRY.ops_for("flag"), ["set", "toggle"], "flag 操作")
	t.expect(REGISTRY.ops_for("num"), ["set", "add"], "num 操作")
	t.expect(REGISTRY.ops_for("str"), ["set"], "str 操作")
	t.expect(REGISTRY.default_value("flag"), false, "flag 默认值")
	t.expect(REGISTRY.default_value("num"), 0, "num 默认值")
	t.expect(REGISTRY.default_value("str"), "", "str 默认值")

	var valid := {"type": "set_flag", "kind": "flag", "name": "cola_taken", "op": "set", "value": true}
	t.expect(REGISTRY.validate(valid).size(), 0, "合法动作无错误")

	var no_name := {"type": "set_flag", "kind": "flag", "name": "", "op": "set", "value": true}
	t.expect_true(_has_code(REGISTRY.validate(no_name), "action_no_variable"), "缺少变量名")

	var bad_op := {"type": "set_flag", "kind": "flag", "name": "x", "op": "add", "value": true}
	t.expect_true(_has_code(REGISTRY.validate(bad_op), "bad_action_op"), "非法操作")


func _has_code(issues: Array, code: String) -> bool:
	for issue in issues:
		if str(issue.get("code", "")) == code:
			return true
	return false
```

在 `tests/run_tests.gd` 的 `TESTS` 数组里加入：

```gdscript
	"res://tests/test_action_registry.gd",
```

**Step 2: 运行测试，确认失败**

Expected: FAIL，`ActionRegistry.gd` 不存在。

**Step 3: 创建 `ActionRegistry.gd`**

```gdscript
class_name NarrativeActionRegistry
extends RefCounted

## 第一版动作元数据。数据结构仍沿用现有 set_flag 格式：
## {"type":"set_flag","kind":"flag|num|str","name":"变量","op":"set|add|toggle","value":...}
## 后续新增动作类型时，在这里登记参数和校验规则。

const KIND_OPS := {
	"flag": ["set", "toggle"],
	"num": ["set", "add"],
	"str": ["set"],
}

const SET_FLAG := "set_flag"


static func ops_for(kind: String) -> Array:
	return KIND_OPS.get(kind, ["set"])


static func default_value(kind: String):
	match kind:
		"flag":
			return false
		"num":
			return 0
		_:
			return ""


static func normalize_set_flag(action: Dictionary) -> Dictionary:
	var kind := str(action.get("kind", "flag"))
	if not KIND_OPS.has(kind):
		kind = "flag"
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
	if type != SET_FLAG:
		return issues
	var kind := str(action.get("kind", "flag"))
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
```

**Step 4: 写 InteractionValidator 失败测试**

在 `tests/test_interaction_validator.gd` 中追加：

```gdscript
	var bad_action := {
		"hotspots": {
			"desk": {
				"mode": "object",
				"states": [{"default": true, "text": "x", "actions": [
					{"type": "set_flag", "kind": "flag", "name": "", "op": "set", "value": true}
				]}]
			}
		}
	}
	t.expect_has_issue(VALIDATOR.validate(bad_action), "action_no_variable", "校验缺少变量名")

	var bad_op := {
		"hotspots": {
			"desk": {
				"mode": "object",
				"states": [{"default": true, "text": "x", "actions": [
					{"type": "set_flag", "kind": "flag", "name": "x", "op": "add", "value": true}
				]}]
			}
		}
	}
	t.expect_has_issue(VALIDATOR.validate(bad_op), "bad_action_op", "校验非法操作")
```

**Step 5: 运行测试，确认失败**

Expected: FAIL，没有 `action_no_variable` / `bad_action_op`。

**Step 6: 接入 ActionRegistry**

在 `InteractionValidator.gd` 顶部：

```gdscript
const ACTIONS := preload("res://addons/narrative_editor/Core/ActionRegistry.gd")
```

在 `validate()` 遍历 `hotspot.states` 的位置（当前 `_validate_conditions` 之后）加入：

```gdscript
					var actions = row.get("actions", [])
					if actions is Array:
						for action in actions:
							for issue in ACTIONS.validate(action):
								_add(issues, str(issue.get("level", "error")),
									str(issue.get("code", "bad_action")),
									"%s/state%d" % [target, i + 1],
									str(issue.get("message", "")))
```

**Step 7: 运行测试**

Expected: `failures=0`。如果报 `class_name` 未注册，先执行 Task 1 的编辑器扫描命令。

**Step 8: 提交**

```bash
git add addons/narrative_editor/Core/ActionRegistry.gd addons/narrative_editor/Core/InteractionValidator.gd tests/test_action_registry.gd tests/test_interaction_validator.gd tests/run_tests.gd
git commit -m "feat: add action registry and validate interaction actions"
```

---

## Task 3: 新增可复用 StateSelector（变量下拉）

**Files:**
- Create: `addons/narrative_editor/Shared/StateSelector.gd`
- Modify: `tests/run_tests.gd`
- Create: `tests/test_state_selector.gd`

**Step 1: 写失败测试**

创建 `tests/test_state_selector.gd`：

```gdscript
extends RefCounted

const SELECTOR := preload("res://addons/narrative_editor/Shared/StateSelector.gd")


func run(t) -> void:
	var selector = SELECTOR.new()
	var picked: Array = []
	selector.variable_selected.connect(func(name: String, type: String) -> void:
		picked.append([name, type]))
	selector.set_variables([
		{"name": "cola_taken", "type": "flag", "scope": "scene"},
		{"name": "trust", "type": "num", "scope": "scene"},
	], "trust")
	t.expect(selector.selected_name(), "trust", "默认选中变量")
	t.expect(selector.selected_type(), "num", "默认选中类型")
	selector.select_variable("cola_taken")
	t.expect(selector.selected_name(), "cola_taken", "切换变量")
	t.expect(picked.size(), 1, "切换时发出信号")
	t.expect(picked[0], ["cola_taken", "flag"], "信号携带名称和类型")
	selector.free()
```

在 `tests/run_tests.gd` 中注册该测试。

**Step 2: 运行测试，确认失败**

Expected: FAIL，`StateSelector.gd` 不存在。

**Step 3: 创建 `StateSelector.gd`**

```gdscript
class_name NarrativeStateSelector
extends HBoxContainer

## 变量下拉。物品/对话编辑器共用；变量列表由 StateDatabase.variable_options() 提供。

signal variable_selected(name: String, type: String)

var variables: Array = []
var _opt: OptionButton
var _label: Label
var _block_signal := false


func _ready() -> void:
	_ensure_ui()
	_rebuild()


func _ensure_ui() -> void:
	if _opt != null:
		return
	_label = Label.new()
	_label.text = "变量"
	_label.custom_minimum_size = Vector2(110, 0)
	add_child(_label)
	_opt = OptionButton.new()
	_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_opt.item_selected.connect(_on_selected)
	add_child(_opt)


func set_variables(list: Array, selected_name := "", allowed_types: Array = []) -> void:
	variables = list.duplicate(true)
	_ensure_ui()
	_rebuild(selected_name, allowed_types)


func _rebuild(selected_name := "", allowed_types: Array = []) -> void:
	_opt.clear()
	var selected_index := -1
	for item in variables:
		if not (item is Dictionary):
			continue
		var var_name := str(item.get("name", ""))
		var var_type := str(item.get("type", "flag"))
		if var_name.is_empty():
			continue
		if not allowed_types.is_empty() and not allowed_types.has(var_type):
			continue
		var idx := _opt.item_count
		_opt.add_item("%s (%s)" % [var_name, var_type])
		_opt.set_item_metadata(idx, {"name": var_name, "type": var_type})
		if var_name == selected_name:
			selected_index = idx
	_opt.disabled = _opt.item_count == 0
	if selected_index >= 0:
		_opt.select(selected_index)
	elif _opt.item_count > 0:
		_opt.select(0)


func select_variable(name: String) -> void:
	if _opt == null:
		return
	for i in _opt.item_count:
		var meta = _opt.get_item_metadata(i)
		if meta is Dictionary and str(meta.get("name", "")) == name:
			_opt.select(i)
			return


func selected_name() -> String:
	if _opt == null or _opt.selected < 0:
		return ""
	var meta = _opt.get_item_metadata(_opt.selected)
	return str(meta.get("name", "")) if meta is Dictionary else ""


func selected_type() -> String:
	if _opt == null or _opt.selected < 0:
		return ""
	var meta = _opt.get_item_metadata(_opt.selected)
	return str(meta.get("type", "")) if meta is Dictionary else ""


func _on_selected(idx: int) -> void:
	if _block_signal:
		return
	var meta = _opt.get_item_metadata(idx)
	if meta is Dictionary:
		variable_selected.emit(str(meta.get("name", "")), str(meta.get("type", "")))
```

**Step 4: 运行测试**

Expected: `failures=0`。

**Step 5: 提交**

```bash
git add addons/narrative_editor/Shared/StateSelector.gd tests/test_state_selector.gd tests/run_tests.gd
git commit -m "feat: add reusable state selector"
```

---

## Task 4: `GameState.state_changed` 信号

**Files:**
- Modify: `Sctipt/GameState.gd:13-20, 220-227`
- Modify: `tests/run_tests.gd`
- Create: `tests/test_game_state.gd`

**Step 1: 写失败测试**

创建 `tests/test_game_state.gd`：

```gdscript
extends RefCounted

func run(t) -> void:
	var changes: Array = []
	var handler := func(name: String, old_value, new_value) -> void:
		changes.append([name, old_value, new_value])
	GameState.state_changed.connect(handler)
	GameState.vars.erase("signal_probe")
	GameState.apply_effects([["flag", "signal_probe", "set", true]])
	t.expect(changes.size(), 1, "状态变化发出信号")
	t.expect(changes[0][0], "signal_probe", "信号变量名")
	t.expect(changes[0][1], null, "旧值")
	t.expect(changes[0][2], true, "新值")
	GameState.apply_effects([["flag", "signal_probe", "set", true]])
	t.expect(changes.size(), 1, "值不变不重复发信号")
	GameState.state_changed.disconnect(handler)
	GameState.vars.erase("signal_probe")
```

注册到 `tests/run_tests.gd`。

**Step 2: 运行测试，确认失败**

Expected: FAIL，`Invalid access to property or key 'state_changed'`。

**Step 3: 实现信号**

在 `GameState.gd` 的 `signal check_resolved(...)` 后加入：

```gdscript
## 任一剧情变量发生变化时发出，供场景表现刷新。
signal state_changed(var_name: String, old_value, new_value)
```

在 `_set_var()` 中：

```gdscript
func _set_var(var_name: String, value) -> void:
	var old = vars.get(var_name, null)
	vars[var_name] = value
	if old != value:
		state_changed.emit(var_name, old, value)
		var dbg := get_node_or_null("/root/Debug") if is_inside_tree() else null
		if dbg != null and dbg.has_method("log_change"):
			dbg.log_change(var_name, old, value, "GameState")
```

**Step 4: 运行测试**

Expected: `failures=0`。

**Step 5: 提交**

```bash
git add Sctipt/GameState.gd tests/test_game_state.gd tests/run_tests.gd
git commit -m "feat: emit state_changed signal from GameState"
```

---

## Task 5: 物品编辑器变量下拉

**Files:**
- Modify: `addons/dialogue_graph/scene_interaction_panel.gd`
- Modify: `addons/narrative_editor/SceneWorkspace/SceneWorkspace.gd:143-165, 303-318`
- Modify: `tests/test_scene_interaction_panel.gd`

**Step 1: 写失败测试**

在 `tests/test_scene_interaction_panel.gd` 的 `run(t)` 末尾追加：

```gdscript
	panel.set_state_variables([
		{"name": "cola_taken", "type": "flag", "scope": "scene"},
		{"name": "trust", "type": "num", "scope": "scene"},
	])
	panel.focus_hotspot("desk")
	var selectors: Array = []
	_collect_selectors(panel.get("_inspector"), selectors)
	t.expect_true(selectors.size() > 0, "物品编辑器出现变量下拉")
	t.expect_true(selectors[0].selected_name() in ["cola_taken", "trust"], "变量下拉有值")


func _collect_selectors(node: Node, out: Array) -> void:
	for child in node.get_children():
		if child is NarrativeStateSelector:
			out.append(child)
		_collect_selectors(child, out)
```

> 注意：测试文件顶部需要能解析 `NarrativeStateSelector`。如果 class_name 未注册，先跑编辑器扫描。

**Step 2: 运行测试，确认失败**

Expected: FAIL，`set_state_variables` 不存在。

**Step 3: 物品编辑器接入**

在 `scene_interaction_panel.gd` 顶部增加 preload：

```gdscript
const STATE_SELECTOR := preload("res://addons/narrative_editor/Shared/StateSelector.gd")
```

增加成员：

```gdscript
var _state_variables: Array = []
```

在 `open_file()` 前加入：

```gdscript
## 由 SceneWorkspace 注入当前场景可用的变量定义。
func set_state_variables(list: Array) -> void:
	_state_variables = list.duplicate(true)
	if current_kind == "hotspot" and str(_hs(current_id).get("mode", "")) == "object":
		_build_object_inspector()
```

在 `_build_set_flag_editor()` 里，把“变量名”的 `LineEdit` 替换为：

```gdscript
	var name_row := HBoxContainer.new()
	box.add_child(name_row)
	if _state_variables.is_empty():
		var name_label := Label.new()
		name_label.text = "变量名"
		name_label.custom_minimum_size = Vector2(110, 0)
		name_row.add_child(name_label)
		var name_edit := LineEdit.new()
		name_edit.text = str(action.get("name", ""))
		name_edit.placeholder_text = "例如 cola_taken"
		name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_edit.text_changed.connect(func(t: String) -> void:
			_update_set_flag(row, index, "name", t.strip_edges(), actions_edit))
		name_row.add_child(name_edit)
	else:
		var selector = STATE_SELECTOR.new()
		selector.set_variables(_state_variables, str(action.get("name", "")))
		selector.variable_selected.connect(func(var_name: String, var_type: String) -> void:
			action["name"] = var_name
			if SET_FLAG_KINDS.has(var_type):
				action["kind"] = var_type
				action["op"] = "set"
				action["value"] = _set_flag_default_value(var_type)
			_sync_actions_text(row.get("actions", []), actions_edit)
			_mark_changed()
			_build_object_inspector())
		name_row.add_child(selector)
```

> 注意：`_sync_actions_text` 期望 `Array`；`row.get("actions", [])` 需要确认是数组。若为 `null`，用 `row["actions"] as Array`。可先写：
> ```gdscript
> var acts = row.get("actions", [])
> if acts is Array:
>     _sync_actions_text(acts, actions_edit)
> ```

**Step 4: `SceneWorkspace` 注入变量**

在 `SceneWorkspace.gd::set_context()` 中 `_state_editor.set_context(ctx)` 之后加入：

```gdscript
	_sync_interaction_state_variables()
```

新增方法：

```gdscript
func _sync_interaction_state_variables() -> void:
	if _interaction_editor != null and _interaction_editor.has_method("set_state_variables"):
		_interaction_editor.set_state_variables(_state_editor.variable_options())
```

在 `_on_editor_history_changed()` 中调用：

```gdscript
	_sync_interaction_state_variables()
```

**Step 5: 运行测试**

Expected: `failures=0`。

**Step 6: 提交**

```bash
git add addons/dialogue_graph/scene_interaction_panel.gd addons/narrative_editor/SceneWorkspace/SceneWorkspace.gd tests/test_scene_interaction_panel.gd
git commit -m "feat: choose state variables from dropdown in item editor"
```

---

## Task 6: 状态变化后刷新当前物件描述

**Files:**
- Modify: `Dode/tutorial_home.gd`
- Modify: `tests/test_tutorial_home.gd`

**Step 1: 写失败测试**

在 `tests/test_tutorial_home.gd` 的 `home` 测试段追加：

```gdscript
	# 点击书桌：先显示“有可乐”，动作设置 cola_taken=true 后同一帧刷新为“一张桌子”
	GameState.vars["cola_taken"] = false
	home.call("_on_hotspot", "desk")
	t.expect_true(bool(GameState.vars.get("cola_taken", false)), "书桌点击设置 cola_taken")
	var panel_node = home.get_node("DialoguePanel")
	var speak: RichTextLabel = panel_node.get_node("DialogueBox/Margin/VBox/Line/SpeakText")
	t.expect(speak.text, "一张桌子", "动作执行后描述立即刷新")
```

**Step 2: 运行测试，确认失败**

Expected: FAIL，`speak.text` 仍是“一张桌子，上面有你昨天买的可乐”。

**Step 3: 接入 `state_changed`**

在 `tutorial_home.gd` 顶部增加：

```gdscript
const STATE_TABLE := preload("res://Sctipt/SceneInteraction/StateTable.gd")
```

在 `_ready()` 中 `_connect_hotspots()` 之后加入：

```gdscript
	GameState.state_changed.connect(_on_state_changed)
```

新增函数：

```gdscript
func _on_state_changed(_var_name: String, _old_value, _new_value) -> void:
	if _panel == null or _panel.is_active():
		return
	if _active_hotspot.is_empty():
		return
	_refresh_active_description()


func _refresh_active_description() -> void:
	var hotspot := _hs(_active_hotspot)
	var states = hotspot.get("states", [])
	if not (states is Array) or states.is_empty():
		return
	var row: Dictionary = STATE_TABLE.find_row(states, {
		"vars": GameState.vars,
		"sheet": CharacterDB.active_sheet(),
		"unlocked": {"spot": _spot_unlocked, "listen": _listen_unlocked},
	})
	var text := str(row.get("text", ""))
	if text.is_empty():
		text = str(hotspot.get("content", hotspot.get("description", "")))
	if text.is_empty():
		return
	_show_observation(_active_label, text)
```

**Step 4: 运行测试**

Expected: `failures=0`。

**Step 5: 提交**

```bash
git add Dode/tutorial_home.gd tests/test_tutorial_home.gd
git commit -m "feat: refresh active object description on state change"
```

---

## Task 7: 正式数据接入书桌/可乐案例

> 第一版采用方案 A：只做 `cola_taken`，点击书桌拿取可乐。
> `desk_inspected` 和独立 `HotspotCola` 放到 P1，避免第一版同时改场景 UI。

**Files:**
- Modify: `Text/States/accidental_home.json`
- Modify: `Text/tutorial_home_interactions.json`（`desk`）

**Step 1: 状态文件**

把 `desk` 相关变量统一为：

```json
{
  "version": 1,
  "scene_id": "accidental_home",
  "variables": [
    {"name": "cola_taken", "type": "flag", "default": false, "description": "是否拿走可乐"}
  ]
}
```

> 如果仍想保留 `kele`，可以同时保留；但 `desk` 的动作和条件统一引用 `cola_taken`。

**Step 2: 交互数据**

把 `desk.states` 改为：

```json
"states": [
  {
    "if": [["flag", "cola_taken", "==", false]],
    "text": "一张桌子，上面有你昨天买的可乐",
    "actions": [
      {"type": "set_flag", "kind": "flag", "name": "cola_taken", "op": "set", "value": true}
    ]
  },
  {
    "if": [["flag", "cola_taken", "==", true]],
    "text": "一张桌子"
  }
]
```

**Step 3: 运行完整测试**

Expected: `failures=0`。

**Step 4: 手动验证**

运行 `Scene/tutorial_home.tscn`：

1. 初始 `cola_taken=false`；
2. 点书桌，对话框显示“一张桌子，上面有你昨天买的可乐”，随后立即变为“一张桌子”；
3. 再点书桌，保持“一张桌子”；
4. 按 F3，`cola_taken = true`。

**Step 5: 提交**

```bash
git add Text/States/accidental_home.json Text/tutorial_home_interactions.json
git commit -m "data: add desk/cola state action example"
```

---

## Task 8: 文档收尾与最终验证

**Files:**
- Modify: `docs/DATA_MAP.md`
- Modify: `docs/plans/2026-12-02-state-action-system.md`（勾选进度）

> 动作校验已在 Task 2 完成；本任务不再改代码。

**Step 1: 更新数据地图**

在 `docs/DATA_MAP.md` 的「状态修改系统相关入口」补充：

- `addons/narrative_editor/Core/ActionRegistry.gd`：动作元数据与校验；
- `addons/narrative_editor/Shared/StateSelector.gd`：变量下拉；
- `GameState.state_changed`：状态变化通知；
- `InteractionValidator` 现在会校验 `states[].actions[]`。

**Step 2: 勾选本计划进度**

把「2. 第一版完成标准」中已完成项打勾，并记录测试结果：

```text
checks=<N> failures=0
ALL TESTS PASSED
```

**Step 3: 运行最终全量测试**

```bash
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --path "D:/Project/GodotProject/3D" \
  --script res://tests/run_tests.gd
```

Expected: `failures=0`。

**Step 4: 提交**

```bash
git add docs/DATA_MAP.md docs/plans/2026-12-02-state-action-system.md
git commit -m "docs: update state system data map and plan progress"
```

---

## 2. 第一版完成标准

- [x] `tests/test_state_database.gd` 覆盖变量选项接口。
- [x] `tests/test_action_registry.gd` 覆盖动作校验。
- [x] `tests/test_interaction_validator.gd` 覆盖 `states[].actions[]` 校验。
- [x] `tests/test_state_selector.gd` 覆盖变量下拉。
- [x] `tests/test_game_state.gd` 覆盖 `state_changed`。
- [x] 物品编辑器可以用下拉选择变量，不再手输。
- [x] 点击书桌设置 `cola_taken=true`，描述立即刷新为“一张桌子”。
- [x] `tests/run_tests.gd` 全部通过，`failures=0`。
- [x] `docs/DATA_MAP.md` 与实际代码一致。
- [x] `docs/audits/2026-12-02-state-system-audit.md` 的 P0 缺口全部关闭。

最终验证（2026-12-02）：

```text
checks=529 failures=0
ALL TESTS PASSED
```

书桌/可乐实机数据 headless 验证：初始 `cola_taken=false`，点击书桌后立即变为 `true`，
对话框文本直接刷新为“一张桌子”；再次点击保持“一张桌子”。

---

## 3. 后续版本（不在第一版实现）

| 优先级 | 功能 | 说明 |
|---|---|---|
| P1 | 对话编辑器接入动作编辑 | 对话 `set` 使用同一套变量下拉/校验，但保留 `[kind,name,op,value]` 格式 |
| P1 | 动作排序、启用/禁用、说明 | 现有数组顺序即执行顺序；补 UI 与 `enabled` 运行时支持 |
| P1 | 删除被引用变量时即时警告 | 目前只在事后校验中出现 |
| P1 | `desk_inspected` + 独立可乐热点 | 需要改 `tutorial_home.tscn`，第一版先只做 `cola_taken` |
| P1 | Toggle State / 数值增减 UI | 运行时已支持 `flag/toggle`、`num/add`，补可视化 |
| P2 | OR / 条件嵌套 | 需要升级条件数据结构，保持旧数组兼容 |
| P2 | 统一 `ConditionEvaluator` | 合并 `GameState` 与 `StateTable` 的条件逻辑 |
| P2 | 运行时作用域命名空间 | 解决全局/场景同名变量冲突 |
| P2 | 动作事务与执行结果 | `ActionExecutor` 返回成功/失败列表，支持部分失败处理 |
| P2 | 变量 `label` 显示名、引用批量重命名 | 变量 `name` 继续作为稳定 ID |
| P3 | 对象显隐 `set_visibility` | 需要给热点/场景对象增加稳定 ID |
| P3 | 物品库存、复杂条件、调试工具 | 依赖稳定的状态/动作模型后再做 |

### 关键设计决策

1. **不新建 `set_state` 存储格式**：第一版继续用 `set_flag`，`Set State` 只是 UI 文案；避免迁移现有数据。
2. **不新建 `StateManager` 类**：运行时继续用 `GameState`；编辑器继续用 `StateDatabase`；通过 `variable_options()` 和 `state_changed` 连接。
3. **不新建 `ActionExecutor` 类**：运行时继续用 `GameState.apply_effects()`；`ActionRegistry` 只做元数据和校验。
4. **条件先保持 AND**：`NarrativeConditionEditor`、`StateTable`、`GameState.evaluate_conditions` 当前都是隐式 AND；OR 需要统一升级，放 P2。
5. **条件求值暂不合并**：`GameState` 与 `StateTable` 保留两套实现；第一版只记录差异，P2 再统一。
6. **测试数据隔离**：`test_tutorial_home` 使用 `tests/fixtures/`，不再依赖用户正在编辑的 `Text/tutorial_home_interactions.json`。
7. **保留“先显示文本、再执行动作”**：动作执行后通过 `state_changed` 显式刷新当前物件描述，不改变原有执行顺序。
8. **运行时 `vars` 暂不区分作用域**：全局/场景变量继续合并到同一个字典；同名冲突风险作为 P2 记录。
9. **书桌/可乐第一版用方案 A**：只做 `cola_taken`，点击书桌拿取可乐；`desk_inspected` 和独立可乐热点放 P1。
