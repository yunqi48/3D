# 全局技能鉴定系统 Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** 在现有 Godot 视觉小说项目中实现一套全局单例的鉴定系统：Tab 呼出技能栏，自由探索时点击/拖动技能到合法目标，扣除角色卡资源，所有技能结果和**对话节点/选项检定**都走同一个全局检定系统，结果内容由现有 InteractionRunner 执行。

**Architecture:** `SkillManager` 是全局 autoload 单例，统一管理技能配置、状态机、资源扣除、目标注册、执行器、对话检定入口和**唯一的检定结果卡**。`SkillToolbar` 作为它的 CanvasLayer 子节点全局存在；场景通过 `SkillSceneAdapter` 注册对话桥接、热点目标、锁定状态和 runner 工厂。`InteractionRunner` 增加技能图入口和带原因的终止信号；技能图内部继续使用现有 `skill_check` / `show_text` / `set_flag` / `play_dialogue` / `unlock_hotspot` / `change_transition` 节点。`mainpanle` 不再自己创建结果卡，所有 `check` 都委托给 `SkillManager.request_check()`。

**Tech Stack:** Godot 4.8 / GDScript / 现有 `GameState`、`InteractionRunner`、`DialoguePanel`、`TransitionController`。

---

## 0. 已确认的产品决策

这些决策已经由用户确认，执行时不要重新讨论：

1. **资源来源：选项 B**。资源直接放在 CoC 角色卡里；把 `CharacterSheet` 改成可读可修改，技能执行从当前角色卡扣除。不要用 `GameState.vars` 当技能资源主存储。
2. **鉴定系统只保留一个，全局单例**。所有检定——包括技能检定、交互图 `skill_check`、对话节点 `check`、选项 `check`——都使用 `SkillManager` 的唯一全局结果卡；不再保留 `mainpanle` 自己的 `CheckPopup`，也不再保留 tutorial 的 `ResultPopup` 技能路径。
3. **扣费时机**：`InteractionRunner` 成功接受技能执行请求后扣费。之后无论鉴定失败、主动取消、异常终止还是场景切换，都**不退还**。
4. **SkillManager 是全局 autoload 单例**。场景切换不销毁它；场景通过适配器注册/注销。
5. 其他采用上一轮推荐默认值：
   - Tab 由 `InputManager` 统一管理，加打开闸门；删除 `tutorial_home` 里重复的 Tab 处理。
   - 对话 active、对话 wait、场景切换、技能执行期间禁止打开技能栏。
   - 执行期间技能栏隐藏；执行结束若 Tab 仍为打开状态且允许，再恢复。
   - 旧的 `skill_success_actions` / `_unlock_skill` 路径迁移到 `skill_graphs`。
   - 拖拽使用全屏 DragLayer，不依赖 Button 原生拖放。
   - 第一版只接入 tutorial 房间；3D 主场景后续再接入。

## 1. 当前项目状态（执行前必读）

- 当前分支：`feature/coc-character-system`
- 代码基线：`2b4b028 feat: add event-driven exploration and narrative interaction updates`
- 计划提交：以包含本文件的 `docs:` 提交为起点
- 测试基线：`checks=922 failures=0`，`ALL TESTS PASSED`
- Godot 可执行文件（本机）：
  `D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe`
- 项目路径：`D:/Project/GodotProject/3D`

关键现有文件：

```
Sctipt/GameState.gd                         # variables / conditions / effects / roll_check
Sctipt/CharacterDB.gd                       # Characters.json 读取与保存
Sctipt/CoC/CharacterSheet.gd                # 角色卡只读包装（本次改成可写资源）
Sctipt/SceneInteraction/InteractionRunner.gd# 交互图解释器
Sctipt/InputManager.gd                      # Tab / ADVANCE / 鼠标模式
Sctipt/Transition/TransitionController.gd   # 章节/场景切换
Sctipt/SceneDirector.gd                     # Scenes.json 场景流
Dode/mainpanle.gd                           # 对话面板
Dode/tutorial_home.gd                       # 教程房间、热点、旧技能面板
Dode/CheckPopup.gd                          # 现有检定结果卡
Scene/tutorial_home.tscn                    # 教程场景
Text/Characters.json                        # 角色卡数据
Text/tutorial_home_interactions.json        # 教程热点/交互图
Text/Skills.json                            # 本计划新增
docs/JSON_AUTHORING_GUIDE.md                # 数据制作文档
tests/run_tests.gd                          # headless 测试入口
```

常用命令：

```bash
cd "D:/Project/GodotProject/3D"

# 改 class_name / autoload 后先让 Godot 注册全局类
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --editor --quit --path "D:/Project/GodotProject/3D"

# 全量测试
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --path "D:/Project/GodotProject/3D" --script res://tests/run_tests.gd
```

**执行要求：**

- 每个 Task 按 TDD 顺序：先写失败测试 → 跑失败 → 最小实现 → 跑通过 → 提交。
- 每个 Task 单独 `git commit`，不要把所有阶段合成一个提交。
- 不要修改 `docs/plans/` 之外的文档来“解释实现”；按本计划做。
- 不要绕过 `SkillManager` 启动技能；UI 只能调用 `SkillManager.request_execute()`。
- 不允许新增第二套对话/剧情执行器或第二套技能结果卡。

---

## Task 1: 让 CharacterSheet 支持可读写的资源

**Files:**
- Modify: `Sctipt/CoC/CharacterSheet.gd`
- Modify: `Sctipt/CharacterDB.gd`
- Test: `tests/test_character_resources.gd`

**Step 1: 写失败测试**

创建 `tests/test_character_resources.gd`：

```gdscript
extends RefCounted

## 角色卡资源：读取派生值、写入覆盖值、扣除、保存路径可替换。

const SheetScript = preload("res://Sctipt/CoC/CharacterSheet.gd")
const TEMP_PATH := "user://characters_resources_test.json"


func run(t) -> void:
	var old_path := CharacterDB.path
	CharacterDB.path = TEMP_PATH
	JsonHelper.save_json_file(TEMP_PATH, [
		{
			"pid": 2,
			"name": "测试调查员",
			"is_player": true,
			"sheet": {
				"age": 30,
				"characteristics": {"STR": 60, "CON": 60, "SIZ": 55, "DEX": 75, "POW": 60, "EDU": 55},
				"luck": 45,
				"skills": {},
				"credit_rating": 15,
			},
		},
	])
	CharacterDB.reload()
	var sheet = CharacterDB.active_sheet()
	t.expect_true(sheet != null, "读取玩家角色卡")
	t.expect(sheet.resource_value("MP"), 12, "MP 回退到派生值")
	t.expect(sheet.resource_value("HP"), 11, "HP 回退到派生值")
	t.expect(sheet.resource_value("LUCK"), 45, "LUCK 回退到 luck")
	t.expect_true(sheet.spend_resource("MP", 3), "MP 足够时扣除成功")
	t.expect(sheet.resource_value("MP"), 9, "MP 扣除正确")
	t.expect_false(sheet.spend_resource("MP", 100), "资源不足时不扣除")
	t.expect(sheet.resource_value("MP"), 9, "资源不足后数值不变")
	sheet.set_resource("MP", 7)
	t.expect(sheet.resource_value("MP"), 7, "set_resource 写入覆盖值")
	t.expect_true(CharacterDB.save_active(), "保存当前角色卡")
	CharacterDB.reload()
	sheet = CharacterDB.active_sheet()
	t.expect(sheet.resource_value("MP"), 7, "保存后重新读取保留资源值")

	CharacterDB.path = old_path
	CharacterDB.reload()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_PATH))
```

**Step 2: 跑测试确认失败**

Run:
```bash
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --path "D:/Project/GodotProject/3D" --script res://tests/run_tests.gd
```
Expected: 新测试文件还没有加入 `run_tests.gd`，或 `resource_value` 不存在导致失败。先把测试加入 `tests/run_tests.gd` 的 `TESTS` 数组，再加：

```gdscript
"res://tests/test_character_resources.gd",
```

Expected: FAIL，`resource_value` / `spend_resource` 不存在。

**Step 3: 修改 CharacterSheet**

