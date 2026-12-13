# 叙事技术债清理（五阶段）Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.
>
> 本计划面向**另一个终端 / 另一个会话**执行。执行者不需要先读整个仓库，但必须按阶段顺序、按 Task 逐个提交。

**Goal:** 把教程场景的数据、校验、存档、启动入口和工程结构从“原型可用”整理成“作者看到的数据与实际运行一致、错误在编辑期暴露、导出版本可安全持久化”的状态。

**Architecture:** 五阶段串行推进。第一阶段统一数据与玩法定义；第二阶段扩展校验器覆盖 `skill_graphs`、模式冲突和转场引用；第三阶段引入 `user://` 运行时覆盖层，`res://` 只保留作者默认数据；第四阶段取消 Bunker 回退，场景流成为唯一启动入口；第五阶段清理旧文件、拆分测试并收尾文档。

**Tech Stack:** Godot 4.8 / GDScript / JSON 数据 / headless 测试。

---

## 0. 执行前必读

### 0.1 当前基线

- 项目路径：`D:/Project/GodotProject/3D`
- 分支：`feature/coc-character-system`
- Godot 可执行文件（本机）：
  `D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe`
- 提交计划前测试基线：`checks=1108 failures=0`，`ALL TESTS PASSED`
- 工作区还有上一轮未提交的改动（教程剧情、技能消耗、测试修复）。**必须先提交一个交接基线**，否则各阶段无法干净回滚。

### 0.2 固定命令

```bash
cd "D:/Project/GodotProject/3D"

# 改 class_name / autoload / 场景后注册全局类
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --editor --quit --path "D:/Project/GodotProject/3D"

# 全量测试
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --path "D:/Project/GodotProject/3D" --script res://tests/run_tests.gd
```

Expected: 最后一行 `ALL TESTS PASSED`，`failures=0`。**任何阶段都不允许带着失败提交。**

### 0.3 分支与并发约定

- 建议每个阶段一个分支：
  `feature/tech-debt-1-data`、`feature/tech-debt-2-validation`、`feature/tech-debt-3-save`、`feature/tech-debt-4-boot`、`feature/tech-debt-5-cleanup`。
- **Phase 1 必须先完成并合入**；Phase 2 的真实数据契约测试依赖 Phase 1 的清理结果。
- Phase 3 与 Phase 4 文件基本不重叠，可以在 Phase 1 之后并行；但两者都会改 `tests/run_tests.gd`，合并时按“各自追加到对应测试数组末尾”解决冲突。
- Phase 5 必须在 1–4 全部合入后执行。
- 多个终端并行时，每个终端使用独立 worktree：
  ```bash
  git worktree add ../3D-phase3 feature/tech-debt-3-save
  ```
  不要在同一 worktree 里同时跑两个终端。

### 0.4 已确认的设计决策（执行时不要重新讨论）

| 编号 | 决策 |
|---|---|
| D1 | 删除 `requires_skill`、`skill_success_actions`：运行时已不再读取，结果统一由 `skill_graphs` 驱动。保留 `initially_hidden` / `unlocked_text` / `unlock_hotspot` 作为可用的隐藏热点机制，但清理真实数据里没有解锁流程的空值。 |
| D2 | 删除真实数据和 fixture 中 `mode: "object"` 热点的 `graph`，以及只被死图使用的顶层 `state_tables` / `functions`。保留图解释器和编辑器对图模式的支持，因为 `skill_graphs` 仍使用同一套图解释器。 |
| D3 | 校验器新增模式冲突规则：`object` + 非空 `graph` → `mode_object_with_graph`（warning）；`graph` + 非空 `states` → `mode_graph_with_states`（warning）。 |
| D4 | 运行时持久化只覆盖**角色资源**（HP/MP/SAN/LUCK/自定义资源），写到 `user://character_state.json`；`res://Text/Characters.json` 继续作为作者默认数据。编辑器仍直接写 `res://`。 |
| D5 | 场景流成为唯一启动入口；删除 Bunker 回退。`Text/Text.json` / `Text/States/Bunker.json` 保留为归档数据，不删除，避免 20+ 测试和编辑器默认值大改；只移除运行时引用。 |
| D6 | `state_tables` 继续留在交互文件里，定位为“交互图的展示表”，不迁移到 `Text/States/`。Phase 5 只做文档和注释澄清。 |
| D7 | `LICENSE` 需要项目所有者确认许可证类型后才能添加；未确认前跳过，不要擅自选许可证。 |

### 0.5 硬性约束

- 不改剧情文本、对话节点数量、转场目标，除非 Task 明确要求。
- 不新增第二套对话执行器、第二套检定结果卡或第二套技能入口。
- 每个 Task 单独 commit；提交信息沿用 `feat:` / `fix:` / `refactor:` / `test:` / `docs:` / `chore:`。
- 改 JSON 后先用 `node -e` 或 Godot headless 验证 JSON 可解析。
- 不删除 `Text/Backups/`（已被 gitignore）。
- 不把测试专用逻辑写进生产路径；测试用开关必须命名清楚并默认安全。

---

## Phase 1：统一数据与玩法定义（低风险，先做）

**目标：** 作者在编辑器里看到的热点字段、变量和真实运行逻辑一致。

### Task 1.1：提交交接基线

**Files:** 无代码改动

**Step 1: 检查工作区**

```bash
cd "D:/Project/GodotProject/3D"
git status --short
```

Expected: 6 个 `Text/*.json` 改动，加上上一轮的代码/测试/文档修复。

**Step 2: 提交基线**

```bash
git add -A
git commit -m "chore: checkpoint tutorial data and test baseline"
```

**Step 3: 建阶段分支**

```bash
git switch -c feature/tech-debt-1-data
```

---

### Task 1.2：声明两个真实运行变量

**Files:**
- Modify: `Text/States/accidental_home.json`
- Test: `tests/test_data_contracts.gd`（本 Task 新建）
- Modify: `tests/run_tests.gd`

**Step 1: 写失败测试**

创建 `tests/test_data_contracts.gd`：

```gdscript
extends RefCounted

## 真实数据与玩法定义的一致性契约。
## Phase 1 负责变量声明与死数据清理；Phase 2 会在这里追加校验器断言。

const INTERACTIONS := "res://Text/tutorial_home_interactions.json"
const STATES := "res://Text/States/accidental_home.json"


func run(t) -> void:
	var data = JsonHelper.read_json_file(INTERACTIONS)
	t.expect_true(data is Dictionary, "读取真实交互数据")
	var states = JsonHelper.read_json_file(STATES)
	t.expect_true(states is Dictionary, "读取真实状态数据")
	if not (data is Dictionary) or not (states is Dictionary):
		return

	var declared := {}
	for item in states.get("variables", []):
		declared[str(item.get("name", ""))] = true
	for name in ["home_investigated_spot", "home_investigated_listen"]:
		t.expect_true(declared.has(name), "声明运行变量: " + name)
```

在 `tests/run_tests.gd` 的 `TESTS` 数组加入：

```gdscript
	"res://tests/test_data_contracts.gd",
```

**Step 2: 跑测试确认失败**

```bash
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --path "D:/Project/GodotProject/3D" --script res://tests/run_tests.gd
```

Expected: FAIL，两个变量未声明。

**Step 3: 补变量**

在 `Text/States/accidental_home.json` 的 `variables` 数组末尾（`message` 之后）加入：

```json
		{
			"name": "home_investigated_spot",
			"type": "bool",
			"default": false,
			"description": "侦查书桌成功"
		},
		{
			"name": "home_investigated_listen",
			"type": "bool",
			"default": false,
			"description": "聆听座机成功"
		}
```

**Step 4: 跑测试**

Expected: 变量断言通过，全量测试 `failures=0`。

**Step 5: Commit**

```bash
git add Text/States/accidental_home.json tests/test_data_contracts.gd tests/run_tests.gd
git commit -m "feat: declare tutorial runtime investigation variables"
```

---

### Task 1.3：移除失效的 requires_skill / skill_success_actions

**Files:**
- Modify: `addons/dialogue_graph/scene_interaction_panel.gd`
- Modify: `addons/narrative_editor/Core/InteractionValidator.gd`
- Modify: `Text/tutorial_home_interactions.json`
- Modify: `tests/fixtures/tutorial_home_interactions.json`
- Modify: `tests/test_scene_interaction_panel.gd`
- Modify: `docs/JSON_AUTHORING_GUIDE.md`

> 不修改 `addons/dialogue_graph/scene_interaction_editor.gd`：它是旧编辑器，Phase 5 会整体删除。

**Step 1: 扩展失败测试**

