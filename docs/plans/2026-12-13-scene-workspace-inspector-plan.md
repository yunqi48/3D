# 场景工作区右侧 Inspector 重构 Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** 先把场景工作区的**对话页右侧 Inspector** 从“功能平铺的长表单”改成“固定摘要头 + 可折叠分区 + 列表摘要/单项编辑 + 高级折叠”，并用共享组件为物品页/状态页后续套用打基础。

**Architecture:** 新增 `addons/narrative_editor/Shared/Inspector/` 共享组件（Shell/Section/Row/SummaryRow/Badge/Tokens）。对话编辑器保留现有数据与撤销逻辑，只重构右侧栏构造：`_build_inspector()` 改成按节点类型构建分区，重复项（选项/等待分支/探索出口/set 效果）改为摘要行 + 行内展开。物品页/状态页不在本计划内，后续复用同一套组件。

**Tech Stack:** Godot 4.8 / GDScript / 现有 `DialogueGraph`、`UndoRedo`、`DialogueValidator`。

---

## 0. 执行前必读

- 设计文档：`docs/plans/2026-12-13-scene-workspace-inspector-design.md`
- 当前代码基线：执行前先看 `git log -1` / `git status`。
- 另一个终端可能正在改全局技能系统相关文件（`Dode/`、`Sctipt/Skills/`、`project.godot`、`Text/Skills.json`、`tests/test_skill_*`）。**不要回滚或覆盖这些改动。**
- 本计划主要触碰：
  - `addons/narrative_editor/Shared/Inspector/`（新增）
  - `addons/dialogue_graph/dialogue_editor.gd`
  - `addons/narrative_editor/SceneWorkspace/DialogueEditor/DialogueEditor.tscn`
  - `tests/test_inspector_components.gd`
  - `tests/test_dialogue_inspector_sections.gd`
  - `tests/run_tests.gd`
- 建议在独立分支或 worktree 执行：`feature/inspector-redesign`。至少开始前确保 `git status` 干净，避免和另一个终端互相覆盖。
- Godot 命令（本机）：

```bash
cd "D:/Project/GodotProject/3D"

"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --editor --quit --path "D:/Project/GodotProject/3D"

"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --path "D:/Project/GodotProject/3D" --script res://tests/run_tests.gd
```

- 每个 Task 按 TDD：写失败测试 → 跑失败 → 最小实现 → 跑通过 → 单独 commit。
- 不改 JSON 数据格式；只改 UI 构造和少量只读辅助函数。
- 每个 Task 完成后跑一次全量测试，确认没有破坏现有对话/场景功能。

---

## Task 1: 共享 Inspector 组件

**Files:**
- Create: `addons/narrative_editor/Shared/Inspector/InspectorTokens.gd`
- Create: `addons/narrative_editor/Shared/Inspector/InspectorBadge.gd`
- Create: `addons/narrative_editor/Shared/Inspector/InspectorSection.gd`
- Create: `addons/narrative_editor/Shared/Inspector/InspectorRow.gd`
- Create: `addons/narrative_editor/Shared/Inspector/InspectorSummaryRow.gd`
- Test: `tests/test_inspector_components.gd`
- Modify: `tests/run_tests.gd`

**Step 1: 写失败测试**

创建 `tests/test_inspector_components.gd`：

```gdscript
extends RefCounted

const Section := preload("res://addons/narrative_editor/Shared/Inspector/InspectorSection.gd")
const Row := preload("res://addons/narrative_editor/Shared/Inspector/InspectorRow.gd")
const Summary := preload("res://addons/narrative_editor/Shared/Inspector/InspectorSummaryRow.gd")
const Badge := preload("res://addons/narrative_editor/Shared/Inspector/InspectorBadge.gd")


func run(t) -> void:
	var section = Section.new()
	section.setup("概览", true)
	t.expect_true(section.is_expanded(), "分区默认展开")
	t.expect_true(section.body.visible, "展开时 body 可见")
	section.set_expanded(false)
	t.expect_false(section.is_expanded(), "分区可收起")
	t.expect_false(section.body.visible, "收起时 body 隐藏")
	section.set_count("3 项")
	t.expect(section.count_text(), "3 项", "分区数量")
	section.set_badge("error", "2")
	t.expect(section.badge_text(), "2", "分区徽章")
	section.free()

	var label := Label.new()
	var row = Row.new()
	row.setup("名称", label)
	t.expect(row.label_width(), 110, "统一标签宽度")
	t.expect(label.size_flags_horizontal, Control.SIZE_EXPAND_FILL, "控件撑满")
	row.free()

	var summary = Summary.new()
	var toggles: Array = []
	var deletes: Array = []
	summary.setup("选项 1", "→ target", "warning", "1")
	summary.edit_toggled.connect(func(on: bool) -> void: toggles.append(on))
	summary.delete_requested.connect(func() -> void: deletes.append(true))
	t.expect_false(summary.is_expanded(), "摘要行默认收起")
	summary.set_expanded(true)
	t.expect_true(summary.body.visible, "摘要展开显示详情")
	summary.set_expanded(false)
	t.expect(toggles, [true, false], "展开/收起发信号")
	summary.request_delete()
	t.expect(deletes, [true], "删除发信号")
	summary.free()

	var badge = Badge.new()
	badge.setup("warning", "3")
	t.expect(badge.text, "3", "徽章文本")
	badge.free()
```