在 `Sctipt/CoC/CharacterSheet.gd` 增加：

```gdscript
## 角色卡运行时资源：优先 resources 里的覆盖值，其次派生值/luck。
func resources() -> Dictionary:
	if not (data.get("sheet") is Dictionary):
		data["sheet"] = {}
	var s: Dictionary = data["sheet"]
	if not (s.get("resources") is Dictionary):
		s["resources"] = {}
	return s["resources"]


func resource_value(name: String) -> int:
	var res := resources()
	if res.has(name):
		return int(res[name])
	match name:
		"HP", "MP", "SAN":
			return int(derived().get(name, 0))
		"LUCK":
			return luck()
		_:
			return 0


func set_resource(name: String, value: int) -> void:
	resources()[name] = maxi(0, value)
	GameState.notify_sheet_changed()


func spend_resource(name: String, amount: int) -> bool:
	if amount <= 0:
		return true
	var current := resource_value(name)
	if current < amount:
		return false
	set_resource(name, current - amount)
	return true
```

注意：`from_dict()` 里 `s.data = raw` 没有深拷贝，所以改 `sheet` 会改到 `CharacterDB._cache` 里的字典。

**Step 4: 修改 CharacterDB**

在 `Sctipt/CharacterDB.gd` 增加可替换路径与保存当前角色：

```gdscript
static var path := PATH


static func reload() -> void:
	var data = JsonHelper.read_json_file(path)
	_cache = data if data is Array else []
	_loaded = true


static func save_all(items: Array) -> bool:
	# ... 原有校验逻辑不变 ...
	if not JsonHelper.save_json_file(path, items):
		return false
	_cache = items.duplicate(true)
	_loaded = true
	return true


static func save_active() -> bool:
	return save_all(_cache)
```

把原来的 `JsonHelper.read_json_file(PATH)` / `JsonHelper.save_json_file(PATH, items)` 改成 `path`。`PATH` 常量保留作为默认值。

**Step 5: 跑测试**

Run:
```bash
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --path "D:/Project/GodotProject/3D" --script res://tests/run_tests.gd
```
Expected: 新测试 PASS，其他测试仍 PASS。

**Step 6: Commit**

```bash
git add Sctipt/CoC/CharacterSheet.gd Sctipt/CharacterDB.gd tests/test_character_resources.gd tests/run_tests.gd
git commit -m "feat: make character sheet resources mutable"
```

---

## Task 2: InputManager 的 Tab 闸门与拖拽指针保持

**Files:**
- Modify: `Sctipt/InputManager.gd`
- Modify: `Sctipt/Transition/TransitionController.gd`
- Modify: `Sctipt/SceneDirector.gd`
- Test: `tests/test_input_ui_gate.gd`

**Step 1: 写失败测试**

创建 `tests/test_input_ui_gate.gd`：

```gdscript
extends RefCounted


func run(t) -> void:
	InputManager.ui_open_gate = Callable()
	InputManager.set_ui_open(false)
	var events: Array = []
	var cb := func(open: bool) -> void: events.append(open)
	InputManager.ui_toggled.connect(cb)

	# 闸门拒绝打开
	InputManager.ui_open_gate = func() -> bool: return false
	InputManager.toggle_ui_for_test()
	t.expect_false(InputManager.ui_open(), "闸门拒绝时不打开")
	t.expect(events.size(), 0, "闸门拒绝时不发 ui_toggled")

	# 闸门允许打开
	InputManager.ui_open_gate = func() -> bool: return true
	InputManager.toggle_ui_for_test()
	t.expect_true(InputManager.ui_open(), "闸门允许时打开")
	t.expect(events, [true], "打开时发信号")

	# 拖拽保持指针可见
	InputManager.set_ui_open(false)
	InputManager.hold_cursor("skill_drag")
	t.expect_true(InputManager.cursor_should_unlock(), "拖拽按住时指针解锁")
	InputManager.release_cursor("skill_drag")
	t.expect_false(InputManager.cursor_should_unlock(), "释放后恢复")

	InputManager.ui_toggled.disconnect(cb)
	InputManager.ui_open_gate = Callable()
	InputManager.set_ui_open(false)
```

**Step 2: 跑测试确认失败**

加入 `run_tests.gd`，运行全量测试。Expected: FAIL，缺少 `ui_open_gate` / `set_ui_open` / `toggle_ui_for_test` / `hold_cursor` / `cursor_should_unlock`。

**Step 3: 实现 InputManager API**

在 `Sctipt/InputManager.gd` 增加：

```gdscript
## 打开 UI 前的许可回调；返回 false 时 Tab 不改变 UI 状态。
var ui_open_gate: Callable = Callable()
## 拖拽等临时保持指针可见的来源。
var _cursor_holds: Dictionary = {}


func set_ui_open(open: bool) -> void:
	if _ui_open == open:
		return
	_ui_open = open
	ui_toggled.emit(open)
	_update_cursor()


func hold_cursor(source: String) -> void:
	_cursor_holds[source] = true
	_update_cursor()


func release_cursor(source: String) -> void:
	_cursor_holds.erase(source)
	_update_cursor()


func cursor_should_unlock() -> bool:
	return _ui_open or not _cursor_holds.is_empty()


## 仅测试用：模拟一次 Tab 点按。
func toggle_ui_for_test() -> void:
	if not _ui_open and ui_open_gate.is_valid() and not bool(ui_open_gate.call()):
		return
	_ui_open = not _ui_open
	ui_toggled.emit(_ui_open)
	_update_cursor()
```

修改 `_handle_cursor_toggle()`：

```gdscript
func _handle_cursor_toggle(event: InputEvent) -> void:
	if event.is_action_pressed(SHOW_CURSOR_SWITCH):
		if not _ui_open and ui_open_gate.is_valid() and not bool(ui_open_gate.call()):
			return
		_ui_open = not _ui_open
		ui_toggled.emit(_ui_open)
		_update_cursor()
		print("[InputManager] UI 指针解锁：%s" % _ui_open)
```

修改 `_update_cursor()`：

```gdscript
func _update_cursor() -> void:
	var unlock := cursor_should_unlock()
	if not unlock and Input.is_action_pressed(SHOW_CURSOR_PRESS):
		unlock = true
	_apply_cursor_mode(unlock)
```

**Step 4: TransitionController / SceneDirector 查询与信号**

`Sctipt/Transition/TransitionController.gd` 增加：

```gdscript
func is_transitioning() -> bool:
	return _transitioning
```

`Sctipt/SceneDirector.gd` 增加：

```gdscript
signal scene_change_started(path: String)
```

在 `_enter_scene()` 的 `get_tree().change_scene_to_file(godot_scene_path)` 之前：

```gdscript
scene_change_started.emit(godot_scene_path)
if is_inside_tree():
	get_tree().change_scene_to_file(godot_scene_path)
```

**Step 5: 跑测试**

Expected: 新测试 PASS，全量测试 PASS。

**Step 6: Commit**

```bash
git add Sctipt/InputManager.gd Sctipt/Transition/TransitionController.gd Sctipt/SceneDirector.gd tests/test_input_ui_gate.gd tests/run_tests.gd
git commit -m "feat: add skill UI input gate and cursor hold"
```

---

## Task 3: SkillConfig 与 Text/Skills.json

**Files:**
- Create: `Text/Skills.json`
- Create: `Sctipt/Skills/SkillConfig.gd`
- Test: `tests/test_skill_config.gd`

**Step 1: 写数据文件**

`Text/Skills.json`：

```json
{
  "version": 1,
  "skills": {
    "侦查": {
      "display_name": "侦查",
      "mode": "drag",
      "target_kinds": ["hotspot"],
      "cost": {"resource": "MP", "amount": 1},
      "interaction": {"default_graph": ""}
    },
    "聆听": {
      "display_name": "聆听",
      "mode": "drag",
      "target_kinds": ["hotspot"],
      "cost": {"resource": "MP", "amount": 1},
      "interaction": {"default_graph": ""}
    }
  }
}
```

**Step 2: 写失败测试**

创建 `tests/test_skill_config.gd`：