在 `tests/test_data_contracts.gd` 的 `run(t)` 末尾加入：

```gdscript
	for id in data.get("hotspots", {}).keys():
		var hs: Dictionary = data["hotspots"][id]
		t.expect_false(hs.has("requires_skill"), "热点不再使用 requires_skill: " + str(id))
		t.expect_false(hs.has("skill_success_actions"), "热点不再使用 skill_success_actions: " + str(id))
```

再在 `tests/test_scene_interaction_panel.gd` 的 `focus_hotspot("coat")` 之后加入：

```gdscript
	t.expect_false(_has_label(panel.get("_inspector"), "需要技能"), "物品页不再显示 requires_skill")
	t.expect_false(_has_label(panel.get("_inspector"), "主动检定成功动作"), "物品页不再显示 skill_success_actions")
```

Expected: FAIL。

**Step 2: 删除编辑器字段**

在 `addons/dialogue_graph/scene_interaction_panel.gd` 的 `_build_object_inspector()` 中：

- 删除「需要技能」的 `_line_field(...)` 块（`hs.get("requires_skill")` / 写入 `hs["requires_skill"]` / `erase`）。
- 删除「主动检定成功动作」块（读取 `hs.get("skill_success_actions")`、创建分支动作编辑器、写回数组）。
- 保留「技能成功前隐藏」和「解锁后按钮文字」。

删除后运行：

```bash
grep -n "requires_skill\|skill_success_actions" addons/dialogue_graph/scene_interaction_panel.gd
```

Expected: 无输出。

**Step 3: 删除校验分支**

在 `addons/narrative_editor/Core/InteractionValidator.gd` 的 `validate()` 中删除：

```gdscript
					var skill_actions = hotspot.get("skill_success_actions", [])
					if skill_actions is Array:
						for action in skill_actions:
							for issue in ACTIONS.validate(action):
								_add(issues, str(issue.get("level", "error")),
									str(issue.get("code", "bad_action")),
									target + "/skill_success_actions",
									str(issue.get("message", "")))
```

**Step 4: 清理数据**

用一次性脚本删除真实数据与 fixture 中的 `requires_skill`、`skill_success_actions`、`unlocked_text`、`initially_hidden`。脚本放在仓库外，例如 `D:/Tools/tmp/strip_legacy_hotspot_fields.js`：

```js
const fs = require("fs");
const file = process.argv[2];
const data = JSON.parse(fs.readFileSync(file, "utf8"));
for (const hs of Object.values(data.hotspots || {})) {
  delete hs.requires_skill;
  delete hs.skill_success_actions;
  delete hs.unlocked_text;
  delete hs.initially_hidden;
}
fs.writeFileSync(file, JSON.stringify(data, null, "\t") + "\n");
```

执行：

```bash
node D:/Tools/tmp/strip_legacy_hotspot_fields.js "D:/Project/GodotProject/3D/Text/tutorial_home_interactions.json"
node D:/Tools/tmp/strip_legacy_hotspot_fields.js "D:/Project/GodotProject/3D/tests/fixtures/tutorial_home_interactions.json"
node -e "JSON.parse(require('fs').readFileSync('D:/Project/GodotProject/3D/Text/tutorial_home_interactions.json','utf8')); console.log('JSON OK')"
```

> 注意：这会重排整个 JSON 的缩进为 tab（与当前文件一致），diff 会比较大，属于预期。

**Step 5: 更新文档**

在 `docs/JSON_AUTHORING_GUIDE.md`：

- 删除字段表里的 `requires_skill`、`skill_success_actions` 两行。
- 在 6.10.1 保留“已迁移到 `skill_graphs`”的说明。
- 删除示例里的 `"requires_skill": "侦查"`、`"skill_success_actions": [...]`。
- `initially_hidden` / `unlocked_text` 保留，并注明“只有配合 `unlock_hotspot` 动作时才有效”。

**Step 6: 跑测试**

Expected: `test_data_contracts`、`test_scene_interaction_panel` 通过；其他测试不回归。

**Step 7: Commit**

```bash
git add addons/dialogue_graph/scene_interaction_panel.gd \
        addons/narrative_editor/Core/InteractionValidator.gd \
        Text/tutorial_home_interactions.json tests/fixtures/tutorial_home_interactions.json \
        tests/test_scene_interaction_panel.gd tests/test_data_contracts.gd \
        docs/JSON_AUTHORING_GUIDE.md
git commit -m "refactor: remove legacy hotspot skill fields"
```

---

### Task 1.4：删除真实数据与 fixture 中的死图

**Files:**
- Modify: `Text/tutorial_home_interactions.json`
- Modify: `tests/fixtures/tutorial_home_interactions.json`
- Modify: `tests/test_scene_interaction_panel.gd`
- Modify: `tests/test_tutorial_home.gd`（只改注释）

**Step 1: 写失败测试**

在 `tests/test_data_contracts.gd` 的 `run(t)` 末尾加入：

```gdscript
	for id in data.get("hotspots", {}).keys():
		var hs: Dictionary = data["hotspots"][id]
		if str(hs.get("mode", "")) == "object":
			var graph = hs.get("graph", {})
			var nodes = graph.get("nodes", []) if graph is Dictionary else []
			t.expect(nodes.size(), 0, "object 热点没有遗留 graph: " + str(id))

	t.expect_false(data.has("state_tables"), "真实交互数据不再携带 state_tables")
	t.expect_false(data.has("functions"), "真实交互数据不再携带 functions")
```

先运行确认 FAIL。

**Step 2: 删除死数据**

脚本放仓库外 `D:/Tools/tmp/strip_dead_interactions.js`：

```js
const fs = require("fs");
const file = process.argv[2];
const data = JSON.parse(fs.readFileSync(file, "utf8"));
for (const hs of Object.values(data.hotspots || {})) {
  if (String(hs.mode || "") === "object") {
    delete hs.graph;
  }
}
delete data.state_tables;
delete data.functions;
fs.writeFileSync(file, JSON.stringify(data, null, "\t") + "\n");
```

执行：

```bash
node D:/Tools/tmp/strip_dead_interactions.js "D:/Project/GodotProject/3D/Text/tutorial_home_interactions.json"
node D:/Tools/tmp/strip_dead_interactions.js "D:/Project/GodotProject/3D/tests/fixtures/tutorial_home_interactions.json"
```

**Step 3: 更新面板冒烟测试**

`tests/test_scene_interaction_panel.gd` 里删除对 `state_tables` 和节点数量的依赖：

```gdscript
	t.expect_true(data.has("hotspots"), "读取 hotspots")
	var list: ItemList = panel.get("_hotspot_list")
	t.expect_true(list != null and list.item_count >= 9, "热点列表")
	var graph_edit: GraphEdit = panel.get("_graph_edit")
	t.expect_true(graph_edit != null, "画布存在")
	var table_opt: OptionButton = panel.get("_table_opt")
	t.expect_true(table_opt != null, "状态表控件存在")
```

（删除原来的 `data.has("state_tables")`、`graph_edit.get_child_count() > 0`、`table_opt.item_count >= 9` 三条断言。）

`tests/test_tutorial_home.gd` 中把“图设置 home_found_keys / home_heard_message”的注释改成“物件状态设置 home_key / message”，断言不变。

**Step 4: 跑测试**

Expected: PASS。特别注意 `test_tutorial_home`（fixture 物件状态仍需驱动 coat/machine 流程）。

**Step 5: Commit**

```bash
git add Text/tutorial_home_interactions.json tests/fixtures/tutorial_home_interactions.json \
        tests/test_scene_interaction_panel.gd tests/test_tutorial_home.gd
git commit -m "chore: strip dead hotspot graphs and state tables"
```

---

### Task 1.5：清理旧变量引用与注释

**Files:**
- Modify: `docs/DATA_MAP.md`
- Modify: `docs/JSON_AUTHORING_GUIDE.md`
- Modify: `Dode/tutorial_hotspot.gd`（注释）
- Modify: `tests/test_data_contracts.gd`

**Step 1: 补状态引用契约**

在 `tests/test_data_contracts.gd` **文件顶部**加入：

```gdscript
const STATE_DB := preload("res://addons/narrative_editor/Core/StateDatabase.gd")
const STATE_VALIDATOR := preload("res://addons/narrative_editor/Core/StateValidator.gd")
```

在 `run(t)` 末尾加入：

```gdscript
	var db = STATE_DB.new()
	db.load_for_scene("accidental_home", STATES)
	db.scan_references("res://Text/Accidental home.json", INTERACTIONS)
	var state_issues: Array = STATE_VALIDATOR.validate(db, db.refs)
	for issue in state_issues:
		t.expect_false(str(issue.get("code", "")) == "undefined_variable",
			"真实数据没有未声明变量: " + str(issue.get("variable", "")))
```