把测试加入 `tests/run_tests.gd` 的 `TESTS` 数组：

```gdscript
"res://tests/test_inspector_components.gd",
```

**Step 2: 跑测试确认失败**

Run 全量测试。Expected: FAIL，组件脚本不存在。

**Step 3: 实现 Tokens**

`InspectorTokens.gd`：

```gdscript
class_name NarrativeInspectorTokens
extends RefCounted

const LABEL_WIDTH := 110
const SECTION_GAP := 8
const CONTENT_GAP := 4
const MUTED := Color("9aa0a6")
const ERROR := Color("ff6b6b")
const WARNING := Color("ffb84d")
const OK := Color("7fd88f")
```

**Step 4: 实现 Badge**

`InspectorBadge.gd`：

```gdscript
class_name NarrativeInspectorBadge
extends Label

func setup(level: String, text: String) -> void:
	text = text.strip_edges()
	if text.is_empty():
		hide()
		return
	self.text = text
	var color := NarrativeInspectorTokens.MUTED
	match level:
		"error": color = NarrativeInspectorTokens.ERROR
		"warning": color = NarrativeInspectorTokens.WARNING
		"ok": color = NarrativeInspectorTokens.OK
	add_theme_color_override("font_color", color)
	show()
```

**Step 5: 实现 Section**

`InspectorSection.gd`：

```gdscript
class_name NarrativeInspectorSection
extends VBoxContainer

signal toggled(expanded: bool)

var body: VBoxContainer
var _title := ""
var _expanded := true
var _header: Button
var _count: Label
var _badge: NarrativeInspectorBadge


func setup(title: String, expanded := true) -> void:
	_title = title
	add_theme_constant_override("separation", NarrativeInspectorTokens.CONTENT_GAP)
	var head := HBoxContainer.new()
	add_child(head)
	_header = Button.new()
	_header.flat = true
	_header.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header.pressed.connect(func() -> void: set_expanded(not _expanded))
	head.add_child(_header)
	_count = Label.new()
	_count.add_theme_color_override("font_color", NarrativeInspectorTokens.MUTED)
	head.add_child(_count)
	_badge = NarrativeInspectorBadge.new()
	head.add_child(_badge)
	body = VBoxContainer.new()
	body.add_theme_constant_override("separation", NarrativeInspectorTokens.CONTENT_GAP)
	add_child(body)
	set_expanded(expanded)


func _refresh_header() -> void:
	_header.text = ("▾ " if _expanded else "▸ ") + _title


func set_expanded(value: bool) -> void:
	_expanded = value
	_refresh_header()
	body.visible = value
	toggled.emit(value)


func is_expanded() -> bool:
	return _expanded


func set_count(text: String) -> void:
	_count.text = text


func count_text() -> String:
	return _count.text


func set_badge(level: String, text: String) -> void:
	_badge.setup(level, text)


func badge_text() -> String:
	return _badge.text
```

**Step 6: 实现 Row**

`InspectorRow.gd`：

```gdscript
class_name NarrativeInspectorRow
extends HBoxContainer

func setup(label_text: String, control: Control, help := "") -> void:
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size = Vector2(NarrativeInspectorTokens.LABEL_WIDTH, 0)
	if not help.is_empty():
		label.tooltip_text = help
	add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(control)


func label_width() -> int:
	return int(get_child(0).custom_minimum_size.x) if get_child_count() > 0 else 0
```

**Step 7: 实现 SummaryRow**

`InspectorSummaryRow.gd`：