```gdscript
extends RefCounted

const Config := preload("res://Sctipt/Skills/SkillConfig.gd")


func run(t) -> void:
	t.expect_true(Config.reload(), "加载 Skills.json")
	t.expect_false(Config.get_skill("不存在").size() > 0, "未知技能为空")
	var spot := Config.get_skill("侦查")
	t.expect(spot.get("mode"), "drag", "侦查是拖动型")
	t.expect(spot.get("target_kinds"), ["hotspot"], "侦查目标类型")
	t.expect(spot.get("cost"), {"resource": "MP", "amount": 1}, "侦查消耗")
	t.expect_true(Config.accepts_target("侦查", "hotspot"), "hotspot 合法")
	t.expect_false(Config.accepts_target("侦查", "actor"), "actor 不合法")
	t.expect(Config.mode("侦查"), "drag", "mode 访问器")
	t.expect(Config.mode("不存在"), "instant", "未知技能回退 instant")
```

**Step 3: 实现 SkillConfig**

创建 `Sctipt/Skills/SkillConfig.gd`：

```gdscript
class_name SkillConfig
extends RefCounted

## 技能配置：Text/Skills.json。
## 这里只做数据读取与基础校验，不持有运行状态。

const PATH := "res://Text/Skills.json"

static var _cache: Dictionary = {}
static var _loaded := false


static func reload() -> bool:
	var raw = JsonHelper.read_json_file(PATH)
	if not (raw is Dictionary):
		_cache = {}
		_loaded = true
		return false
	_cache = raw.get("skills", {})
	_loaded = true
	return _cache is Dictionary


static func all() -> Dictionary:
	if not _loaded:
		reload()
	return _cache


static func get_skill(skill_id: String) -> Dictionary:
	var s = all().get(skill_id, {})
	return s if s is Dictionary else {}


static func mode(skill_id: String) -> String:
	var m := str(get_skill(skill_id).get("mode", "instant"))
	return m if m in ["instant", "drag"] else "instant"


static func target_kinds(skill_id: String) -> Array:
	var kinds = get_skill(skill_id).get("target_kinds", [])
	return kinds if kinds is Array else []


static func accepts_target(skill_id: String, kind: String) -> bool:
	return target_kinds(skill_id).has(kind)


static func cost(skill_id: String) -> Dictionary:
	var c = get_skill(skill_id).get("cost", {})
	return c if c is Dictionary else {}


static func default_graph_id(skill_id: String) -> String:
	var interaction = get_skill(skill_id).get("interaction", {})
	if not (interaction is Dictionary):
		return ""
	return str(interaction.get("default_graph", "")).strip_edges()
```

**Step 4: 跑测试**

把测试加入 `run_tests.gd`，运行全量测试。Expected: PASS。

**Step 5: Commit**

```bash
git add Text/Skills.json Sctipt/Skills/SkillConfig.gd tests/test_skill_config.gd tests/run_tests.gd
git commit -m "feat: add skill config data and loader"
```

---

## Task 4: InteractionRunner 的技能图入口与终止原因

**Files:**
- Modify: `Sctipt/SceneInteraction/InteractionRunner.gd`
- Test: `tests/test_skill_runner.gd`

**Step 1: 写失败测试**

创建 `tests/test_skill_runner.gd`：

```gdscript
extends RefCounted

const Runner := preload("res://Sctipt/SceneInteraction/InteractionRunner.gd")


func run(t) -> void:
	var runner = Runner.new()
	var terminated: Array = []
	runner.terminated.connect(func(run_id: int, reason: String) -> void:
		terminated.append([run_id, reason]))
	var graph := {
		"nodes": [
			{"id": "evt", "type": "hotspot_event"},
			{"id": "txt", "type": "show_text", "text": "检查"},
			{"id": "end", "type": "end"},
		],
		"edges": [
			{"from": "evt", "from_pin": "exec", "to": "txt", "to_pin": "exec"},
			{"from": "txt", "from_pin": "exec", "to": "end", "to_pin": "exec"},
		],
	}
	t.expect_true(runner.run_skill_graph(graph, {"target_id": "desk", "skill": "侦查"}), "启动技能图")
	t.expect(terminated, [[1, "completed"]], "自然结束带原因")
	t.expect_false(runner.run_skill_graph(graph, {}), "空事件图启动失败")

	var runner2 = Runner.new()
	var reasons: Array = []
	runner2.terminated.connect(func(_id: int, reason: String) -> void:
		reasons.append(reason))
	runner2.run_skill_graph(graph, {})
	runner2.cancel("scene_changed")
	t.expect(reasons, ["completed", "scene_changed"], "取消带原因且不重复")
	runner.free()
	runner2.free()
```

**Step 2: 跑测试确认失败**

加入 `run_tests.gd`；Expected: FAIL，缺少 `terminated` / `run_skill_graph`。

**Step 3: 修改 InteractionRunner**

在信号区增加：

```gdscript
signal terminated(run_id: int, reason: String)
```

字段增加：

```gdscript
var run_id := 0
var end_reason := ""
```

增加入口：

```gdscript
## 运行一张技能图。context 需要 target_id / skill / vars / sheet / unlocked。
func run_skill_graph(graph_data: Dictionary, ctx: Dictionary) -> bool:
	if _running:
		return false
	_graph = GraphScript.from_dict(graph_data)
	# 不能深拷贝：context.vars 必须继续指向 GameState.vars，context.sheet 也要保留引用。
	context = ctx
	_hotspot_id = str(context.get("target_id", "skill"))
	_running = true
	run_id += 1
	_run_token += 1
	_call_depth = 0
	_object_mode = false
	_object_actions = []
	_object_index = 0
	_object_pending_action = {}
	_waiting_node = ""
	_waiting_pin = ""
	_frame_args = []
	var event_node: Dictionary = _find_type("hotspot_event")
	if event_node.is_empty():
		_finish("start_failed")
		return false
	_exec(str(event_node.get("id", "")))
	return true
```

修改 `_finish()` 为带原因：

```gdscript
func _finish(reason := "completed") -> void:
	if not _running and _waiting_node.is_empty() and not _object_mode and _object_actions.is_empty():
		return
	_running = false
	_run_token += 1
	_waiting_node = ""
	_waiting_pin = ""
	_object_mode = false
	_object_actions = []
	_object_index = 0
	_object_pending_action = {}
	end_reason = reason
	var rid := run_id
	Debug.narrative("interaction", "finish %s reason=%s" % [_hotspot_id, reason])
	terminated.emit(rid, reason)
	finished.emit()
```

修改 `cancel()`：

```gdscript
func cancel(reason := "cancelled") -> void:
	Debug.narrative("interaction", "cancel %s reason=%s" % [_hotspot_id, reason])
	_finish(reason)
```

把 `change_transition` / `leave_scene` 分支里的 `_finish()` 改成 `_finish("transition")`。

**Step 4: 跑测试**

Expected: 新测试 PASS；现有 `test_interaction_runner` 等仍 PASS。

**Step 5: Commit**

```bash
git add Sctipt/SceneInteraction/InteractionRunner.gd tests/test_skill_runner.gd tests/run_tests.gd
git commit -m "feat: add interaction runner skill graph and termination reasons"
```

---

## Task 5: SkillTarget / SkillTargetDetector

**Files:**
- Create: `Sctipt/Skills/SkillTarget.gd`
- Create: `Sctipt/Skills/SkillTargetDetector.gd`
- Test: `tests/test_skill_target_detector.gd`

**Step 1: 写失败测试**

创建 `tests/test_skill_target_detector.gd`：