Expected: PASS。

**Step 2: 更新文档**

- `docs/DATA_MAP.md`：状态变量表加入 `home_investigated_spot`、`home_investigated_listen`；删除“coat 的物件状态是 0 条 / state_tables 在交互文件”这类已过时描述。
- `docs/JSON_AUTHORING_GUIDE.md`：明确“`mode: object` 时 `graph` 不参与运行；同一热点不要同时维护两套逻辑”。
- `Dode/tutorial_hotspot.gd:5` 注释改为：
  ```gdscript
  ## 描述、状态、动作等都在 Text/tutorial_home_interactions.json 的 hotspots 里编辑。
  ```

**Step 3: 跑测试并提交**

```bash
git add docs/DATA_MAP.md docs/JSON_AUTHORING_GUIDE.md Dode/tutorial_hotspot.gd tests/test_data_contracts.gd
git commit -m "docs: align hotspot and state authoring docs"
```

---

### Phase 1 验收

- [ ] 状态文件声明 `home_investigated_spot` / `home_investigated_listen`。
- [ ] 真实数据和 fixture 没有 `requires_skill` / `skill_success_actions` / `unlocked_text` / `initially_hidden`。
- [ ] 所有 `mode: object` 热点没有 `graph`；真实数据没有顶层 `state_tables` / `functions`。
- [ ] 物品页不再显示「需要技能」「主动检定成功动作」。
- [ ] 全量测试 `failures=0`。

---

## Phase 2：补齐校验系统（高收益）

**目标：** 在编辑阶段发现 `skill_graphs` 结构错误、模式冲突和无效转场 ID。

> 前置：Phase 1 已合入，真实数据没有死图，新增校验不会对真实数据产生噪音。

### Task 2.1：让校验器遍历 skill_graphs

**Files:**
- Modify: `addons/narrative_editor/Core/InteractionValidator.gd`
- Test: `tests/test_interaction_validator.gd`

**Step 1: 写失败测试**

在 `tests/test_interaction_validator.gd` 末尾加入：

```gdscript
	var bad_skill_graph := {
		"hotspots": {
			"desk": {
				"mode": "object",
				"states": [{"default": true, "text": "x"}],
				"skill_graphs": {
					"侦查": {
						"nodes": [
							{"id": "evt", "type": "hotspot_event"},
							{"id": "evt", "type": "end"},
							{"id": "check", "type": "skill_check"},
							{"id": "txt", "type": "show_text"},
							{"id": "set", "type": "set_flag", "kind": "flag", "name": "", "op": "set"},
						],
						"edges": [
							{"from": "evt", "from_pin": "exec", "to": "missing", "to_pin": "exec"},
						],
					},
				},
			},
		},
	}
	var skill_issues: Array = VALIDATOR.validate(bad_skill_graph)
	t.expect_has_issue(skill_issues, "duplicate_node_id", "技能图节点 ID 重复")
	t.expect_has_issue(skill_issues, "dangling_edge_to", "技能图悬空连线")
	t.expect_has_issue(skill_issues, "skill_check_no_skill", "skill_check 缺少技能")
	t.expect_has_issue(skill_issues, "show_text_no_content", "show_text 缺少文本")
	t.expect_has_issue(skill_issues, "action_no_variable", "set_flag 缺少变量名")

	var conflict := {
		"hotspots": {
			"coat": {
				"mode": "object",
				"states": [{"default": true, "text": "x"}],
				"graph": {"nodes": [{"id": "evt", "type": "hotspot_event"}], "edges": []},
			},
			"door": {
				"mode": "graph",
				"states": [{"default": true, "text": "x"}],
				"graph": {"nodes": [{"id": "evt", "type": "hotspot_event"}], "edges": []},
			},
		},
	}
	var conflict_issues: Array = VALIDATOR.validate(conflict)
	t.expect_has_issue(conflict_issues, "mode_object_with_graph", "object + graph 冲突")
	t.expect_has_issue(conflict_issues, "mode_graph_with_states", "graph + states 冲突")
```

**Step 2: 跑测试确认失败**

Expected: 以上 issue code 都不存在。

**Step 3: 扩展 `InteractionValidator.validate()`**

在 hotspot 循环里、`graph` 校验之后加入：

```gdscript
				var skill_graphs = hotspot.get("skill_graphs", {})
				if skill_graphs is Dictionary:
					for skill_id in skill_graphs.keys():
						_validate_graph(skill_graphs[skill_id],
							"%s/skill:%s" % [target, str(skill_id)], true, issues)

				var mode := str(hotspot.get("mode", ""))
				if mode == "object" and _node_count(hotspot.get("graph", {})) > 0:
					_add(issues, "warning", "mode_object_with_graph", target,
						"物件模式热点仍带有非空 graph，运行时不会执行")
				if mode == "graph" and _array_size(hotspot.get("states", [])) > 0:
					_add(issues, "warning", "mode_graph_with_states", target,
						"交互图模式热点仍带有非空 states，运行时不会执行")
```

在函数返回前、`state_tables` 校验之后加入顶层技能图：

```gdscript
	var top_skill_graphs = data.get("skill_graphs", {})
	if top_skill_graphs is Dictionary:
		for graph_id in top_skill_graphs.keys():
			_validate_graph(top_skill_graphs[graph_id],
				"skill_graph:" + str(graph_id), true, issues)
```

增加辅助函数：

```gdscript
static func _node_count(graph) -> int:
	if graph is Dictionary and graph.get("nodes", []) is Array:
		return graph["nodes"].size()
	return 0


static func _array_size(value) -> int:
	return value.size() if value is Array else 0
```

**Step 4: 扩展 `_validate_graph()` 的节点字段检查**

在 `for node in nodes:` 循环里、现有 `change_transition` 检查之后加入：

```gdscript
		match node_type:
			"set_flag":
				for item in ACTIONS.validate(node):
					_add(issues, str(item.get("level", "error")),
						str(item.get("code", "bad_action")),
						target + "/" + node_id, str(item.get("message", "")))
			"show_text":
				if str(node.get("text", "")).strip_edges().is_empty() \
						and str(node.get("table", "")).strip_edges().is_empty():
					_add(issues, "warning", "show_text_no_content",
						target + "/" + node_id, "show_text 没有 text 或 table")
			"skill_check":
				if str(node.get("skill", "")).strip_edges().is_empty():
					_add(issues, "error", "skill_check_no_skill",
						target + "/" + node_id, "skill_check 缺少 skill")
			"play_dialogue":
				if str(node.get("entry", "")).strip_edges().is_empty():
					_add(issues, "warning", "play_dialogue_no_entry",
						target + "/" + node_id, "play_dialogue 缺少 entry")
			"branch":
				var cond = node.get("condition", [])
				if not (cond is Array) or cond.is_empty():
					_add(issues, "warning", "branch_no_condition",
						target + "/" + node_id, "branch 缺少 condition")
```

**Step 5: 跑测试**

Expected: 新断言 PASS，现有测试 PASS。

**Step 6: Commit**

```bash
git add addons/narrative_editor/Core/InteractionValidator.gd tests/test_interaction_validator.gd
git commit -m "feat: validate skill graphs and hotspot mode conflicts"
```

---

### Task 2.2：校验转场 ID 引用

**Files:**
- Modify: `addons/narrative_editor/Core/InteractionValidator.gd`
- Modify: `addons/narrative_editor/SceneWorkspace/SceneWorkspace.gd`
- Test: `tests/test_interaction_validator.gd`
- Test: `tests/test_scene_workspace.gd`

**Step 1: 写失败测试**

在 `tests/test_interaction_validator.gd` 末尾加入：

```gdscript
	var transition_data := {
		"hotspots": {
			"door": {
				"mode": "object",
				"states": [{"default": true, "text": "x", "actions": [
					{"type": "change_transition", "transition_id": "missing_action"},
				]}],
				"skill_graphs": {
					"侦查": {
						"nodes": [
							{"id": "evt", "type": "hotspot_event"},
							{"id": "go", "type": "change_transition", "transition_id": "missing_node"},
							{"id": "end", "type": "end"},
						],
						"edges": [
							{"from": "evt", "from_pin": "exec", "to": "go", "to_pin": "exec"},
							{"from": "go", "from_pin": "exec", "to": "end", "to_pin": "exec"},
						],
					},
				},
			},
		},
	}
	var ref_issues: Array = VALIDATOR.validate_transition_refs(transition_data, ["leave_home"])
	t.expect_has_issue(ref_issues, "unknown_transition_action", "动作引用未知转场")
	t.expect_has_issue(ref_issues, "unknown_transition_node", "技能图节点引用未知转场")
```