```gdscript
class_name NarrativeInspectorSummaryRow
extends VBoxContainer

signal edit_toggled(expanded: bool)
signal delete_requested

var body: VBoxContainer
var _title := ""
var _expanded := false
var _button: Button
var _summary: Label
var _badge: NarrativeInspectorBadge


func setup(title: String, summary: String, badge_level := "", badge_text := "") -> void:
	_title = title
	add_theme_constant_override("separation", NarrativeInspectorTokens.CONTENT_GAP)
	var head := HBoxContainer.new()
	add_child(head)
	_button = Button.new()
	_button.flat = true
	_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button.pressed.connect(func() -> void: set_expanded(not _expanded))
	head.add_child(_button)
	_summary = Label.new()
	_summary.text = summary
	_summary.add_theme_color_override("font_color", NarrativeInspectorTokens.MUTED)
	head.add_child(_summary)
	_badge = NarrativeInspectorBadge.new()
	head.add_child(_badge)
	var del := Button.new()
	del.text = "×"
	del.tooltip_text = "删除"
	del.pressed.connect(request_delete)
	head.add_child(del)
	_badge.setup(badge_level, badge_text)
	body = VBoxContainer.new()
	body.add_theme_constant_override("separation", NarrativeInspectorTokens.CONTENT_GAP)
	add_child(body)
	set_expanded(false)


func _refresh_header() -> void:
	_button.text = ("▾ " if _expanded else "▸ ") + _title


func set_expanded(value: bool) -> void:
	_expanded = value
	_refresh_header()
	body.visible = value
	edit_toggled.emit(value)


func is_expanded() -> bool:
	return _expanded


func request_delete() -> void:
	delete_requested.emit()
```

**Step 8: 跑测试**

新增了 `class_name`，先让 Godot 注册全局类：

```bash
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --editor --quit --path "D:/Project/GodotProject/3D"
```

再跑全量测试。Expected: 新测试 PASS，全量测试 PASS。

**Step 9: Commit**

```bash
git add addons/narrative_editor/Shared/Inspector tests/test_inspector_components.gd tests/run_tests.gd
git commit -m "feat: add shared narrative inspector components"
```

---

## Task 2: 对话编辑器右侧栏改为固定头部 + 滚动 body

**Files:**
- Modify: `addons/narrative_editor/SceneWorkspace/DialogueEditor/DialogueEditor.tscn`
- Modify: `addons/dialogue_graph/dialogue_editor.gd`
- Test: `tests/test_dialogue_inspector_sections.gd`
- Modify: `tests/run_tests.gd`

**Step 1: 写失败测试**

创建 `tests/test_dialogue_inspector_sections.gd`：

```gdscript
extends RefCounted

const EDITOR_SCENE := preload("res://addons/narrative_editor/SceneWorkspace/DialogueEditor/DialogueEditor.tscn")


func run(t) -> void:
	var editor = EDITOR_SCENE.instantiate()
	editor._ready()
	var header = editor.get_node_or_null("%InspectorHeader")
	var scroll = editor.get_node_or_null("%InspectorScroll")
	var inspector = editor.get_node_or_null("%Inspector")
	t.expect_true(header != null, "存在固定 InspectorHeader")
	t.expect_true(scroll != null, "存在 InspectorScroll")
	t.expect_true(inspector != null, "存在 Inspector body")
	t.expect_true(header.get_parent() != scroll, "Header 不在滚动容器里")
	editor.free()
```

加入 `run_tests.gd`。

**Step 2: 跑测试确认失败**

Expected: FAIL，`%InspectorHeader` 不存在。

**Step 3: 修改 DialogueEditor.tscn**

把右侧 `InspectorScroll` 改成 `InspectorPane`：

```text
HSplit
├─ GraphEdit
└─ InspectorPane (VBoxContainer, custom_minimum_size = Vector2(320, 0))
   ├─ InspectorHeader (VBoxContainer, unique_name_in_owner = true)
   └─ InspectorScroll (ScrollContainer, unique_name_in_owner = true, size_flags_vertical = 3)
      └─ Inspector (VBoxContainer, unique_name_in_owner = true, size_flags_horizontal = 3)
```

注意：

- `HSplit.split_offset` 保持约 820。
- `InspectorPane` 作为 HSplit 的第二个子节点。
- `InspectorHeader` 不放进 ScrollContainer。
- `InspectorScroll` 的 `size_flags_vertical = 3`，让头部固定、body 滚动。

**Step 4: 修改 dialogue_editor.gd 引用**

在 `@onready` 区增加：

```gdscript
@onready var inspector_header: VBoxContainer = %InspectorHeader
@onready var inspector_scroll: ScrollContainer = %InspectorScroll
```