```gdscript
extends RefCounted

const TargetScript := preload("res://Sctipt/Skills/SkillTarget.gd")
const DetectorScript := preload("res://Sctipt/Skills/SkillTargetDetector.gd")


func run(t) -> void:
	var detector = DetectorScript.new()
	var highlighted: Array = []
	var target = TargetScript.new()
	target.id = "desk"
	target.kind = "hotspot"
	target.hit_callable = func(pos: Vector2) -> bool: return Rect2(0, 0, 100, 100).has_point(pos)
	target.center_callable = func() -> Vector2: return Vector2(50, 50)
	target.highlight_callable = func(on: bool) -> void: highlighted.append([target.id, on])
	target.graph_callable = func(skill: String) -> Dictionary:
		return {"nodes": [], "edges": []} if skill == "侦查" else {}
	detector.register(target)
	t.expect_true(detector.detect(Vector2(10, 10)) == target, "命中目标")
	t.expect_true(detector.detect(Vector2(200, 200)) == null, "未命中返回 null")
	t.expect_false(target.graph_for("侦查").is_empty(), "侦查图存在")
	t.expect_true(target.graph_for("聆听").is_empty(), "聆听图不存在")
	target.set_highlight(true)
	t.expect(highlighted, [["desk", true]], "高亮回调")
	detector.unregister("desk")
	t.expect_true(detector.detect(Vector2(10, 10)) == null, "注销后不再命中")
	detector.free()
```

**Step 2: 实现 SkillTarget**

创建 `Sctipt/Skills/SkillTarget.gd`：

```gdscript
class_name SkillTarget
extends RefCounted

## 目标描述符。2D Button、3D NPC 都通过 Callable 适配，检测器不关心具体节点类型。

var id := ""
var kind := ""
var enabled := true
var hit_callable: Callable = Callable()
var center_callable: Callable = Callable()
var highlight_callable: Callable = Callable()
var graph_callable: Callable = Callable()


func hit(screen_pos: Vector2) -> bool:
	return enabled and hit_callable.is_valid() and bool(hit_callable.call(screen_pos))


func center() -> Vector2:
	return center_callable.call() if center_callable.is_valid() else Vector2.ZERO


func set_highlight(on: bool) -> void:
	if highlight_callable.is_valid():
		highlight_callable.call(on)


func graph_for(skill_id: String) -> Dictionary:
	if not graph_callable.is_valid():
		return {}
	var g = graph_callable.call(skill_id)
	return g if g is Dictionary else {}
```

**Step 3: 实现 SkillTargetDetector**

创建 `Sctipt/Skills/SkillTargetDetector.gd`：

```gdscript
class_name SkillTargetDetector
extends Node

## 已注册目标的命中检测。命中多个时取面积/距离更小的目标，避免大背景抢焦点。

var _targets: Dictionary = {}
var _highlighted = null


func register(target) -> void:
	if target == null or str(target.id).is_empty():
		return
	_targets[str(target.id)] = target


func unregister(target_id: String) -> void:
	if _highlighted != null and _highlighted.id == target_id:
		_highlighted.set_highlight(false)
		_highlighted = null
	_targets.erase(target_id)


func clear() -> void:
	if _highlighted != null:
		_highlighted.set_highlight(false)
		_highlighted = null
	_targets.clear()


func detect(screen_pos: Vector2):
	var best = null
	var best_distance := INF
	for target in _targets.values():
		if not target.hit(screen_pos):
			continue
		var d: float = target.center().distance_to(screen_pos)
		if d < best_distance:
			best = target
			best_distance = d
	return best


func set_highlight(target) -> void:
	if _highlighted == target:
		return
	if _highlighted != null:
		_highlighted.set_highlight(false)
	_highlighted = target
	if _highlighted != null:
		_highlighted.set_highlight(true)


func target_count() -> int:
	return _targets.size()
```

**Step 4: 跑测试**

加入 `run_tests.gd`；Expected: PASS。

**Step 5: Commit**

```bash
git add Sctipt/Skills/SkillTarget.gd Sctipt/Skills/SkillTargetDetector.gd tests/test_skill_target_detector.gd tests/run_tests.gd
git commit -m "feat: add skill target registry and detector"
```

---

## Task 6: 全局 SkillManager 与 SkillExecutor

**Files:**
- Create: `Sctipt/Skills/SkillManager.gd`
- Create: `Sctipt/Skills/SkillExecutor.gd`
- Modify: `project.godot`
- Test: `tests/test_skill_manager.gd`

**Step 1: 保持 GameState.roll_check 不变**

不要给它加 `announce` 参数。所有检定继续发 `GameState.check_resolved`，让 `RoomExplorationSession` 等非 UI 监听者继续工作；`mainpanle` 会移除自己的结果卡监听，`SkillManager` 成为唯一的结果卡 UI。

**Step 2: 写失败测试**

创建 `tests/test_skill_manager.gd`：

```gdscript
extends RefCounted

## SkillManager：单例状态机、资源扣除时机、无退款、互斥。


func run(t) -> void:
	var old_path := CharacterDB.path
	CharacterDB.path = "user://skill_manager_characters_test.json"
	JsonHelper.save_json_file(CharacterDB.path, [
		{
			"pid": 2, "name": "测试", "is_player": true,
			"sheet": {
				"age": 30,
				"characteristics": {"STR": 60, "CON": 60, "SIZ": 55, "DEX": 75, "POW": 60, "EDU": 55},
				"luck": 45, "skills": {}, "credit_rating": 15,
			},
		},
	])
	CharacterDB.reload()
	SkillManager.reset_for_test()

	var graph := {
		"nodes": [
			{"id": "evt", "type": "hotspot_event"},
			{"id": "check", "type": "skill_check", "skill": "侦查", "difficulty": "regular"},
			{"id": "ok", "type": "end"},
			{"id": "bad", "type": "end"},
		],
		"edges": [
			{"from": "evt", "from_pin": "exec", "to": "check", "to_pin": "exec"},
			{"from": "check", "from_pin": "success", "to": "ok", "to_pin": "exec"},
			{"from": "check", "from_pin": "failure", "to": "bad", "to_pin": "exec"},
		],
	}
	var target = SkillTarget.new()
	target.id = "desk"
	target.kind = "hotspot"
	target.graph_callable = func(_skill: String) -> Dictionary: return graph
	SkillManager.set_test_target(target)
	SkillManager.set_test_adapter(_FakeAdapter.new())

	var sheet = CharacterDB.active_sheet()
	var before := sheet.resource_value("MP")
	t.expect_true(SkillManager.request_execute("侦查", target), "合法请求启动")
	t.expect(sheet.resource_value("MP"), before - 1, "启动后扣 1 点 MP")
	t.expect(SkillManager.is_busy(), "执行中")
	t.expect_false(SkillManager.request_execute("侦查", target), "执行中拒绝第二个技能")
	SkillManager.cancel_current("test_cancel")
	t.expect_false(SkillManager.is_busy(), "取消后回到空闲")
	t.expect(sheet.resource_value("MP"), before - 1, "取消不退款")

	# 资源不足：不启动、不扣费
	sheet.set_resource("MP", 0)
	var before2 := sheet.resource_value("MP")
	t.expect_false(SkillManager.request_execute("侦查", target), "资源不足拒绝")
	t.expect(sheet.resource_value("MP"), before2, "资源不足不扣费")
	t.expect_false(SkillManager.is_busy(), "资源不足保持空闲")

	SkillManager.reset_for_test()
	CharacterDB.path = old_path
	CharacterDB.reload()
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://skill_manager_characters_test.json"))


class _FakeAdapter:
	extends Node
	func is_skill_blocked() -> bool: return false
	func get_dialogue_panel(): return null
	func create_skill_runner():
		# 只创建 runner；terminated → SkillExecutor.finished → SkillManager.on_executor_finished，
		# 不要在这里再次连接，否则会重复结束。
		return preload("res://Sctipt/SceneInteraction/InteractionRunner.gd").new()
	func play_skill_dialogue(_entry: String, _path: String, _done: Callable, _cancel: Callable) -> void:
		_done.call()
```

**Step 3: 实现 SkillManager 与 SkillExecutor 的最小可运行版本**

创建 `Sctipt/Skills/SkillManager.gd`。这一版包含：

- `extends Node`
- `enum State { IDLE, DRAGGING, EXECUTING, CANCELLING }`
- `var state := State.IDLE`
- `var _adapter = null`
- `var _target_detector`
- `var _executor`
- `var _current_skill := ""`
- `var _current_target = null`
- `var _paid := false`
- 信号：`state_changed`、`execution_started(skill_id, target_id)`、`execution_finished(skill_id, target_id, reason)`、`execution_failed(skill_id, reason)`
- `_ready()`：
  - 创建 `SkillTargetDetector` 子节点；
  - 创建 `SkillExecutor` 子节点并连接 `executor.finished` → `_on_executor_finished`；
  - 设置 `InputManager.ui_open_gate = func(): return can_open_toolbar()`；
  - 连接 `TransitionController.transition_started` → `cancel_current("scene_changed")`；
  - 创建全局 UI（Task 8 再补 Toolbar；CheckPopup 在 Step 5 创建）。