**Step 2: 实现 `validate_transition_refs`**

在 `InteractionValidator` 增加：

```gdscript
static func validate_transition_refs(data: Dictionary, known_ids: Array) -> Array:
	var issues: Array = []
	if not (data is Dictionary):
		return issues
	var known := {}
	for id in known_ids:
		known[str(id)] = true

	for hotspot_id in data.get("hotspots", {}).keys():
		var hs: Dictionary = data["hotspots"][hotspot_id]
		for row in hs.get("states", []):
			if not (row is Dictionary):
				continue
			for action in row.get("actions", []):
				if action is Dictionary and str(action.get("type", "")) == "change_transition":
					_check_transition(str(action.get("transition_id", "")),
						"hotspot:%s/action" % hotspot_id, "action", known, issues)
		_collect_graph_transitions(hs.get("graph", {}),
			"hotspot:%s/graph" % hotspot_id, known, issues)
		var skill_graphs = hs.get("skill_graphs", {})
		if skill_graphs is Dictionary:
			for skill_id in skill_graphs.keys():
				_collect_graph_transitions(skill_graphs[skill_id],
					"hotspot:%s/skill:%s" % [hotspot_id, str(skill_id)], known, issues)

	var top = data.get("skill_graphs", {})
	if top is Dictionary:
		for graph_id in top.keys():
			_collect_graph_transitions(top[graph_id],
				"skill_graph:" + str(graph_id), known, issues)
	return issues


static func _collect_graph_transitions(graph, target: String, known: Dictionary, issues: Array) -> void:
	if not (graph is Dictionary):
		return
	for node in graph.get("nodes", []):
		if node is Dictionary and str(node.get("type", "")) == "change_transition":
			_check_transition(str(node.get("transition_id", "")),
				target, "node", known, issues)


static func _check_transition(transition_id: String, target: String, kind: String,
		known: Dictionary, issues: Array) -> void:
	var id := transition_id.strip_edges()
	if id.is_empty():
		return
	if known.has(id):
		return
	var code := "unknown_transition_node" if kind == "node" else "unknown_transition_action"
	_add(issues, "error", code, target, "引用了不存在的转场: " + id)
```

**Step 3: 接入工作区**

在 `SceneWorkspace.gd` 顶部增加：

```gdscript
const INTERACTION_VALIDATOR := preload("res://addons/narrative_editor/Core/InteractionValidator.gd")
```

在 `validate_all()` 的 `interaction_issues` 计算之后加入：

```gdscript
	if context != null and context.db != null and _interaction_editor != null:
		var known_transitions: Array = []
		for tr in context.db.transitions:
			if tr is Dictionary:
				var tid := str(tr.get("transition_id", "")).strip_edges()
				if tid.is_empty():
					tid = str(tr.get("from", "")) + "->" + str(tr.get("to", ""))
				known_transitions.append(tid)
		interaction_issues.append_array(INTERACTION_VALIDATOR.validate_transition_refs(
			_interaction_editor.get("data"), known_transitions))
```

**Step 4: 跑测试**

Expected: 新断言 PASS；`test_scene_workspace` 仍 PASS。

**Step 5: Commit**

```bash
git add addons/narrative_editor/Core/InteractionValidator.gd \
        addons/narrative_editor/SceneWorkspace/SceneWorkspace.gd \
        tests/test_interaction_validator.gd
git commit -m "feat: validate transition references in interaction data"
```

---

### Task 2.3：状态变量引用与真实数据契约

**Files:**
- Modify: `tests/test_data_contracts.gd`
- Modify: `tests/test_scene_workspace.gd`（如可行）

**Step 1: 扩展契约测试**

在 `tests/test_data_contracts.gd` 顶部加入：

```gdscript
const VALIDATOR := preload("res://addons/narrative_editor/Core/InteractionValidator.gd")
```

在 `run(t)` 末尾加入（Task 1.5 已加入状态引用断言，这里追加真实校验器错误检查）：

```gdscript
	var issues: Array = VALIDATOR.validate(data)
	var errors: Array = []
	for item in issues:
		if str(item.get("level", "")) == "error":
			errors.append(item)
	t.expect(errors.size(), 0, "真实交互数据无错误: " + str(errors))
```

**Step 2: 工作区汇总冒烟**

在 `tests/test_scene_workspace.gd` 中，如果已有 `validate_all` 调用，断言返回数组且问题带 `domain`；没有则新增：

```gdscript
	var all: Array = workspace.validate_all()
	t.expect_true(all is Array, "工作区校验返回数组")
	for item in all:
		t.expect_true(item.has("domain"), "校验问题带 domain")
```

**Step 3: 跑测试并提交**

```bash
git add tests/test_data_contracts.gd tests/test_scene_workspace.gd
git commit -m "test: cover real interaction contracts and workspace validation"
```

---

### Phase 2 验收

- [ ] `InteractionValidator` 遍历 hotspot 级和顶层 `skill_graphs`。
- [ ] `set_flag` / `show_text` / `skill_check` / `play_dialogue` / `branch` 节点缺少关键字段会报错。
- [ ] `mode: object` + 非空 `graph`、`mode: graph` + 非空 `states` 会警告。
- [ ] 工作区「校验全部」能发现技能图里的未知 `transition_id`。
- [ ] 真实数据没有 `undefined_variable`、没有校验错误。
- [ ] 全量测试 `failures=0`。

---

## Phase 3：完善存档系统（导出前必须完成）

**目标：** 运行时资源改动写入 `user://`，`res://` 只读；读写失败可控；重启后资源恢复。

> 前置：Phase 1 已合入。Phase 3 与 Phase 4 可并行。

### Task 3.1：给 CharacterDB 加版本化覆盖层

**Files:**
- Modify: `Sctipt/CharacterDB.gd`
- Test: `tests/test_character_overlay.gd`（新建）
- Modify: `tests/run_tests.gd`

**Step 1: 写失败测试**

创建 `tests/test_character_overlay.gd`（完整内容见下）：

```gdscript
extends RefCounted

## 运行时资源覆盖层：默认数据 + user:// 覆盖；版本、坏档、写入失败。

const DEFAULT_PATH := "user://overlay_defaults.json"
const OVERLAY_PATH := "user://overlay_state.json"


func run(t) -> void:
	var old_path := CharacterDB.path
	var old_overlay := CharacterDB.override_path
	var old_enabled := CharacterDB.override_enabled

	CharacterDB.path = DEFAULT_PATH
	CharacterDB.override_path = OVERLAY_PATH
	CharacterDB.override_enabled = true
	_remove(OVERLAY_PATH)
	JsonHelper.save_json_file(DEFAULT_PATH, [_player()])
	CharacterDB.reload_from_disk()
	t.expect(CharacterDB.active_sheet().resource_value("MP"), 10, "读取默认资源")
	t.expect_true(CharacterDB.active_sheet().spend_resource("MP", 3), "扣除资源")
	t.expect_true(CharacterDB.save_runtime(), "写入覆盖层")
	t.expect_true(FileAccess.file_exists(OVERLAY_PATH), "覆盖层文件存在")

	CharacterDB.reload_from_disk()
	t.expect(CharacterDB.active_sheet().resource_value("MP"), 7, "重启后保留资源")

	var raw = JsonHelper.read_json_file(OVERLAY_PATH)
	raw["version"] = 999
	JsonHelper.save_json_file(OVERLAY_PATH, raw)
	CharacterDB.reload_from_disk()
	t.expect(CharacterDB.active_sheet().resource_value("MP"), 10, "版本不支持时回退默认")

	var file = FileAccess.open(OVERLAY_PATH, FileAccess.WRITE)
	file.store_string("{bad json")
	file.close()
	CharacterDB.reload_from_disk()
	t.expect(CharacterDB.active_sheet().resource_value("MP"), 10, "坏档回退默认")

	CharacterDB.override_path = "user://missing_dir/state.json"
	t.expect_false(CharacterDB.save_runtime(), "目录不存在时保存失败")

	CharacterDB.path = old_path
	CharacterDB.override_path = old_overlay
	CharacterDB.override_enabled = old_enabled
	CharacterDB.reload_from_disk()
	_remove(DEFAULT_PATH)
	_remove(OVERLAY_PATH)


func _player() -> Dictionary:
	return {
		"pid": 2, "name": "测试", "is_player": true,
		"sheet": {
			"age": 30,
			"characteristics": {"STR": 60, "CON": 60, "SIZ": 55, "DEX": 75, "APP": 50, "INT": 50, "POW": 60, "EDU": 55},
			"luck": 45, "skills": {}, "credit_rating": 15,
			"resources": {"MP": 10},
		},
	}


func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
```