原有 `@onready var inspector: VBoxContainer = %Inspector` 保留。

**Step 5: 跑测试**

```bash
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --editor --quit --path "D:/Project/GodotProject/3D"
```
Expected: 无脚本/场景错误。

Run 全量测试。Expected: 新测试 PASS，现有 `test_dialogue_editor_tab` 仍 PASS。

**Step 6: Commit**

```bash
git add addons/narrative_editor/SceneWorkspace/DialogueEditor/DialogueEditor.tscn addons/dialogue_graph/dialogue_editor.gd tests/test_dialogue_inspector_sections.gd tests/run_tests.gd
git commit -m "feat: add sticky inspector header to dialogue editor"
```

---

## Task 3: 节点类型判定与摘要头

**Files:**
- Modify: `addons/dialogue_graph/dialogue_editor.gd`
- Modify: `tests/test_dialogue_inspector_sections.gd`

**Step 1: 写失败测试**

在 `tests/test_dialogue_inspector_sections.gd` 增加：

```gdscript
func _load_editor_with(data: Array):
	var path := "user://inspector_kind_test.json"
	JsonHelper.save_json_file(path, data)
	var editor = EDITOR_SCENE.instantiate()
	editor._ready()
	editor.load_file(path)
	return {"editor": editor, "path": path}
```

测试节点类型：

```gdscript
	var loaded = _load_editor_with([
		{"Scene": "S", "DialogueName": "S.001", "content": "台词"},
	])
	var linear = loaded["editor"]
	linear.focus_node_index(0)
	t.expect(linear.call("_node_kind", linear.get("graph").nodes[0], 0), "linear", "线性节点")
	t.expect_true(linear.inspector_header.get_child_count() > 0, "摘要头已构建")
	t.expect_true(str(linear.call("_header_summary_text")).contains("台词"), "摘要头显示节点类型")
	linear.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(loaded["path"]))

	# 分支/结局/等待/探索/检定节点同理，分别断言 _node_kind 和 header 文本。
```

至少覆盖：`linear / choices / ending / wait / explore / check`。

**Step 2: 跑测试确认失败**

Expected: FAIL，`_node_kind` / `_header_summary_text` 不存在。

**Step 3: 实现节点类型与摘要头**

在 `dialogue_editor.gd` 增加：

```gdscript
func _node_kind(d: Dictionary, i: int) -> String:
	if not graph.ending_of(i).is_empty():
		return "ending"
	if graph.has_choices(i):
		return "choices"
	if d.get("explore") is Dictionary and not d["explore"].is_empty():
		return "explore"
	if not _wait_branches(d).is_empty():
		return "wait"
	if graph.has_check(i):
		return "check"
	return "linear"


func _node_kind_label(kind: String) -> String:
	match kind:
		"ending": return "结局节点"
		"choices": return "分支节点"
		"explore": return "自动探索节点"
		"wait": return "等待节点"
		"check": return "检定节点"
		_: return "台词节点"


func _node_summary_text(d: Dictionary, i: int) -> String:
	var parts: Array[String] = []
	var attrs = d.get("attributes", {})
	if not (attrs is Dictionary):
		attrs = {}
	var speaker := str(attrs.get("name", "")).strip_edges()
	if speaker.is_empty():
		speaker = CharacterDB.name_for(int(attrs.get("pid", 1))).strip_edges()
	if not speaker.is_empty():
		parts.append(speaker)
	var choices: Array = d.get("choices", [])
	if not choices.is_empty():
		parts.append("%d 个选项" % choices.size())
	var set_list: Array = d.get("set", [])
	if not set_list.is_empty():
		parts.append("%d 条效果" % set_list.size())
	if graph.has_check(i):
		parts.append("有检定")
	return " · ".join(parts) if not parts.is_empty() else "（空）"


func _header_summary_text() -> String:
	return _header_summary.text if _header_summary != null else ""
```

摘要头构建：

```gdscript
var _header_title: Label
var _header_summary: Label
var _header_badge: NarrativeInspectorBadge

func _build_header(n, d: Dictionary, i: int) -> void:
	for child in inspector_header.get_children():
		inspector_header.remove_child(child)
		child.queue_free()
	var title := Label.new()
	title.add_theme_font_size_override("font_size", 18)
	title.text = "%s · %s" % [_node_kind_label(_node_kind(d, i)), graph.get_name_at(i)]
	inspector_header.add_child(title)
	_header_title = title
	_header_summary = Label.new()
	_header_summary.text = _node_summary_text(d, i)
	_header_summary.add_theme_color_override("font_color", NarrativeInspectorTokens.MUTED)
	inspector_header.add_child(_header_summary)
	_header_badge = NarrativeInspectorBadge.new()
	inspector_header.add_child(_header_badge)
```