- `register_scene_adapter(adapter)` / `unregister_scene_adapter(adapter)`
- `register_target(target)` / `unregister_target(id)` / `clear_targets()`
- `can_open_toolbar()`：
  - `state == IDLE`
  - not `get_tree().paused`
  - `_adapter != null and not _adapter.is_skill_blocked()`
  - panel = adapter.get_dialogue_panel(); if panel != null and (panel.is_active() or panel.is_waiting()): false
  - `not TransitionController.is_transitioning()`
- `_resolve_graph(skill_id, target)`：
  - target graph → config default graph (读取交互文件里的 `skill_graphs[default_graph]`）→ `{}`
- `request_execute(skill_id, target) -> bool`：
  - state 必须 IDLE
  - config 必须存在
  - drag 模式必须有 target 且 target.kind 在 config.target_kinds
  - graph 不能为空
  - 资源检查：`sheet.resource_value(resource) >= amount`
  - `state = State.EXECUTING`（先占住互斥，防止 runner 同步回调重入）
  - `_adapter.set_skill_lock(true)`（房间进入技能锁定）
  - 构造 request，调用 `_executor.start(request)`；失败则 `set_skill_lock(false)`、state IDLE、emit failed、返回 false
  - runner 成功后：`sheet.spend_resource(resource, amount)`；`CharacterDB.save_active()`；`_paid = true`；emit started；返回 true
- `cancel_current(reason)`：
  - 如果 EXECUTING：state CANCELLING；`_executor.cancel(reason)`；不退款
- `on_executor_finished(reason)`（也供测试适配器调用）：
  - state IDLE；`_paid = false`；`_adapter.set_skill_lock(false)`；`clear_pending_check()`；emit finished；清空 current；通知 Toolbar 刷新（Task 8）
- `_on_transition_started(transition_id)`：`cancel_current("scene_changed")`；`clear_pending_check()`；`clear_targets()`；隐藏 Toolbar。
- `is_busy()` / `is_input_blocked()` / `get_state()`
- `set_test_target(target)` / `reset_for_test()`（测试用：注册单个目标、清空状态；不要在生产路径使用）
- `set_test_adapter(adapter)`（测试用）

创建 `Sctipt/Skills/SkillExecutor.gd`：

- `extends Node`
- `signal finished(reason: String)`
- `var _runner`
- `func start(request: Dictionary) -> bool`：
  - `adapter = SkillManager.get_scene_adapter()`；为空返回 false
  - `_runner = adapter.create_skill_runner()`；为空返回 false
  - 连接 `show_text` → adapter.show_skill_text
  - 连接 `play_dialogue` / `play_dialogue_file` → adapter.play_skill_dialogue（自然结束 resume，取消 cancel）
  - 连接 `skill_check` → SkillManager.present_check(runner, skill, difficulty)
  - 连接 `unlock_hotspot` / `change_transition` / `leave_scene` → adapter 对应方法
  - 连接 `terminated` → `_on_terminated`
  - `request.context` 合并 `vars/sheet/unlocked/skill/target_id/target_kind`
  - `var ok = _runner.run_skill_graph(request.graph, request.context)`
  - 失败清理并返回 false
  - 返回 true
- `func cancel(reason)`：`_runner.cancel(reason)`（如果有效）
- `func _on_terminated(run_id, reason)`：确认 `_runner` 的 run_id，清理，`finished.emit(reason)`，然后 `queue_free` runner
- 注意：不要连接 `finished` 作为结束判定，使用 `terminated`。

**Step 4: 注册 autoload**

在 `project.godot` 的 `[autoload]` 增加（放在 TransitionController 之后）：

```ini
SkillManager="*res://Sctipt/Skills/SkillManager.gd"
```

运行一次 headless editor 注册全局类：

```bash
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --editor --quit --path "D:/Project/GodotProject/3D"
```

**Step 5: 实现唯一的全局结果卡与通用检定入口**

在 `SkillManager._ready()` 中创建：

```gdscript
var check_layer := CanvasLayer.new()
check_layer.name = "SkillCheckLayer"
check_layer.layer = 110
add_child(check_layer)
_check_popup = preload("res://Dode/CheckPopup.gd").new()
check_layer.add_child(_check_popup)
_check_popup.dismissed.connect(_on_check_dismissed)
```

通用检定入口（技能图、对话节点、选项都调用它）：

```gdscript
var _pending_check: Dictionary = {}

## 所有检定的唯一入口。on_resolved(success: bool) 在玩家关闭结果卡后执行。
func request_check(skill: String, difficulty: String, bonus := 0, penalty := 0, on_resolved: Callable = Callable()) -> bool:
	if not _pending_check.is_empty():
		# 同一时间只允许一个检定结果卡；调用方应保证不会并发。
		# 仍然回调 false，避免 runner/对话卡死在等待状态。
		if on_resolved.is_valid():
			on_resolved.call(false)
		return true
	var result := GameState.roll_check(skill, difficulty, bonus, penalty)
	if result.has("error"):
		if on_resolved.is_valid():
			on_resolved.call(false)
		return true
	_pending_check = {
		"callback": on_resolved,
		"result": result,
	}
	_check_popup.show_result(result)
	return true


func _on_check_dismissed() -> void:
	var pending := _pending_check
	_pending_check = {}
	var result: Dictionary = pending.get("result", {})
	var callback: Callable = pending.get("callback", Callable())
	if callback.is_valid():
		callback.call(bool(result.get("success", false)))


## 场景切换、runner 被取消、对话会话被替换时调用：丢弃未完成的结果卡。
func clear_pending_check() -> void:
	_pending_check = {}
	if _check_popup != null:
		_check_popup.hide()


## InteractionRunner 的 skill_check 节点专用包装。
func present_check(runner, skill: String, difficulty: String, bonus := 0, penalty := 0) -> void:
	if runner == null or not is_instance_valid(runner):
		return
	request_check(skill, difficulty, bonus, penalty, func(success: bool) -> void:
		if runner != null and is_instance_valid(runner) and runner.has_method("resume_check"):
			runner.resume_check(success))
```

这是全项目**唯一**的检定结果卡：技能图、交互图 `skill_check`、对话节点 `check`、选项 `check` 全部走这里。`GameState.check_resolved` 仍然发出，供 `RoomExplorationSession` 等非 UI 监听者使用，但 `mainpanle` 不再监听它。

**Step 6: 跑测试**

Expected: `test_skill_manager` 通过；全量测试通过。

**Step 7: Commit**

```bash
git add Sctipt/Skills/SkillManager.gd Sctipt/Skills/SkillExecutor.gd project.godot tests/test_skill_manager.gd tests/run_tests.gd
git commit -m "feat: add global skill manager and executor"
```

---

## Task 7: 将对话节点/选项检定并入全局系统

**Files:**
- Modify: `Dode/mainpanle.gd`
- Test: `tests/test_dialogue_global_check.gd`

**Step 1: 写失败测试**

创建 `tests/test_dialogue_global_check.gd`，覆盖：

1. 对话节点级 `check`：
   - 构造临时对话：节点 A 带 `check`，success → B，failure → C；
   - 启动 A 并跳过打字；`_typing_finished` 后应调用 `SkillManager.request_check`；
   - 断言 `SkillManager.has_pending_check()` 为 true；
   - `SkillManager.force_resolve_check_for_test(true)` 后当前节点是 B；
   - 重新启动 A，`force_resolve_check_for_test(false)` 后当前节点是 C。
2. 选项级 `check`：
   - 节点带一个带 `check` 的选项；
   - 调用 `_on_choice_selected(choice)`；
   - 断言 pending；resolve 后进入 success/failure 目标。
3. `GameState.check_resolved` 仍然发出（`RoomExplorationSession` 依赖它）。
4. `mainpanle` 不再有自己的 `_check_popup` 属性/子节点。

测试辅助 API（在 `SkillManager` 中实现）：

```gdscript
func has_pending_check() -> bool:
	return not _pending_check.is_empty()


func force_resolve_check_for_test(success: bool) -> void:
	var pending := _pending_check
	_pending_check = {}
	var callback: Callable = pending.get("callback", Callable())
	if callback.is_valid():
		callback.call(success)
```

**Step 2: 修改 mainpanle**

删除：

- `var _check_popup: Control`
- `_ready()` 里 `_check_popup = preload("res://Dode/CheckPopup.gd").new()`、`add_child`、`dismissed.connect`
- `GameState.check_resolved.connect(_on_check_resolved)`
- `_on_check_resolved()` 函数
- `_reset_runtime()` / `_clear_session_runtime()` 里的 `_check_popup.hide()`

把 `_run_dialogue_check()` 改成：

```gdscript
func _run_dialogue_check(check: Dictionary, fallback_target: String) -> void:
	var skill := str(check.get("skill", ""))
	var difficulty := str(check.get("difficulty", "regular"))
	var bonus := int(check.get("bonus", 0))
	var penalty := int(check.get("penalty", 0))
	var success_target := str(check.get("success", ""))
	var failure_target := str(check.get("failure", ""))
	if success_target.is_empty():
		success_target = fallback_target
	if failure_target.is_empty():
		failure_target = fallback_target
	_awaiting_check = true
	var accepted := SkillManager.request_check(skill, difficulty, bonus, penalty,
		func(success: bool) -> void:
			_awaiting_check = false
			_skip_advance_frame = true
			_goto_name(success_target if success else failure_target))
	if not accepted:
		_awaiting_check = false
		_skip_advance_frame = true
		_goto_name(failure_target)
```

注意：

- 不要再调用 `GameState.roll_check()`；统一由 `SkillManager.request_check()` 掷骰和显示结果。
- `_awaiting_check` 仍然用于阻止空格推进。
- `GameState.check_resolved` 信号仍由 `GameState.roll_check()` 发出；`RoomExplorationSession` 和现有测试继续工作。
- 选项级 `check` 走 `_on_choice_selected()` → `_run_dialogue_check()`，不需要单独改。
- 在 `_clear_session_runtime()` 里调用 `SkillManager.clear_pending_check()`：对话会话被替换/终止时，丢弃未关闭的全局结果卡，避免旧回调继续推进旧对话。

**Step 3: 跑测试**

Expected: 新测试 PASS；`test_coc_dialogue`、`test_room_exploration_session` 等仍 PASS。

**Step 4: Commit**

```bash
git add Dode/mainpanle.gd tests/test_dialogue_global_check.gd tests/run_tests.gd
git commit -m "feat: route dialogue checks through global skill manager"
```

---

## Task 8: 全局 SkillToolbar UI

**Files:**
- Create: `Dode/SkillToolbar.gd`
- Modify: `Sctipt/Skills/SkillManager.gd`
- Test: `tests/test_skill_toolbar.gd`

**Step 1: 写失败测试**

创建 `tests/test_skill_toolbar.gd`，覆盖：

- 有技能配置时生成按钮；
- `InputManager.set_ui_open(true)` 后 Toolbar 可见（在允许条件下）；
- 对话 active 时 gate 返回 false，Tab 不打开；
- `begin_drag` 后 `dragging=true`，Tab 关闭时仍可见；
- `end_drag` 后按 Tab 状态收起；
- 资源不足时按钮禁用/提示。

测试可以直接实例化 Toolbar，设置 `toolbar.manager = SkillManager`（或使用全局单例），调用 `toolbar.refresh()`、`toolbar.begin_drag("侦查")`、`toolbar.end_drag(false)`。具体断言可用 `visible`、`dragging`、`button.disabled`。

**Step 2: 实现 Toolbar**

`Dode/SkillToolbar.gd` 要点：

- `extends Control`
- 全屏根节点 `mouse_filter = IGNORE`
- 左侧 `PanelContainer`（`mouse_filter = STOP`），内含标题、资源 Label、技能 VBox、提示。
- `var dragging := false`、`var _drag_layer: Control`
- `refresh()`：
  - 读取 `SkillConfig.all()` 和 `CharacterDB.active_sheet()`
  - 为每个技能生成 Button：`"侦查  25%  MP 1"`
  - 资源不足/执行中禁用
  - 点击：
    - `instant` → `SkillManager.request_execute(skill_id, null)`
    - `drag` → `begin_drag(skill_id)`
- `begin_drag(skill_id)`：
  - `dragging = true`
  - 创建全屏 `DragLayer`（`mouse_filter = STOP`，`z_index` 高于房间/热点，低于 Toolbar）
  - `InputManager.hold_cursor("skill_drag")`
  - `set_process_input(true)`
  - 记录 `_drag_skill`
- `_input(event)`：
  - `InputEventMouseMotion`：`SkillManager.get_detector().set_highlight(SkillManager.detect_target(event.position))`
  - 鼠标左键释放：`_finish_drag(event.position)`
  - `ui_cancel`：`_cancel_drag()`
- `_finish_drag(pos)`：
  - 目标 = `SkillManager.detect_target(pos)`
  - 如果目标合法：`SkillManager.request_execute(_drag_skill, target)`
  - 清理 DragLayer / `InputManager.release_cursor("skill_drag")`
  - `dragging=false`
  - 根据 `InputManager.ui_open()` 和 `SkillManager.can_open_toolbar()` 决定 `visible`
- `_cancel_drag()`：清理，不扣费，不执行。
- 监听 `InputManager.ui_toggled` → `_sync_visibility()`
- 监听 `SkillManager.state_changed` / `execution_started` / `execution_finished` → 执行期间隐藏，结束后按状态恢复。
- `_process(_delta)`：每帧调用 `_sync_visibility()`（成本很低），确保对话/等待/转场开始时自动收起。
- `_sync_visibility()`：
  ```gdscript
  var allowed := SkillManager.can_open_toolbar()
  if not allowed and not dragging:
      # 对话/等待/转场：关闭 UI 状态并隐藏。
      # 技能执行：只隐藏，保留 InputManager.ui_open，执行结束后可恢复。
      if not SkillManager.is_busy() and InputManager.ui_open():
          InputManager.set_ui_open(false)
      visible = false
      return
  visible = (InputManager.ui_open() or dragging) and allowed
  ```
  执行期间由 `SkillManager.can_open_toolbar()` 返回 false，因此隐藏；拖动时 `dragging` 强制可见。
- 资源显示：`MP: 12`，`GameState.sheet_changed` 时刷新。

在 `SkillManager._ready()` 中把 Toolbar 加到 CanvasLayer：

```gdscript
var ui_layer := CanvasLayer.new()
ui_layer.name = "SkillUILayer"
ui_layer.layer = 100
add_child(ui_layer)
_toolbar = preload("res://Dode/SkillToolbar.gd").new()
ui_layer.add_child(_toolbar)
```

Toolbar 自己设置全屏 anchors。

**Step 3: 跑测试**

Expected: 新测试 PASS；全量测试 PASS。

**Step 4: Commit**

```bash
git add Dode/SkillToolbar.gd Sctipt/Skills/SkillManager.gd tests/test_skill_toolbar.gd tests/run_tests.gd
git commit -m "feat: add global skill toolbar with drag targeting"
```

---

## Task 9: Tutorial 场景适配与数据迁移

**Files:**
- Modify: `Dode/tutorial_home.gd`
- Modify: `Scene/tutorial_home.tscn`
- Modify: `Text/tutorial_home_interactions.json`
- Modify: `tests/test_tutorial_home.gd`
- Modify: `tests/test_skill_success_actions.gd`
- Modify: `tests/test_room_exploration_flow.gd`

**Step 1: tutorial_home 实现 SkillSceneAdapter**

在 `Dode/tutorial_home.gd` 增加：

```gdscript
func create_skill_runner():
	var runner = RunnerScript.new()
	add_child(runner)
	runner.show_text.connect(_on_runner_text)
	runner.play_dialogue.connect(_on_skill_runner_dialogue.bind(runner))
	runner.play_dialogue_file.connect(_on_skill_runner_dialogue_file.bind(runner))
	runner.skill_check.connect(func(skill: String, difficulty: String) -> void:
		SkillManager.present_check(runner, skill, difficulty))
	runner.unlock_hotspot.connect(_unlock_hotspot)
	runner.change_transition.connect(_on_skill_runner_transition.bind(runner))
	runner.leave_scene.connect(_on_skill_runner_leave.bind(runner))
	return runner


func _on_skill_runner_dialogue(entry: String, runner) -> void:
	_play_dialogue(entry, func() -> void: runner.resume_dialogue(), func() -> void: runner.cancel("dialogue_cancelled"))


func _on_skill_runner_dialogue_file(path: String, entry: String, runner) -> void:
	_play_dialogue(entry, func() -> void: runner.resume_dialogue(), func() -> void: runner.cancel("dialogue_cancelled"), path)


func _on_skill_runner_transition(transition_id: String, runner) -> void:
	Debug.narrative("skill", "transition %s" % transition_id)
	_run_transition(transition_id)


func _on_skill_runner_leave(runner) -> void:
	_run_transition("leave_home")


func play_skill_dialogue(entry: String, path: String, on_done: Callable, on_cancel: Callable) -> void:
	_play_dialogue(entry, on_done, on_cancel, path)


func show_skill_text(text: String) -> void:
	_show_observation(_active_label, text)


func set_skill_lock(locked: bool) -> void:
	_set_lock("skill", locked)


func is_skill_blocked() -> bool:
	return _locked or _transitioning


func get_dialogue_panel():
	return _panel


func _register_skill_adapter() -> void:
	SkillManager.register_scene_adapter(self)


func _unregister_skill_adapter() -> void:
	SkillManager.unregister_scene_adapter(self)
```

在 `_ready()` 末尾注册：

```gdscript
_register_skill_adapter()
```

在 `_exit_tree()` 注销：

```gdscript
_unregister_skill_adapter()
```

**Step 2: 注册热点目标**

在 `Dode/tutorial_home.gd` 增加：

```gdscript
func _register_skill_targets() -> void:
	SkillManager.clear_targets()
	for id in _hotspots:
		var hotspot_id := str(id)
		var button: Button = _hotspots[id]
		if button == null:
			continue
		var target = preload("res://Sctipt/Skills/SkillTarget.gd").new()
		target.id = hotspot_id
		target.kind = "hotspot"
		target.hit_callable = func(pos: Vector2) -> bool:
			return is_instance_valid(button) and button.visible and button.get_global_rect().has_point(pos)
		target.center_callable = func() -> Vector2:
			return button.get_global_rect().get_center()
		target.highlight_callable = func(on: bool) -> void:
			if is_instance_valid(button):
				button.modulate = Color(1.0, 0.9, 0.55) if on else Color.WHITE
		target.graph_callable = func(skill_id: String) -> Dictionary:
			return _skill_graph_for(hotspot_id, skill_id)
		SkillManager.register_target(target)


func _skill_graph_for(hotspot_id: String, skill_id: String) -> Dictionary:
	var hs := _hs(hotspot_id)
	var graphs = hs.get("skill_graphs", {})
	if graphs is Dictionary:
		var g = graphs.get(skill_id, {})
		if g is Dictionary:
			return g
	return {}
```

在 `_apply_interactions()` 末尾和 `_reload_interactions_if_changed()` 后调用 `_register_skill_targets()`。

**Step 3: 删除旧技能面板逻辑**

- 删除 `_input()` 里的 Tab 处理（整个函数如果只剩无关内容，保留其他）。
- 删除 `_connect_skill_buttons()`。
- 删除 `_on_skill_pressed()`、`_roll_and_show()`、`_unlock_skill()`、`_apply_skill_success_actions()`、`_run_hotspot_actions()`。
- 删除 `_skill_buttons`、`_pending_skill_actions`、`_pending_skill`、`_pending_success`、`_pending_graph_check`、`_pending_check_runner` 等不再使用的字段。
- `_on_runner_check()` 改为委托：

```gdscript
func _on_runner_check(skill_name: String, difficulty: String, runner) -> void:
	SkillManager.present_check(runner, skill_name, difficulty)
```

- `_on_result_dismissed` 不再处理 `_pending_graph_check`；如果 `ResultPopup` 仍保留，删除其连接和 `_result_popup` 相关逻辑。**所有检定必须走全局 CheckPopup。**
- `_on_hotspot` 开头增加：

```gdscript
if SkillManager.is_input_blocked():
	return
```

**Step 4: 场景文件**

在 `Scene/tutorial_home.tscn` 删除 `SkillPanel` 节点（含 `SkillSpot` / `SkillListen`）。删除 `Dode/tutorial_skill_button.gd` 及其 `.uid`（如果无其他引用）。

**Step 5: 数据迁移**

修改 `Text/tutorial_home_interactions.json`：

1. 给 `hotspots.desk` 增加：

```json
"skill_graphs": {
  "侦查": {
    "nodes": [
      {"id": "evt", "type": "hotspot_event", "pos": [0, 0]},
      {"id": "check", "type": "skill_check", "pos": [260, 0], "skill": "侦查", "difficulty": "regular"},
      {"id": "ok_text", "type": "show_text", "pos": [520, -100], "text": "你从杂乱的桌子上找到了可乐"},
      {"id": "set_cola", "type": "set_flag", "pos": [760, -100], "kind": "bool", "name": "cola", "op": "set", "value": true},
      {"id": "fail_text", "type": "show_text", "pos": [520, 100], "text": "你在桌上翻找了一会儿，没有发现可乐。"},
      {"id": "ok_end", "type": "end", "pos": [980, -100]},
      {"id": "fail_end", "type": "end", "pos": [760, 100]}
    ],
    "edges": [
      {"from": "evt", "from_pin": "exec", "to": "check", "to_pin": "exec"},
      {"from": "check", "from_pin": "success", "to": "ok_text", "to_pin": "exec"},
      {"from": "ok_text", "from_pin": "exec", "to": "set_cola", "to_pin": "exec"},
      {"from": "set_cola", "from_pin": "exec", "to": "ok_end", "to_pin": "exec"},
      {"from": "check", "from_pin": "failure", "to": "fail_text", "to_pin": "exec"},
      {"from": "fail_text", "from_pin": "exec", "to": "fail_end", "to_pin": "exec"}
    ]
  }
}
```

2. 删除 `hotspots.desk` 的 `"requires_skill"` 和 `"skill_success_actions"`，避免旧路径继续生效。

3. 给 `hotspots.machine` 增加：

```json
"skill_graphs": {
  "聆听": {
    "nodes": [
      {"id": "evt", "type": "hotspot_event", "pos": [0, 0]},
      {"id": "check", "type": "skill_check", "pos": [260, 0], "skill": "聆听", "difficulty": "regular"},
      {"id": "ok_text", "type": "show_text", "pos": [520, -100], "text": "你听见答录机里磁带转动的声音。"},
      {"id": "set_msg", "type": "set_flag", "pos": [760, -100], "kind": "bool", "name": "message", "op": "set", "value": true},
      {"id": "fail_text", "type": "show_text", "pos": [520, 100], "text": "你没有听出什么。"},
      {"id": "ok_end", "type": "end", "pos": [980, -100]},
      {"id": "fail_end", "type": "end", "pos": [760, 100]}
    ],
    "edges": [
      {"from": "evt", "from_pin": "exec", "to": "check", "to_pin": "exec"},
      {"from": "check", "from_pin": "success", "to": "ok_text", "to_pin": "exec"},
      {"from": "ok_text", "from_pin": "exec", "to": "set_msg", "to_pin": "exec"},
      {"from": "set_msg", "from_pin": "exec", "to": "ok_end", "to_pin": "exec"},
      {"from": "check", "from_pin": "failure", "to": "fail_text", "to_pin": "exec"},
      {"from": "fail_text", "from_pin": "exec", "to": "fail_end", "to_pin": "exec"}
    ]
  }
}
```

4. 删除 `hotspots.machine` 的 `"requires_skill"`，并删除 `states[0].actions` 里“点击就设置 `message=true`”的动作。只允许成功聆听设置 `message`。

**Step 6: 更新测试**

- `tests/test_tutorial_home.gd`：
  - 删除 `_unlock_skill` 调用；
  - 使用 `SkillManager` + 测试适配器或直接调用 `_register_skill_targets()`；
  - 验证 `SkillManager` 能检测到 desk/machine 目标；
  - 等待节点测试：按新规则，`is_waiting()` 时 `SkillManager.can_open_toolbar()` 为 false；更新断言。
- `tests/test_skill_success_actions.gd`：改为验证新的 `skill_graphs` 路径；不再调用 `_unlock_skill`。
- `tests/test_room_exploration_flow.gd`：删除 `_unlock_skill` 调用，改为直接设置状态或走 SkillManager 测试路径。

**Step 7: 跑测试与手动检查**

Run 全量测试。Expected: PASS。

再跑一次 `--headless --editor --quit` 确认无脚本错误。

**Step 8: Commit**

```bash
git add Dode/tutorial_home.gd Scene/tutorial_home.tscn Text/tutorial_home_interactions.json tests/test_tutorial_home.gd tests/test_skill_success_actions.gd tests/test_room_exploration_flow.gd
git commit -m "feat: integrate global skill system into tutorial room"
```

---

## Task 10: 全量回归与文档

**Files:**
- Modify: `docs/JSON_AUTHORING_GUIDE.md`
- Modify: `docs/DATA_MAP.md`
- Modify: `tests/run_tests.gd`
- Maybe add: `tests/test_skill_tutorial_integration.gd`

**Step 1: 新增/补充集成测试**

创建 `tests/test_skill_tutorial_integration.gd`，至少验证：

1. `SkillManager` 是 autoload 且只有一个实例。
2. tutorial 房间注册了 desk/machine 目标。
3. 拖拽 侦查 到 desk：
   - MP 扣 1；
   - 结果卡出现；
   - 选择成功/失败后 runner 正常结束；
   - 失败/取消/异常不退款；
   - 第二次执行在第一次结束前被拒绝。
4. 旧 `SkillPanel` 节点不存在；`_unlock_skill` 不再被调用。
5. 场景切换时执行中的技能被取消，MP 不退还。
6. 对话节点 `check` 和选项 `check` 都进入 `SkillManager` 的同一个全局结果卡；`mainpanle` 不再创建自己的 `CheckPopup`。
7. 对话检定关闭后仍进入正确的 success/failure 目标，且 `GameState.check_resolved` 仍对 `RoomExplorationSession` 生效。
8. 关闭/切换对话会话时未完成的全局结果卡会被清理，不会推进旧会话。

**Step 2: 更新文档**

在 `docs/JSON_AUTHORING_GUIDE.md` 增加一节：

- `Text/Skills.json` 字段说明（mode/target_kinds/cost/interaction）
- 交互文件 `skill_graphs` 结构
- Tab/拖拽/目标/资源规则
- “资源在角色卡里，不在 GameState.vars”
- “技能启动后不退款”
- “所有检定（技能、交互图、对话节点/选项）统一走 SkillManager 的全局结果卡”

在 `docs/DATA_MAP.md` 更新：

- `CharacterSheet` 可写资源
- `SkillManager` 全局单例
- `InteractionRunner.terminated`
- `InputManager.ui_open_gate`

**Step 3: 跑全量测试**

```bash
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --editor --quit --path "D:/Project/GodotProject/3D"

"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --path "D:/Project/GodotProject/3D" --script res://tests/run_tests.gd
```

Expected: `ALL TESTS PASSED`，失败数 0。

**Step 4: Commit**

```bash
git add docs/JSON_AUTHORING_GUIDE.md docs/DATA_MAP.md tests/run_tests.gd tests/test_skill_tutorial_integration.gd
git commit -m "docs: document global skill system"
```

---

## Task 11: 验收清单（不写代码）

执行者在完成 Task 1–10 后逐项确认：

- [ ] Tab 在自由探索中打开技能栏；对话 active / wait / 场景切换 / 技能执行时无法打开。
- [ ] Tab 关闭时技能栏收起；拖动过程中 Tab 关闭不会立即收起，松手后按 Tab 状态收起。
- [ ] 技能按钮来自 `Text/Skills.json`，不是硬编码。
- [ ] 侦查拖到书桌有效，拖到沙发无效且不扣费。
- [ ] 拖动取消/无效目标/资源不足不扣费。
- [ ] Runner 接受请求后 MP 只扣一次；之后失败/取消/异常/场景切换都不退。
- [ ] 同一时间只能执行一个技能；执行期间热点点击被阻止。
- [ ] 技能图里的检定使用全局唯一结果卡；tutorial 不再弹两套结果卡。
- [ ] 对话节点 `check`、选项 `check`、交互图 `skill_check`、技能图 `skill_check` 全部使用同一个全局 `CheckPopup`；`mainpanle` 不再创建自己的结果卡。
- [ ] 全局结果卡关闭后，对话检定正确进入 success/failure 目标；`GameState.check_resolved` 仍对探索/测试监听者生效。
- [ ] 技能图可以 `show_text` / `set_flag` / `play_dialogue` / `unlock_hotspot` / `change_transition`。
- [ ] 技能触发的对话自然结束后 runner 继续；对话被转场/结局中断时 runner 取消，不会重复 finish。
- [ ] 场景切换时技能取消，SkillManager 不持有旧场景节点。
- [ ] 旧的 `_unlock_skill` / `skill_success_actions` 不再驱动技能结果。
- [ ] `tests/run_tests.gd` 全量通过，且新增测试覆盖上述行为。

---

## 已知风险与处理

1. **res:// 写入**：`CharacterDB.save_active()` 写 `res://Text/Characters.json` 在编辑器/开发环境可用；导出包 res:// 只读。第一版接受；如果导出后需要持久化，追加 `user://` 覆盖层，不在本计划范围。
2. **全局单例与场景生命周期**：`SkillManager` 是 autoload，必须依赖 `register_scene_adapter` / `unregister_scene_adapter` / `clear_targets`；场景切换时取消执行并清空目标。执行者不要直接引用旧场景节点。
3. **对话 wait 策略**：本计划按“wait 也禁止技能栏”实现；会修改 `test_tutorial_home.gd` 的旧等待断言。如果用户后续要求 wait 期间可用技能，只改 `can_open_toolbar()` 的 `is_waiting()` 判断即可。
4. **结果卡唯一性**：全项目只保留 `SkillManager` 的全局 `CheckPopup`。技能图、交互图 `skill_check`、对话节点 `check`、选项 `check` 全部走 `SkillManager.request_check()`；`mainpanle` 删除自己的 `_check_popup`，tutorial 的 `ResultPopup` 从所有检定路径移除。`GameState.check_resolved` 仍发出，但只给非 UI 监听者（探索会话、测试）使用。
5. **对话检定的等待状态**：`mainpanle._awaiting_check` 必须在全局结果卡关闭回调里清掉；否则对话会卡在“结果卡等待”状态。`_clear_session_runtime()` 同时调用 `SkillManager.clear_pending_check()`，避免旧会话被全局结果卡回调推进。场景切换时 `SkillManager._on_transition_started()` 必须清掉 pending check 和结果卡。
6. **扣费竞态**：先让 runner 接受请求，再扣资源；单人单线程下资源不会在中间变化。如果 `spend_resource` 返回 false，取消 runner 且不扣费，视为启动失败。
7. **不退款**：任何 `terminated` 原因都不触发退款；不要添加“场景切换退款”逻辑。
8. **目标合法性**：目标必须 kind 合法且存在 `skill_graphs[skill_id]`（或配置默认图）。不要让“所有 hotspot”都成为合法目标，否则会浪费资源。
9. **3D**：本计划不接入 `main.tscn`。以后接入时实现新的 `SkillSceneAdapter` 和 3D 目标适配器，不要改 `SkillManager` 的核心状态机。