在 `tests/run_tests.gd` 的 `TESTS` 加入 `res://tests/test_character_overlay.gd`，并在 `_initialize()` 开头加入：

```gdscript
	CharacterDB.override_enabled = false
```

> 全局关闭覆盖层，避免 `user://` 里的真实游玩存档污染其他测试；本测试会自己打开并在结束时恢复。

Expected: FAIL，`override_path` / `override_enabled` / `save_runtime` 不存在。

**Step 2: 实现覆盖层**

在 `Sctipt/CharacterDB.gd` 增加：

```gdscript
const SAVE_VERSION := 1
const OVERRIDE_PATH := "user://character_state.json"

## 运行时覆盖文件；测试可替换。仅保存资源，不写回 res://。
static var override_path := OVERRIDE_PATH
## 关闭后 reload 不读取覆盖层（测试默认关闭）。
static var override_enabled := true
static var _overrides: Dictionary = {}


static func reload_from_disk() -> void:
	var data = JsonHelper.read_json_file(path)
	_cache = data if data is Array else []
	_loaded = true
	_load_overrides()
	_apply_overrides()


static func _load_overrides() -> void:
	_overrides = {}
	# 编辑器里只显示作者默认数据；运行时游玩存档不进入编辑器。
	if Engine.is_editor_hint():
		return
	if not override_enabled:
		return
	if override_path.strip_edges().is_empty():
		return
	if not FileAccess.file_exists(override_path):
		return
	var raw = JsonHelper.read_json_file(override_path)
	if not (raw is Dictionary):
		push_warning("[CharacterDB] 覆盖存档解析失败，忽略: " + override_path)
		return
	if int(raw.get("version", 0)) != SAVE_VERSION:
		push_warning("[CharacterDB] 覆盖存档版本不支持，忽略: %s" % str(raw.get("version", 0)))
		return
	var characters = raw.get("characters", {})
	_overrides = characters if characters is Dictionary else {}


static func _apply_overrides() -> void:
	for pid_key in _overrides.keys():
		var entry = _overrides[pid_key]
		if not (entry is Dictionary):
			continue
		var character := _find_in_cache(int(pid_key))
		if character.is_empty() or not (character.get("sheet") is Dictionary):
			continue
		var sheet: Dictionary = character["sheet"]
		if not (sheet.get("resources") is Dictionary):
			sheet["resources"] = {}
		var resources = entry.get("resources", {})
		if not (resources is Dictionary):
			continue
		for name in resources.keys():
			var value = resources[name]
			if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
				sheet["resources"][str(name)] = maxi(0, int(value))


static func _find_in_cache(pid: int) -> Dictionary:
	for c in _cache:
		if c is Dictionary and int(c.get("pid", -1)) == pid:
			return c
	return {}


## 运行时只把当前玩家角色的资源写入 user://；不修改 res://。
static func save_runtime() -> bool:
	if Engine.is_editor_hint():
		return true
	if not override_enabled:
		return true
	if override_path.strip_edges().is_empty():
		return true
	var player := active()
	if player.is_empty() or not (player.get("sheet") is Dictionary):
		return false
	var sheet: Dictionary = player["sheet"]
	var resources: Dictionary = {}
	var raw_resources = sheet.get("resources", {})
	if raw_resources is Dictionary:
		for name in raw_resources.keys():
			var value = raw_resources[name]
			if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
				resources[str(name)] = int(value)
	var pid := str(int(player.get("pid", 0)))
	var all_characters := _overrides.duplicate(true)
	all_characters[pid] = {"resources": resources}
	var payload := {
		"version": SAVE_VERSION,
		"characters": all_characters,
	}
	if not JsonHelper.save_json_file(override_path, payload):
		push_warning("[CharacterDB] 运行时资源保存失败: " + override_path)
		return false
	_overrides = all_characters
	return true
```

给 `save_active()` 补注释：

```gdscript
## 编辑器/项目数据保存：写回 path（默认 res://Text/Characters.json）。
## 运行时资源请用 save_runtime()，不要写 res://。
static func save_active() -> bool:
	return save_all(_cache)
```

**Step 3: 跑测试**

Expected: 新测试 PASS。

**Step 4: Commit**

```bash
git add Sctipt/CharacterDB.gd tests/test_character_overlay.gd tests/run_tests.gd
git commit -m "feat: add versioned runtime character overlay"
```

---

### Task 3.2：SkillManager 改用运行时存档

**Files:**
- Modify: `Sctipt/Skills/SkillManager.gd`
- Test: `tests/test_skill_manager.gd`（更新注释/断言）

**Step 1: 修改扣费保存**

把 `SkillManager.request_execute()` 中的：

```gdscript
		CharacterDB.save_active()
```

改为：

```gdscript
		if not CharacterDB.save_runtime():
			push_warning("[SkillManager] 资源已扣除，但运行时存档写入失败: " + resource)
		Debug.narrative("state", "skill_cost %s %s %d" % [skill_id, resource, amount])
```

**Step 2: 更新测试注释**

`tests/test_skill_manager.gd` 原注释：

```gdscript
	# save_active() 会复制缓存，重新取一次当前角色卡再改资源。
```

改为：

```gdscript
	# save_runtime() 不复制缓存；重新取一次当前角色卡仍然更稳妥。
```

保留重新取 sheet 的代码。

**Step 3: 跑测试**

Expected: PASS。

**Step 4: Commit**

```bash
git add Sctipt/Skills/SkillManager.gd tests/test_skill_manager.gd
git commit -m "feat: persist skill resources to user data"
```

---

### Task 3.3：编辑器保存路径说明与文档

**Files:**
- Modify: `addons/narrative_editor/SkillEditor/SkillEditor.gd`（仅提示文案）
- Modify: `docs/DATA_MAP.md`
- Modify: `README.md`

**Step 1: 更新提示**

`SkillEditor.gd` 的提示文案改为：

```gdscript
	_form.add_child(_hint("资源写入角色卡默认数据；编辑器保存调用 save_active()。运行时消耗写入 user://，由 save_runtime() 负责。"))
```

**Step 2: 更新文档**

- `docs/DATA_MAP.md`：新增“运行时持久化”小节，说明 `res://Text/Characters.json` 是默认数据，`user://character_state.json` 是资源覆盖层、版本号、失败处理。
- `README.md` 的「已知限制」删除“导出后 res:// 只读”的旧描述（或改为“已通过 user:// 覆盖层解决”）。

**Step 3: 跑测试并提交**

```bash
git add addons/narrative_editor/SkillEditor/SkillEditor.gd docs/DATA_MAP.md README.md
git commit -m "docs: document runtime resource persistence"
```

---

### Phase 3 验收

- [ ] 运行时资源改动不再写 `res://`。
- [ ] 覆盖层有 `version` 字段；版本不支持时忽略并回退默认。
- [ ] 坏 JSON、缺失目录不会崩溃；`save_runtime()` 返回 false。
- [ ] 重启后 MP/HP/SAN/LUCK 保留。
- [ ] 编辑器保存仍然写 `res://Text/Characters.json`。
- [ ] 全量测试 `failures=0`。

---

## Phase 4：统一场景启动与切换

**目标：** 场景流是唯一启动入口；配置错误会显式报错；真实切换和技能清理有测试覆盖。

> 前置：Phase 1 已合入。Phase 3 与 Phase 4 可并行。

### Task 4.1：Main 改为唯一场景流入口

**Files:**
- Modify: `Sctipt/Main.gd`
- Modify: `Scene/main.tscn`
- Test: `tests/test_main_boot.gd`（新建）
- Modify: `tests/run_tests.gd`

**Step 1: 写失败测试**

创建 `tests/test_main_boot.gd`：