在 `_build_inspector(n)` 开头调用 `_build_header(n, d, i)`。

**Step 4: 跑测试**

Expected: PASS。

**Step 5: Commit**

```bash
git add addons/dialogue_graph/dialogue_editor.gd tests/test_dialogue_inspector_sections.gd
git commit -m "feat: add dialogue node kind and sticky summary header"
```

---

## Task 4: 分区骨架与 `_target` 容器

**Files:**
- Modify: `addons/dialogue_graph/dialogue_editor.gd`
- Modify: `tests/test_dialogue_inspector_sections.gd`

**Step 1: 写失败测试**

在测试中加载一个线性节点，断言：

```gdscript
	var section_titles: Array = editor.call("_section_titles")
	t.expect_true(section_titles.has("概览"), "有概览分区")
	t.expect_true(section_titles.has("台词"), "有台词分区")
	t.expect_true(section_titles.has("分支"), "有分支分区")
	t.expect_true(section_titles.has("效果"), "有效果分区")
	t.expect_true(section_titles.has("高级"), "有高级分区")
	t.expect_true(bool(editor.call("_section_expanded", "概览")), "概览默认展开")
	t.expect_false(bool(editor.call("_section_expanded", "高级")), "高级默认折叠")
```

**Step 2: 跑测试确认失败**

Expected: FAIL，`_section_titles` / `_section_expanded` 不存在。

**Step 3: 增加 `_target` 和 `_add()`**

在 `dialogue_editor.gd` 增加：

```gdscript
var _target: VBoxContainer
var _sections: Dictionary = {}
```

修改 `_clear_inspector()`：

```gdscript
func _clear_inspector() -> void:
	for c in inspector.get_children():
		inspector.remove_child(c)
		c.queue_free()
	_sections.clear()
	_target = inspector
```

增加：

```gdscript
func _add(node: Node) -> void:
	if _target == null:
		_target = inspector
	_target.add_child(node)
```

把 `dialogue_editor.gd` 中所有 `inspector.add_child(` 替换为 `_add(`。  
把 `_field()` 里的 `inspector.add_child(row)` 改为 `_add(row)`。  
把 `_build_*` 辅助函数里的 `inspector.add_child` 同样改成 `_add`。

**Step 4: 增加分区辅助**

```gdscript
func _make_section(title: String, expanded: bool) -> NarrativeInspectorSection:
	var section = preload("res://addons/narrative_editor/Shared/Inspector/InspectorSection.gd").new()
	section.setup(title, expanded)
	inspector.add_child(section)
	_sections[title] = section
	return section


func _section_titles() -> Array:
	return _sections.keys()


func _section_expanded(title: String) -> bool:
	var section = _sections.get(title)
	return section != null and section.is_expanded()
```

**Step 5: 重构 `_build_inspector` 为分区骨架**

把现有 `_build_inspector` 的内容按顺序拆到：

```gdscript
func _build_inspector(n) -> void:
	_clear_inspector()
	if n == null or n.node_index < 0 or n.node_index >= graph.nodes.size():
		return
	var i := n.node_index
	var d: Dictionary = graph.nodes[i]
	_build_header(n, d, i)
	_build_section_overview(d, n, i)
	_build_section_content(d, n, i)
	_build_section_branches(d, n, i)
	_build_section_effects(d, n, i)
	_build_section_ending(d, n, i)
	_build_section_advanced(d, n, i)
```

每个 section builder：

```gdscript
func _build_section_overview(d, n, i) -> void:
	var section := _make_section("概览", true)
	_target = section.body
	# 原 Scene / DialogueName / 说话人 / 立绘 / links 字段
	_target = inspector
```

迁移映射：

- 概览：Scene、DialogueName、说话人、立绘、links。
- 台词：pid 行、content TextEdit、富文本工具条、预览。
- 分支：等待/探索/选项（现有条件逻辑保留）。
- 效果：节点 set、节点检定、场景跳转。
- 结局：现有结局逻辑。
- 高级：先放一个“查看原始 JSON”按钮（下一步实现），以及原来常驻的调试提示。

注意：

- 不要改写数据写入逻辑；只是把 `_add` 目标切到 `section.body`。
- 每个 builder 结束前恢复 `_target = inspector`。
- 条件判断保持原样（例如分支节点不显示等待/探索/跳转）。