```gdscript
extends RefCounted

## Main 只走场景流；失败时不回退 Bunker。

const MAIN := preload("res://Sctipt/Main.gd")
const DIRECTOR := preload("res://Sctipt/SceneDirector.gd")
const TEMP_SCENES := "user://main_boot_scenes.json"
const TEMP_BAD := "user://main_boot_bad_scenes.json"


func run(t) -> void:
	DIRECTOR.pending_scene_id = ""
	DIRECTOR.pending_entry = ""

	JsonHelper.save_json_file(TEMP_SCENES, {
		"version": 1,
		"start": {"scene_id": "__start__", "kind": "start"},
		"end": {"scene_id": "__end__", "kind": "end"},
		"scenes": [{
			"scene_id": "S", "name": "S", "path": "",
			"entry_dialogue_id": "Boot.001",
			"files": {"dialogue": "res://Text/Accidental home.json", "interactions": "", "states": ""},
		}],
		"transitions": [{"from": "__start__", "to": "S", "label": "", "if": []}],
	})
	var main = MAIN.new()
	main.director = DIRECTOR.new()
	main.director.scenes_path = TEMP_SCENES
	main.scenes_path = TEMP_SCENES
	var panel := MockPanel.new()
	t.expect_true(main._boot(panel), "场景流启动成功")
	t.expect(panel.started_entry, "Boot.001", "从场景入口开始")
	t.expect_false(main.has_method("_pick_entry"), "不再有 Bunker 入口选择")
	main.director.free()
	main.free()
	panel.free()

	JsonHelper.save_json_file(TEMP_BAD, {
		"version": 1,
		"start": {"scene_id": "__start__", "kind": "start"},
		"end": {"scene_id": "__end__", "kind": "end"},
		"scenes": [{
			"scene_id": "S", "name": "S", "path": "",
			"entry_dialogue_id": "",
			"files": {"dialogue": "", "interactions": "", "states": ""},
		}],
		"transitions": [{"from": "__start__", "to": "S", "label": "", "if": []}],
	})
	var bad_main = MAIN.new()
	bad_main.director = DIRECTOR.new()
	bad_main.director.scenes_path = TEMP_BAD
	bad_main.scenes_path = TEMP_BAD
	var bad_panel := MockPanel.new()
	t.expect_false(bad_main._boot(bad_panel), "配置错误时启动失败")
	t.expect(bad_panel.started_entry, "", "失败时不播放旧剧情")
	bad_main.director.free()
	bad_main.free()
	bad_panel.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_SCENES))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_BAD))


class MockPanel:
	extends Node
	signal dialogue_finished(entry: String)
	var started_entry := ""
	func load_dialogue_file(_path: String) -> bool: return true
	func start_dialogue(entry: String) -> bool:
		started_entry = entry
		return true
```

在 `tests/run_tests.gd` 加入 `res://tests/test_main_boot.gd`。

Expected: FAIL，`_boot` 不存在 / `_pick_entry` 仍存在。

**Step 2: 重写 Main.gd**

把 `Sctipt/Main.gd` 改成：

```gdscript
extends Node3D

## 主线入口：始终由 Text/Scenes.json 驱动。
## 场景流启动失败时直接报错，不再回退旧 Bunker 剧情。

const DIRECTOR_SCRIPT := preload("res://Sctipt/SceneDirector.gd")

@onready var panel: Node = $Mainpanle

@export_file("*.json") var scenes_path := "res://Text/Scenes.json"

var director
var _active_panel


func _ready() -> void:
	director = DIRECTOR_SCRIPT.new()
	director.name = "SceneDirector"
	director.scenes_path = scenes_path
	add_child(director)
	director.scene_entered.connect(func(scene_id: String) -> void:
		print("[SceneFlow] 进入场景: ", scene_id))
	director.flow_finished.connect(func() -> void:
		print("[SceneFlow] 流程结束"))
	if not _boot(panel):
		push_error("[SceneFlow] 启动失败：请检查 Text/Scenes.json 的开始节点、对话文件与入口")


## 可测试的启动逻辑：只加载场景流。
func _boot(target_panel) -> bool:
	if director == null or target_panel == null:
		return false
	if not target_panel.has_signal("dialogue_finished"):
		return false
	if not director.load_scenes():
		Debug.narrative("scene", "boot failed: 无法读取场景索引 %s" % scenes_path)
		return false
	_active_panel = target_panel
	if not target_panel.dialogue_finished.is_connected(_on_dialogue_finished):
		target_panel.dialogue_finished.connect(_on_dialogue_finished)
	if not director.start(target_panel):
		Debug.narrative("scene", "boot failed: 场景流无法启动")
		return false
	return true


func _on_dialogue_finished(_entry_name: String) -> void:
	if director != null and _active_panel != null:
		director.on_dialogue_finished(_active_panel)
```

在 `Scene/main.tscn` 删除 `use_scene_flow = true` 这一行。

**Step 3: 跑测试**

Expected: 新测试 PASS；其他测试 PASS。

**Step 4: Commit**

```bash
git add Sctipt/Main.gd Scene/main.tscn tests/test_main_boot.gd tests/run_tests.gd
git commit -m "refactor: make scene flow the only boot path"
```

---

### Task 4.2：清理 mainpanle 的 Bunker 默认值

**Files:**
- Modify: `Dode/mainpanle.gd`
- Test: `tests/test_main_boot.gd`（或新增断言）

**Step 1: 写失败测试**

在 `tests/test_main_boot.gd` 末尾加入：

```gdscript
	var panel_scene = load("res://Scene/mainpanle.tscn").instantiate()
	panel_scene._ready()
	t.expect(panel_scene.get("dialogue_path"), "", "对话面板不再默认加载 Text.json")
	t.expect_false(panel_scene.is_active(), "空默认路径不启动对话")
	panel_scene.free()
```

Expected: FAIL。

**Step 2: 修改默认值与加载守卫**

`Dode/mainpanle.gd`：

```gdscript
@export_file("*.json") var dialogue_path: String = ""
```

`_ready()`：

```gdscript
	GameState.state_changed.connect(_on_state_changed)
	if not dialogue_path.strip_edges().is_empty():
		load_dialogue_file(dialogue_path)
	if not auto_start_entry.is_empty() and not dialogues.is_empty():
		start_dialogue(auto_start_entry)
```

**Step 3: 跑测试**

Expected: PASS。

**Step 4: Commit**

```bash
git add Dode/mainpanle.gd tests/test_main_boot.gd
git commit -m "refactor: remove Bunker default dialogue from main panel"
```

---

### Task 4.3：Bunker 残留引用审计

**Files:**
- Modify: `docs/DATA_MAP.md`
- Modify: `README.md`
- Modify: `Sctipt/Main.gd`（确认无引用）
- 不改 `Text/Text.json`、`Text/States/Bunker.json`

**Step 1: 审计**

```bash
grep -rn "Bunker\|Text/Text.json\|States/Bunker.json" Sctipt/ Dode/ Scene/ --include="*.gd" --include="*.tscn"
```

Expected:
- `Sctipt/Main.gd` 无输出。
- `Dode/mainpanle.gd` 无默认路径引用。
- 编辑器插件里可能还有默认路径（`SceneDatabase.DEFAULT_DIALOGUE`、`DialogueEditor` 默认值）——记录但不改运行时。

**Step 2: 文档标注**

在 `docs/DATA_MAP.md` 写明：

- `Text/Text.json` 与 `Text/States/Bunker.json` 是归档数据，不在 `Scenes.json`，运行时不再读取。
- 编辑器里如果仍有默认 `Text.json`，只影响“新建场景”的默认值，不影响启动。

在 `README.md` 的已知限制里加入/保留一条：“Bunker 数据保留为归档，不参与当前场景流”。

**Step 3: Commit**

```bash
git add docs/DATA_MAP.md README.md
git commit -m "docs: mark Bunker data as archived"
```

---

### Task 4.4：测试运行器支持 async

**Files:**
- Modify: `tests/run_tests.gd`
- Test: `tests/test_scene_switch_real.gd`（下一步）

**Step 1: 修改运行器**

把 `_initialize()` 改为可等待：

```gdscript
func _initialize() -> void:
	for path in TESTS:
		var script: GDScript = load(path)
		if script == null or not script.can_instantiate():
			printerr("无法加载测试: ", path)
			_failures += 1
			continue
		print("== ", path)
		var test = script.new()
		if test.has_method("run_async"):
			await test.run_async(self)
		else:
			test.run(self)
	print("checks=%d failures=%d" % [_checks, _failures])
	if _failures == 0:
		print("ALL TESTS PASSED")
		quit(0)
	else:
		printerr("TESTS FAILED")
		quit(1)
```

> 本 Task 不要添加 `CharacterDB.override_enabled = false`：该属性由 Phase 3 引入。若 Phase 3 已合入，合并时保留那一行即可。

**Step 2: 写一个最小 async 冒烟测试**

创建 `tests/test_async_runner.gd`：

```gdscript
extends RefCounted

func run_async(t) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	t.expect_true(tree != null, "async 测试能等待一帧")
```

加入 `TESTS`，运行全量测试。Expected: PASS，且后续测试继续执行。