**Step 6: 跑测试**

Expected: 分区标题/默认展开测试 PASS；现有 `test_dialogue_editor_tab` PASS。

**Step 7: Commit**

```bash
git add addons/dialogue_graph/dialogue_editor.gd tests/test_dialogue_inspector_sections.gd
git commit -m "refactor: split dialogue inspector into collapsible sections"
```

---

## Task 5: 选项摘要行

**Files:**
- Modify: `addons/dialogue_graph/dialogue_editor.gd`
- Modify: `tests/test_dialogue_inspector_sections.gd`

**Step 1: 写失败测试**

加载一个带两个选项的分支节点，断言：

- 选项以摘要行呈现（`_choice_summary_count()` == 2）。
- 默认只显示摘要，不显示完整详情（详情 body 隐藏）。
- 展开第 1 项后，详情 body 可见，包含文案/目标字段。
- 修改文案后数据更新，撤销/重做仍工作。
- 删除选项后摘要数量减少。

**Step 2: 实现摘要行**

增加：

```gdscript
var _expanded_choice := -1
var _expanded_node := -1
```

`_build_section_branches` 的分支节点路径改为：

```gdscript
func _build_choice_summary(choice: Dictionary, ci: int, n) -> void:
	var row = preload("res://addons/narrative_editor/Shared/Inspector/InspectorSummaryRow.gd").new()
	row.setup("选项 %d" % (ci + 1), _choice_summary(choice))
	row.set_expanded(_expanded_choice == ci)
	row.edit_toggled.connect(func(open: bool) -> void:
		_expanded_choice = ci if open else -1
		_rebuild_keep_selection())
	row.delete_requested.connect(func() -> void:
		_begin_edit()
		var choices: Array = d["choices"]
		choices.remove_at(ci)
		if choices.is_empty():
			d.erase("choices")
		_expanded_choice = -1
		_rebuild_keep_selection()
		_commit_edit("删除选项"))
	_target.add_child(row)
	if _expanded_choice == ci:
		_target = row.body
		# 原选项详情：文案、目标、条件、场景跳转、set、选项检定、删除
		_target = inspector
```

`_choice_summary`：

```gdscript
func _choice_summary(c: Dictionary) -> String:
	var text := str(c.get("text", "")).strip_edges()
	if text.length() > 24:
		text = text.substr(0, 24) + "…"
	var target := str(c.get("links", "")).strip_edges()
	var parts: Array[String] = []
	if not text.is_empty():
		parts.append(text)
	parts.append("→ " + (target if not target.is_empty() else "未设置"))
	var conds = c.get("if", [])
	if conds is Array and not conds.is_empty():
		parts.append("条件 %d" % conds.size())
	if c.get("check") is Dictionary and not c["check"].is_empty():
		parts.append("检定")
	return " · ".join(parts)
```

在 `_build_inspector` 或 `_rebuild_keep_selection` 里：

- 当节点 index 改变时，`_expanded_choice = -1`。
- 同一节点重建时保留 `_expanded_choice`。

**Step 3: 跑测试**

Expected: 新测试 PASS；现有分支节点测试 PASS。

**Step 4: Commit**

```bash
git add addons/dialogue_graph/dialogue_editor.gd tests/test_dialogue_inspector_sections.gd
git commit -m "feat: render dialogue choices as summary rows"
```

---

## Task 6: set 效果摘要行

**Files:**
- Modify: `addons/dialogue_graph/dialogue_editor.gd`
- Modify: `tests/test_dialogue_inspector_sections.gd`

**Step 1: 写失败测试**

加载一个带 2 条 `set` 的节点，断言：

- 两条摘要行。
- 摘要文本包含类型/变量/操作/值。
- 展开一条显示类型/变量/操作/值控件。
- 修改后撤销/重做正确。

**Step 2: 实现摘要行**

增加：

```gdscript
var _expanded_set: Dictionary = {}  # key -> set index
```

`_set_key(target, context)`：节点用 `"node"`，选项用 `"choice:%d"`。

摘要文本：

```gdscript
func _set_summary(item: Array) -> String:
	var kind := str(item[0]) if item.size() > 0 else "bool"
	var name := str(item[1]) if item.size() > 1 else ""
	var op := str(item[2]) if item.size() > 2 else "set"
	var value = item[3] if item.size() > 3 else ""
	if kind == "check":
		return "check · %s · %s" % [name, op]
	return "%s %s %s %s" % [kind, name, op, str(value)]
```

`_build_set_editor` 改为摘要列表：