> 如果 Godot 4.8 的 `SceneTree._initialize` 不允许 await（表现为测试停在 async 测试后不再继续），改用下面的备选方案：
> 在 `_initialize()` 里不直接 await，而是用 `call_deferred("_run_all")` 启动一个 async 函数：
> ```gdscript
> func _initialize() -> void:
> 	_run_all.call_deferred()
>
> func _run_all() -> void:
> 	await _run_group(TESTS)
> 	_finish()
> ```
> 两种方案都必须在提交前验证“async 测试之后仍有后续测试输出”。

**Step 3: Commit**

```bash
git add tests/run_tests.gd tests/test_async_runner.gd
git commit -m "test: support awaiting async integration tests"
```

---

### Task 4.5：真实场景切换测试

**Files:**
- Create: `tests/test_scene_switch_real.gd`
- Modify: `tests/run_tests.gd`

**Step 1: 写测试**

创建 `tests/test_scene_switch_real.gd`：

```gdscript
extends RefCounted

## 真实 change_scene_to_file：不用注入 scene_changer。

const TARGET := "res://Scene/control.tscn"
const TEMP_SCENES := "user://scene_switch_real.json"


func run_async(t) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	tree.change_scene_to_file(TARGET)
	await tree.process_frame
	await tree.process_frame
	t.expect_true(tree.current_scene != null, "真实切换后存在当前场景")
	t.expect(tree.current_scene.scene_file_path, TARGET, "真实切换到目标场景")

	JsonHelper.save_json_file(TEMP_SCENES, {
		"version": 1,
		"scenes": [
			{"scene_id": "A", "path": "", "entry_dialogue_id": "", "files": {}},
			{"scene_id": "B", "path": "", "entry_dialogue_id": "", "files": {}},
		],
		"transitions": [{
			"transition_id": "to_control", "from": "A", "to": "B",
			"target_type": "scene", "target_scene_path": TARGET, "if": [],
		}],
	})
	TransitionController.scene_changer = Callable()
	TransitionController.reload(TEMP_SCENES)

	var target = SkillTarget.new()
	target.id = "switch_probe"
	target.kind = "hotspot"
	SkillManager.register_target(target)
	t.expect_true(SkillManager.get_detector().get("_targets").has("switch_probe"), "技能目标已注册")

	var panel := MockPanel.new()
	var result: Dictionary = TransitionController.request("to_control", panel)
	t.expect_true(bool(result.get("ok", false)), "scene 转场请求成功")
	await tree.process_frame
	await tree.process_frame
	t.expect(tree.current_scene.scene_file_path, TARGET, "TransitionController 真实切换")
	t.expect_false(SkillManager.get_detector().get("_targets").has("switch_probe"), "切场景清空技能目标")
	t.expect_false(SkillManager.is_busy(), "切场景后技能空闲")

	TransitionController.scene_changer = Callable()
	TransitionController.reload("res://Text/Scenes.json")
	panel.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_SCENES))


class MockPanel:
	extends Node
	signal dialogue_finished(entry: String)
	func load_dialogue_file(_path: String) -> bool: return true
	func start_dialogue(_entry: String) -> bool: return true
```

加入 `TESTS`。

**Step 2: 跑测试**

Expected: PASS。如果 `change_scene_to_file` 在 headless 下返回错误，记录错误码并改用 `PackedScene.instantiate()` + `tree.root.add_child` 的等价测试；但在改动前先确认 `TransitionController` 的真实 API 调用路径没有被注入替换。

**Step 3: Commit**

```bash
git add tests/test_scene_switch_real.gd tests/run_tests.gd
git commit -m "test: cover real scene switching and skill cleanup"
```

---

### Phase 4 验收

- [ ] `Main.gd` 没有 `_pick_entry` / Bunker 回退。
- [ ] `Scene/main.tscn` 没有 `use_scene_flow` 覆盖。
- [ ] `mainpanle` 默认不加载 `Text.json`。
- [ ] 场景流配置错误时 `push_error`，不播放旧剧情。
- [ ] 真实 `change_scene_to_file` 有 headless 测试。
- [ ] 切场景后技能目标清空、执行取消。
- [ ] 全量测试 `failures=0`。

---

## Phase 5：工程整理与测试解耦

**目标：** 删除旧文件/旧编辑器，按机制 / 数据契约 / 真实流程拆分测试，收尾文档。

> 前置：Phase 1–4 已全部合入。

### Task 5.1：删除旧交互编辑器与旧数据

**Files:**
- Delete: `Text/tutorial_home_scene.json`
- Delete: `addons/dialogue_graph/scene_interaction_editor.gd`（及 `.uid`）
- Delete: `tests/test_scene_interaction_editor.gd`（及 `.uid`）
- Modify: `docs/DATA_MAP.md`
- Modify: `docs/JSON_AUTHORING_GUIDE.md`
- Modify: `Dode/tutorial_hotspot.gd`（如果 Task 1.5 未改）

**Step 1: 确认无引用**

```bash
grep -rn "scene_interaction_editor\|tutorial_home_scene" --include="*.gd" --include="*.tscn" --include="*.cfg" . | grep -v "Text/Backups"
```

Expected: 只有即将删除的文件自身和文档条目。

**Step 2: 删除**

```bash
git rm Text/tutorial_home_scene.json
git rm addons/dialogue_graph/scene_interaction_editor.gd addons/dialogue_graph/scene_interaction_editor.gd.uid
git rm tests/test_scene_interaction_editor.gd tests/test_scene_interaction_editor.gd.uid
```

如果 `.uid` 文件不存在，忽略对应报错。

**Step 3: 从测试运行器移除**

删除 `tests/run_tests.gd` 中的 `res://tests/test_scene_interaction_editor.gd`。

**Step 4: 更新文档**

- `docs/DATA_MAP.md` 删除旧文件条目和“旧版交互数据”章节。
- `docs/JSON_AUTHORING_GUIDE.md` 删除旧文件说明。

**Step 5: 跑测试并提交**

```bash
git add -A
git commit -m "chore: remove legacy scene interaction editor and data"
```

---

### Task 5.2：拆分测试类别

**Files:**
- Modify: `tests/run_tests.gd`

**Step 1: 改成三组**

把 `TESTS` 拆成：

```gdscript
const MECHANISM_TESTS := [
	"res://tests/test_graph_model.gd",
	"res://tests/test_validator.gd",
	"res://tests/test_auto_layout.gd",
	"res://tests/test_json_io.gd",
	"res://tests/test_coc_dice.gd",
	"res://tests/test_coc_rules.gd",
	"res://tests/test_coc_sheet.gd",
	"res://tests/test_coc_creation.gd",
	"res://tests/test_coc_dialogue.gd",
	"res://tests/test_dialogue_wait.gd",
	"res://tests/test_dialogue_lifecycle.gd",
	"res://tests/test_room_exploration_session.gd",
	"res://tests/test_exploration_flow.gd",
	"res://tests/test_exploration_validator.gd",
	"res://tests/test_interaction_graph.gd",
	"res://tests/test_state_table.gd",
	"res://tests/test_interaction_runner.gd",
	"res://tests/test_skill_runner.gd",
	"res://tests/test_skill_target_detector.gd",
	"res://tests/test_skill_manager.gd",
	"res://tests/test_dialogue_global_check.gd",
	"res://tests/test_skill_toolbar.gd",
	"res://tests/test_check_popup.gd",
	"res://tests/test_skill_editor.gd",
	"res://tests/test_scene_database.gd",
	"res://tests/test_scene_validator.gd",
	"res://tests/test_scene_editor.gd",
	"res://tests/test_scene_context.gd",
	"res://tests/test_dialogue_editor_tab.gd",
	"res://tests/test_editor_router.gd",
	"res://tests/test_scene_workspace.gd",
	"res://tests/test_state_database.gd",
	"res://tests/test_state_validator.gd",
	"res://tests/test_state_editor.gd",
	"res://tests/test_history_manager.gd",
	"res://tests/test_interaction_validator.gd",
	"res://tests/test_action_registry.gd",
	"res://tests/test_state_selector.gd",
	"res://tests/test_condition_editor.gd",
	"res://tests/test_game_state.gd",
	"res://tests/test_input_ui_gate.gd",
	"res://tests/test_validation_service.gd",
	"res://tests/test_migration_service.gd",
	"res://tests/test_scene_director.gd",
	"res://tests/test_transition_controller.gd",
	"res://tests/test_dialogue_transition.gd",
	"res://tests/test_transition_trigger.gd",
	"res://tests/test_async_runner.gd",
]

const CONTRACT_TESTS := [
	"res://tests/test_characters.gd",
	"res://tests/test_coc_data.gd",
	"res://tests/test_character_resources.gd",
	"res://tests/test_text_data.gd",
	"res://tests/test_accidental_story.gd",
	"res://tests/test_skill_config.gd",
	"res://tests/test_transition_compat.gd",
	"res://tests/test_data_contracts.gd",
]

const INTEGRATION_TESTS := [
	"res://tests/test_room_exploration_flow.gd",
	"res://tests/test_tutorial_home.gd",
	"res://tests/test_tutorial_objective.gd",
	"res://tests/test_skill_success_actions.gd",
	"res://tests/test_skill_tutorial_integration.gd",
	"res://tests/test_scene_interaction_panel.gd",
	"res://tests/test_main_boot.gd",
	"res://tests/test_character_overlay.gd",
	"res://tests/test_scene_switch_real.gd",
]
```