- 每条 `InspectorSummaryRow`，摘要 `_set_summary(item)`。
- 展开时 `_target = row.body`，调用现有 `_build_set_row(target, set_i)`。
- 删除/新增/撤销逻辑保留。
- 同一时间只展开一个 set 项（按 key）。

**Step 3: 跑测试**

Expected: PASS。

**Step 4: Commit**

```bash
git add addons/dialogue_graph/dialogue_editor.gd tests/test_dialogue_inspector_sections.gd
git commit -m "feat: render set effects as summary rows"
```

---

## Task 7: 等待分支与探索出口摘要行

**Files:**
- Modify: `addons/dialogue_graph/dialogue_editor.gd`
- Modify: `tests/test_dialogue_inspector_sections.gd`

**Step 1: 写失败测试**

- 等待节点：1 个分支 → 1 条摘要；展开后条件编辑器和 links 行可见；拖线端口测试仍通过。
- 探索节点：1 个出口 → 1 条摘要；展开后 ID/显示文字/条件/links 可见；拖线端口测试仍通过。

**Step 2: 实现等待摘要**

增加 `_expanded_wait := -1`。

- 每个分支用 `InspectorSummaryRow`，摘要：`条件摘要 · → target`。
- 展开时 `_target = row.body`，构建现有条件编辑器和 `_wait_branch_links_row`。
- 删除/新增/转换逻辑保留。

**Step 3: 实现探索摘要**

增加 `_expanded_explore := -1`。

- 每个出口用 `InspectorSummaryRow`，摘要：`label · 条件摘要 · → links`。
- 展开时构建现有 ID/显示文字/条件/links。
- 删除/新增/兜底字段/转换逻辑保留。

**Step 4: 跑测试**

Expected: PASS；`test_dialogue_editor_tab` 的等待/探索端口测试仍 PASS。

**Step 5: Commit**

```bash
git add addons/dialogue_graph/dialogue_editor.gd tests/test_dialogue_inspector_sections.gd
git commit -m "feat: render wait and explore entries as summary rows"
```

---

## Task 8: 效果、结局、高级分区

**Files:**
- Modify: `addons/dialogue_graph/dialogue_editor.gd`
- Modify: `tests/test_dialogue_inspector_sections.gd`

**Step 1: 写失败测试**

- 线性节点：效果分区包含 set / 节点检定 / 场景跳转；结局分区有 `＋ 设为结局`。
- 分支节点：效果分区不显示节点级场景跳转；结局分区显示“分支节点不能设为结局”。
- 结局节点：结局分区显示 id/title/subtitle/next_scene 和移除按钮。
- 高级分区默认折叠；点击“查看原始 JSON”打开只读内容。

**Step 2: 迁移效果分区**

- 节点 set 使用 Task 6 的摘要行。
- 节点检定保留现有 `_build_check_editor`。
- 场景跳转保留 `_build_transition_picker`。
- 根据节点类型保留原条件。

**Step 3: 迁移结局分区**

- 把现有结局逻辑移到 `_build_section_ending`。
- 分区标题“结局”；默认折叠。

**Step 4: 高级分区**

- 增加按钮“查看原始 JSON”，打开 `AcceptDialog` + 只读 `TextEdit`，内容 `JSON.stringify(d, "\t")`。
- 长提示/调试说明可放入 tooltip 或此分区。

**Step 5: 跑测试**

Expected: PASS。

**Step 6: Commit**

```bash
git add addons/dialogue_graph/dialogue_editor.gd tests/test_dialogue_inspector_sections.gd
git commit -m "feat: add effects, ending, and advanced inspector sections"
```

---

## Task 9: 校验徽章

**Files:**
- Modify: `addons/dialogue_graph/dialogue_editor.gd`
- Modify: `tests/test_dialogue_inspector_sections.gd`

**Step 1: 写失败测试**

构造一个带“选项缺少文案”的节点（`DialogueValidator` 会产生 `choice_no_text`，`node_index=0`），断言：

- `_node_issues(0)` 包含该 issue。
- 摘要头徽章文本包含错误数。
- 分支分区徽章文本非空。

**Step 2: 实现**

```gdscript
var _node_issues: Array = []

func _refresh_node_issues(i: int) -> void:
	var all := DialogueValidator.validate(graph)
	_node_issues.clear()
	for it in all:
		if int(it.get("node_index", -1)) == i:
			_node_issues.append(it)


func _issue_counts(prefixes: Array = []) -> Dictionary:
	var errors := 0
	var warnings := 0
	for it in _node_issues:
		var code := str(it.get("code", ""))
		if not prefixes.is_empty():
			var matched := false
			for p in prefixes:
				if code.begins_with(str(p)):
					matched = true
					break
			if not matched:
				continue
		if str(it.get("level", "warning")) == "error":
			errors += 1
		else:
			warnings += 1
	return {"errors": errors, "warnings": warnings}
```