> `test_scene_switch_real.gd` 会把 `current_scene` 改成 `Scene/control.tscn` 且不恢复，
> 所以它必须留在 `INTEGRATION_TESTS` 的最后；其他测试不依赖当前场景，但仍不要把它挪到中间。

把 `_initialize()` 改成：

```gdscript
func _initialize() -> void:
	# 用 load() 延迟到运行时：--script 主脚本会在 autoload 注册前编译，
	# 直接写 CharacterDB.override_enabled 会让 CharacterSheet 的 GameState 引用解析失败。
	var character_db = load("res://Sctipt/CharacterDB.gd")
	if character_db != null:
		character_db.override_enabled = false
	await _run_group("机制", MECHANISM_TESTS)
	await _run_group("数据契约", CONTRACT_TESTS)
	await _run_group("真实流程", INTEGRATION_TESTS)
	print("checks=%d failures=%d" % [_checks, _failures])
	if _failures == 0:
		print("ALL TESTS PASSED")
		quit(0)
	else:
		printerr("TESTS FAILED")
		quit(1)


func _run_group(label: String, paths: Array) -> void:
	print("===== %s =====" % label)
	for path in paths:
		var script: GDScript = load(path)
		if script == null or not script.can_instantiate():
			printerr("无法加载测试: ", path)
			_failures += 1
			continue
		print("== ", path)
		var test = script.new()
		if test.has_method("run_async"):
			await test.run_async(self)
		else:
			test.run(self)
```

**Step 2: 跑测试**

Expected: 输出三组标题，`ALL TESTS PASSED`。

**Step 3: Commit**

```bash
git add tests/run_tests.gd
git commit -m "refactor: split tests into mechanism, contract, and integration groups"
```

---

### Task 5.3：state_tables 归属澄清

**Files:**
- Modify: `docs/DATA_MAP.md`
- Modify: `docs/JSON_AUTHORING_GUIDE.md`
- Modify: `addons/narrative_editor/SceneWorkspace/StateEditor/StateEditor.gd`（注释）

**Step 1: 文档**

在 `docs/DATA_MAP.md` 增加：

- `Text/States/*.json` 只拥有**变量定义**。
- 交互文件里的 `state_tables` 是**交互图节点的展示表**，不迁移到 `Text/States/`。
- 当前真实数据没有 `state_tables`；编辑器仍保留该能力，供图模式热点使用。

**Step 2: 代码注释**

`StateEditor.gd` 顶部注释改为：

```gdscript
## 状态页只管理变量定义；交互图的展示表（state_tables）仍在「物品」页维护。
```

**Step 3: Commit**

```bash
git add docs/DATA_MAP.md docs/JSON_AUTHORING_GUIDE.md \
        addons/narrative_editor/SceneWorkspace/StateEditor/StateEditor.gd
git commit -m "docs: clarify state table ownership"
```

---

### Task 5.4：文档与 README 收尾

**Files:**
- Modify: `README.md`
- Modify: `docs/DATA_MAP.md`
- Modify: `docs/JSON_AUTHORING_GUIDE.md`

**Step 1: 更新测试基线**

跑全量测试，把 README 里的 `checks=NNNN` 更新为实际值。

**Step 2: 删除已解决的限制**

- 删除“导出后 res:// 只读未解决”。
- 删除“state_tables 仍在交互文件，容易混淆”（改为已澄清）。
- 删除“旧版 tutorial_home_scene.json 保留”。
- 删除 DATA_MAP §11 的“`scene / both` 真实 `change_scene_to_file` 未做 headless 自动化”；
  Phase 4 已有 `tests/test_scene_switch_real.gd`。
- 保留“淡入淡出 / 过渡文字仍需进游戏手动验收”，如果这部分仍未自动化。

**Step 3: 新增技术债清理说明**

在 `docs/DATA_MAP.md` 增加一小节：五阶段清理后的数据/校验/存档边界。

**Step 4: Commit**

```bash
git add README.md docs/DATA_MAP.md docs/JSON_AUTHORING_GUIDE.md
git commit -m "docs: finalize tech debt cleanup"
```

---

### Task 5.5：LICENSE（阻塞项）

**Step 1: 询问项目所有者**

不要擅自添加许可证。执行终端必须向用户确认：

- 是否开源？
- 选择 MIT / Apache-2.0 / 其他 / 暂不添加？

**Step 2: 只在确认后添加**

如果确认 MIT，创建 `LICENSE`（标准 MIT 文本，年份 2026，版权人按用户提供）。否则跳过，并在 README 保留“未添加 LICENSE”。

**Step 3: Commit（仅添加时）**

```bash
git add LICENSE
git commit -m "chore: add project license"
```

---

### Phase 5 验收

- [ ] 旧交互文件、旧编辑器、旧测试已删除，仓库无残留引用。
- [ ] 测试输出分「机制 / 数据契约 / 真实流程」三组。
- [ ] `state_tables` 归属在文档中明确。
- [ ] README/DATA_MAP 与当前实现一致。
- [ ] LICENSE 状态已由用户确认（添加或明确暂不添加）。
- [ ] 全量测试 `failures=0`。

---

## 附录 A：阶段依赖与并行矩阵

| 阶段 | 依赖 | 可并行 | 主要文件 |
|---|---|---|---|
| 1 数据统一 | 基线提交 | 否，必须最先 | `Text/States/*`、`Text/tutorial_home_interactions.json`、`scene_interaction_panel.gd`、`InteractionValidator.gd` |
| 2 校验系统 | 1 合入 | 可与 3/4 并行 | `InteractionValidator.gd`、`SceneWorkspace.gd`、validator 测试 |
| 3 存档 | 1 合入 | 可与 2/4 并行 | `CharacterDB.gd`、`SkillManager.gd`、存档测试 |
| 4 启动 | 1 合入 | 可与 2/3 并行 | `Main.gd`、`main.tscn`、`mainpanle.gd`、场景切换测试 |
| 5 收尾 | 1–4 全部合入 | 否 | 测试运行器、旧文件、README/DATA_MAP |

并行时唯一容易冲突的是 `tests/run_tests.gd`：各终端只在自己的测试数组/追加位置改动；合并时保留所有新测试。

---

## 附录 B：每阶段提交前检查清单

- [ ] JSON 可解析（`node -e "JSON.parse(...)"`）。
- [ ] `--headless --editor --quit` 无脚本错误。
- [ ] 全量测试 `ALL TESTS PASSED`。
- [ ] 没有修改本阶段之外剧情数据。
- [ ] 没有新增第二套执行器 / 结果卡 / 技能入口。
- [ ] 提交信息符合项目风格。
- [ ] 文档只改本阶段涉及的部分。

---

## 附录 C：回滚策略

| 现象 | 回滚方式 |
|---|---|
| Phase 1 删除 graph 后某测试依赖旧图 | `git revert <commit>`，并把该测试改用 fixture 自建数据 |
| Phase 2 新校验对真实数据报错 | 先确认是真实错误还是规则过严；规则过严则把 level 降为 warning，不要删除校验 |
| Phase 3 覆盖层导致测试互相污染 | 确认 `run_tests.gd` 设置了 `CharacterDB.override_enabled = false`；每个覆盖层测试自己管理临时路径 |
| Phase 4 async 运行器不稳定 | 回退到 `call_deferred` 方案；仍不稳定则把真实切换测试移到独立脚本命令，不阻塞主测试 |
| Phase 5 删除旧文件导致未知引用 | `git revert`，先用 `grep` 补全引用再删 |

---

## 附录 D：完成定义（DoD）

- 作者在编辑器看到的热点字段与实际运行一致。
- 技能图结构错误、模式冲突、未知转场 ID、未声明变量在编辑期可见。
- 运行时资源持久化在 `user://`，导出后不依赖 `res://` 可写。
- 游戏只有一个启动入口，配置错误显式报错。
- 旧文件和旧编辑器清理完成，测试按三类组织。
- 全量测试 `failures=0`，README/DATA_MAP/JSON 指南与实现一致。