在 `_build_inspector` 开头调用 `_refresh_node_issues(i)`。

- 摘要头：总错误/警告。
- 概览：`empty_name`、`duplicate_name`、`links_and_choices`。
- 分支：`choice_`、`explore_`、`explore_and_`、`softlock_choices`。
- 效果：`set`、`check_`、`ending_` 之外的节点错误/警告。
- 结局：`ending_`。
- 徽章文本：`"错误 %d · 警告 %d"`，0 时隐藏或显示“正常”。

**Step 3: 跑测试**

Expected: PASS。

**Step 4: Commit**

```bash
git add addons/dialogue_graph/dialogue_editor.gd tests/test_dialogue_inspector_sections.gd
git commit -m "feat: add inspector validation badges"
```

---

## Task 10: 全量回归、手动验收、文档

**Files:**
- Modify: `docs/DATA_MAP.md`（补一段 Inspector 结构说明）
- Modify: `tests/run_tests.gd`（确保新测试都在）
- Maybe Modify: `docs/plans/2026-12-13-scene-workspace-inspector-design.md`（状态改为已实现）

**Step 1: 全量测试**

```bash
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --editor --quit --path "D:/Project/GodotProject/3D"

"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --path "D:/Project/GodotProject/3D" --script res://tests/run_tests.gd
```

Expected: `ALL TESTS PASSED`，0 failures。

**Step 2: 手动验收清单**

在编辑器里打开 MainEditor → 场景工作区 → 对话页：

- [ ] 普通台词节点：固定摘要头可见；概览/台词展开；分支/效果/结局/高级折叠。
- [ ] 分支节点：选项以摘要行显示；一次只展开一个选项；新增/删除/编辑/撤销正常。
- [ ] 等待节点：等待分支摘要；展开后条件/链接正常；画布端口拖线正常。
- [ ] 探索节点：出口摘要；展开后 ID/文字/条件/链接正常；画布端口拖线正常。
- [ ] set 效果：摘要行；展开后类型/变量/操作/值正常；撤销/重做正常。
- [ ] 结局节点：结局字段正常；移除正常。
- [ ] 高级分区默认折叠；“查看原始 JSON”只读打开。
- [ ] 摘要头/分区徽章显示错误/警告；不阻塞编辑。
- [ ] 右侧栏宽度在 1920×1080 下可读；滚动不再丢失顶部上下文。
- [ ] 保存后重新加载，数据与修改一致。

**Step 3: 文档**

在 `docs/DATA_MAP.md` 增加：

- 对话页 Inspector 的分区结构。
- 摘要行/单项展开的交互约定。
- 校验徽章来源（`DialogueValidator`）。

**Step 4: Commit**

```bash
git add docs/DATA_MAP.md tests/run_tests.gd docs/plans/2026-12-13-scene-workspace-inspector-design.md
git commit -m "docs: document sectioned dialogue inspector"
```

---

## 风险与注意事项

1. **另一个终端并发修改**：本计划只改对话编辑器和共享组件；不要覆盖 `Dode/`、`Sctipt/Skills/`、`project.godot` 等技能系统文件。执行前先 `git status`，必要时用独立 worktree。
2. **`_target` 机械替换**：把所有 `inspector.add_child` 改成 `_add` 后，必须确认没有遗漏；遗漏的控件会出现在分区外。
3. **展开索引稳定性**：选项/等待/探索/set 删除或重排后，展开索引可能错位。每次删除后重置对应 `_expanded_*`，或使用 `node_index + index + generation` 作为 key。
4. **重建与焦点**：第一阶段保留整体重建；文本输入继续防抖。不要在每次按键时重建 Inspector。
5. **校验开销**：每次重建调用 `DialogueValidator.validate(graph)`。当前图规模小；如果变慢，按 graph 修改版本缓存。
6. **测试依赖 Inspector 子节点数量**：现有测试只断言 `get_child_count() > 0`，分区化后仍成立；不要删除 `%Inspector` 根节点。
7. **视觉验收**：headless 只能验证结构和逻辑；最终层级/间距/宽度需要手动打开编辑器验收。
8. **物品页/状态页**：本计划不碰；后续复用共享组件时再单独出计划，避免一次改三块。
