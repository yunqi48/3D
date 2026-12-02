# 状态与动作系统代码审查

> 日期：2026-12-02
> 范围：`GameState`、`InteractionRunner`、`scene_interaction_panel`、`StateEditor`、`ConditionEditor`、`InteractionValidator`
> 目的：确认现有能力，避免重复开发；为「通用状态与动作系统」第一版确定真实缺口。
> 结论：**不需要新建一套 StateManager / ActionExecutor。现有系统已经能执行状态修改，主要缺的是编辑体验、统一校验、状态变化通知和条件求值收敛。**
>
> **执行后修订（2026-12-02）**：`state_changed` 信号已实现，但第一版**不自动订阅**。
> 物件描述保留“先显示文本、再执行动作”的语义：第一次点击显示当前状态文本，动作修改状态后不立即刷新，下一次点击才显示新文本。
> 这样书桌第一次点击显示“一张桌子，上面有你昨天买的可乐”，第二次点击才显示“一张桌子”。

---

## 1. 总体结论

现有系统已经具备一条可运行的最小链路：

```
Text/States/*.json 定义变量
        ↓
states[].if 条件匹配（StateTable / ConditionEditor）
        ↓
states[].actions[] 配置动作
        ↓
InteractionRunner → GameState.apply_effects()
        ↓
GameState.vars 更新
```

它已经支持：

- 变量定义、默认值、全局/场景作用域；
- `flag / num / str`；
- 条件 `== / != / > / < / >= / <=`；
- 状态动作 `set / add / toggle`；
- 物件状态动作、交互图 `set_flag` 节点、对话 `set` 效果；
- 进入场景时补齐默认值（不覆盖已有运行值）；
- 对话选项条件、场景转场条件；
- 变量引用扫描和状态校验。

因此第一版应定位为：

> **统一编辑体验 + 补强运行时通知/校验 + 收敛重复的条件与动作逻辑。**

而不是重新实现状态系统。

---

## 2. 逐文件审查

### 2.1 `Sctipt/GameState.gd`

**职责**

- 运行时变量存储：`vars: Dictionary`（扁平 `name -> value`）。
- 条件求值：`evaluate_conditions()` / `evaluate_condition()`。
- 效果执行：`apply_effects(effects)`。
- 默认值初始化：`apply_state_defaults(scene_id, states_path)`。
- 检定入口：`roll_check()`。
- 存档：`save()` / `load_save()`。

**当前协议**

```gdscript
["flag", "cola_taken", "set", true]
["flag", "light_on", "toggle"]
["num", "trust", "add", 1]
["str", "stage", "set", "chapter_2"]
["check", "侦查", "regular", "check_result"]
```

**发现**

1. **没有状态变化信号**：`_set_var()` 只写 `vars` 和 Debug 日志，物件描述无法在动作执行后立即刷新。
2. **条件逻辑与 `StateTable` 重复**：
   - `GameState` 支持 `flag/num/str/skill/stat`，不支持 `unlocked`；
   - `StateTable` 支持 `flag/num/str/unlocked/skill/stat`；
   - 两边都是“变量缺失 → false”。
3. **`apply_effects` 静默忽略未知类型/操作**：
   - 未知 `kind` 直接跳过；
   - `flag` 只处理 `set/toggle`，`num` 只处理 `set/add`，`str` 只处理 set；
   - 没有返回执行结果，也没有类型校验。
4. **运行时 `vars` 是扁平命名空间**：
   - 全局变量和场景变量合并到同一个 `vars`；
   - 不同场景的同名变量会互相覆盖（目前靠命名规范避免）。
5. **默认值初始化只补缺**：`_merge_state_defaults()` 不覆盖已有值，行为正确；但没有记录变量来源和作用域。
6. **`load_save()` 会整体替换 `vars`**，之后不会重新补默认值；读档后可能出现未定义变量。

**结论**

- 保留 `apply_effects()` 作为唯一运行时效果入口。
- 新增 `state_changed` 信号。
- 后续可新增 `evaluate_condition()` 的统一实现，或让 `StateTable` 复用 `GameState` 的条件函数；但第一版可以先保持两套，避免大改。
- 不建议第一版重写为 `StateManager` 类。

---

### 2.2 `Sctipt/SceneInteraction/InteractionRunner.gd`

**职责**

- 执行物件模式：匹配状态 → 显示文本 → 执行动作。
- 执行交互图模式：`exec` 引脚流转、数据引脚拉取。
- 异步节点：`play_dialogue`、`skill_check`，通过 `resume_*` 继续。
- 支持动作：`set_flag`、`unlock_hotspot`、`play_dialogue`、`skill_check`、`leave_scene`。

**物件模式顺序**

```gdscript
var row := StateTableScript.find_row(states, context)
var text := row.text
if text.is_empty(): text = hotspot.content
if text.is_empty(): text = hotspot.description
show_text.emit(text)
// 然后执行 row.actions
```

**发现**

1. **先显示文本，再执行动作**：动作修改状态后，当前文本不会重新计算。这是现有交互语义，应保留为默认；需要“立即刷新”时再显式通知。
2. **动作没有 `enabled` 字段**：无法临时禁用某条动作。
3. **动作没有独立条件**：动作只能挂在状态条件下面，不能单独判断。
4. **未知动作被静默跳过**：`_` 分支只 `index += 1`，没有警告或校验。
5. **没有执行结果**：动作执行成功/失败无法反馈给编辑器或调试层。
6. **物件/交互图两套执行分支**：
   - 物件 `set_flag` 直接调 `GameState.apply_effects`；
   - 图节点 `set_flag` 走 `_apply_effects()`；
   - 语义一致，但代码重复，可抽公共函数。
7. **没有状态变化后的刷新入口**：`show_text` 之后不会因 `GameState.vars` 改变而重算。
8. **`skill_check` 物件分支已支持** `success / failure` 动作数组，这部分可以复用。

**结论**

- 保留现有执行顺序。
- 第一版新增 `GameState.state_changed`，由场景层监听并刷新当前物件描述。
- 第二版再考虑 `enabled`、动作条件、执行结果。

---

### 2.3 `addons/dialogue_graph/scene_interaction_panel.gd`

**职责**

- 物件/交互图编辑页。
- 物件 Inspector：名称、描述、内容、技能解锁字段、物件状态列表。
- 每条状态：条件编辑器、文本、动作 JSON、结构化 `set_flag` 编辑、结构化 `skill_check` 编辑。
- 交互图：GraphEdit、节点 Inspector、连线。
- 底部状态表（供交互图节点使用）。

**现有能力**

- 状态条件使用 `NarrativeConditionEditor`。
- `set_flag` 已有结构化控件：类型 / 变量名（手输）/ 操作 / 值。
- `skill_check` 已有技能下拉、难度下拉、成功/失败动作 JSON。
- 每个状态包在 `PanelContainer` 里，删除会整块移除。
- 保存走 `JsonService`，历史走 `HistoryManager`。

**发现**

1. **变量名仍是手输**：没有读取 `StateDatabase` 的变量列表，容易拼写错误或类型不匹配。
2. **动作编辑与对话编辑器重复**：`dialogue_editor.gd` 里也有一套类型/变量/操作/值 UI，格式相同但实现不同。
3. **`SET_FLAG_KINDS` / `SET_FLAG_OPS` 在面板里硬编码**，与运行时支持的 kind/op 没有统一来源。
4. **没有动作排序/启用/说明**：顺序固定为数组顺序，不能拖拽或上下移动。
5. **没有动作级校验**：面板保存前不检查动作字段是否合法。
6. **原始动作 JSON 与结构化控件并存**：手动改 JSON 后结构化控件可能过期；现有代码用重建 Inspector 兜底，但体验一般。
7. **状态顺序/默认规则没有编辑提示**：运行时“从上到下匹配，第一条成立即停止；`default` 是兜底”，UI 没有明确标记。
8. **`if` 条件与 `actions` 在同一个状态里**：动作没有独立条件，符合当前运行时语义。

**结论**

- 第一版优先加变量下拉（`StateSelector`）和 `ActionRegistry` 校验。
- 动作排序/启用/独立条件放后续版本。
- 不需要推翻现有 `actions[]` 结构。

---

### 2.4 `addons/narrative_editor/SceneWorkspace/StateEditor/StateEditor.gd`

**职责**

- 变量列表（全局/场景）。
- 变量 Inspector：类型、默认值、说明、引用分析。
- 新增/删除/重命名变量。
- 导入缺失变量、重新扫描引用。
- 校验结果列表。

**现有能力**

- 变量 `name` 同时作为稳定 ID 和显示名。
- 类型 `flag / num / str`。
- 作用域通过 `global_vars` / `scene_vars` 两个数组表达。
- 删除变量后可通过 `StateValidator` 发现未定义引用（事后校验）。
- 重命名不会自动改写对话/交互里的旧引用。

**发现**

1. **没有向其他编辑器暴露变量列表**：物品/对话编辑器无法读取当前场景变量。
2. **没有独立显示名（label）**：`name` 既是 ID 又是显示文本。
3. **删除被引用变量没有即时警告/确认**：只在事后校验中出现。
4. **`stat` 不在变量类型里**：`stat` 目前只作为条件读取角色卡，不是可存储变量。
5. **引用扫描不区分作用域**：同名变量只按名字聚合，可能出现跨作用域误报/漏报。
6. **重命名不更新引用**：容易留下旧引用。

**结论**

- 第一版新增 `variable_options()` 给其他编辑器读取。
- 显示名、删除确认、引用批量重命名放后续版本。

---

### 2.5 `addons/narrative_editor/Shared/ConditionEditor.gd`

**职责**

- 编辑条件数组 `[kind, name, op, value]`。
- 支持 `flag / num / str / unlocked / skill / stat`。
- 多行条件为隐式 AND。

**发现**

1. **没有 OR / 嵌套**：运行时 `GameState.evaluate_conditions` 和 `StateTable._conds_ok` 也都是 AND。
2. **变量名手输**：没有变量下拉，也没有类型联动。
3. **值输入是 LineEdit**：flag 用文本 true/false，num 用文本，容易输错。
4. **条件类型与运行时能力有差异**：
   - `unlocked` 只在 `StateTable` 有效；
   - `GameState`（对话/转场）没有 `unlocked`；
   - 对话和物品共用同一个编辑器，但运行时语义不同。
5. **没有条件级校验提示**：非法操作符/值在保存前不阻止。

**结论**

- 第一版可先保持 AND 和现有格式。
- 后续统一 `ConditionEvaluator` 时再决定 OR/嵌套和 `unlocked` 的归属。
- 变量下拉可以后续加到 ConditionEditor。

---

### 2.6 `addons/narrative_editor/Core/InteractionValidator.gd`

**职责**

- 交互数据结构校验：热点图节点 ID、类型、连线、事件节点、条件格式、状态表格式。

**发现**

1. **完全不校验动作**：
   - 不检查 `states[].actions[]`；
   - 不检查动作 type/kind/op/name/value；
   - 不检查未定义变量或类型不匹配。
2. **不校验物件状态顺序/默认行**：例如没有 default 可能永远匹配不到。
3. **不校验 `requires_skill` / `unlocked_text` / `initially_hidden` 类型**。
4. **条件校验只查格式**：不查变量是否存在（那是 `StateValidator` 的职责）。
5. **没有接入 `ActionRegistry`**：动作协议没有唯一来源。

**结论**

- 第一版必须补动作校验；这是编辑体验的重要一环。
- 与 `StateValidator` 分工：InteractionValidator 管结构/动作字段，StateValidator 管变量定义/引用类型。

---

## 3. 辅助文件观察

### `StateTable.gd`

- 物件/交互图的运行时条件求值器。
- 支持 `flag/num/str/unlocked/skill/stat`。
- 缺失变量 → false。
- 与 `GameState.evaluate_condition` 实现重复，但多了 `unlocked`。
- 第一版不合并；后续可抽 `ConditionEvaluator`。

### `StateDatabase.gd`

- 变量定义、引用扫描、导入缺失变量。
- `scan_references()` 能扫描对话 `set/if` 和交互里的 `set_flag/if`。
- 不区分作用域；同名变量聚合。
- 适合作为 `variable_options()` 的数据源。

### `mainpanle.gd`

- 对话节点/选项的 `set` 效果直接走 `GameState.apply_effects()`。
- 选项条件走 `GameState.evaluate_conditions()`。
- 对话检定的结果写入变量。
- 没有状态变化监听；对话 UI 不依赖物件描述刷新。

### `dialogue_editor.gd`

- 对话 `set` 编辑已有类型/变量/操作/值 UI。
- 与物品面板重复，但数据格式一致：`[kind, name, op, value]`。
- 变量名同样手输。
- 适合后续抽成共享 `ActionEditor`。

### `tutorial_home.gd`

- 加载交互 JSON、物件观察文本、主动检定、场景过渡。
- 已支持交互文件热重载。
- 尚未监听 `GameState.state_changed`。

---

## 4. 主要重复与缺口

| 项目 | 现状 | 风险/缺口 | 第一版建议 |
|---|---|---|---|
| 条件求值 | `GameState` + `StateTable` 两套 | 语义差异（unlocked）、重复维护 | 先不合并，记录差异 |
| 动作编辑 | 物品面板 + 对话编辑器两套 | 变量手输、控件不一致 | 先做变量下拉；后续抽 ActionEditor |
| 动作协议 | `set_flag` / `set` 数组 | 无统一元数据/校验 | 新增 ActionRegistry |
| 变量读取 | 只有 StateEditor 自己用 | 其他编辑器看不到变量列表 | 新增 `variable_options()` |
| 状态变化通知 | 无 | 描述不能立即刷新 | 新增 `state_changed` |
| 动作校验 | 无 | 错误参数静默跳过 | InteractionValidator 接入 ActionRegistry |
| 状态规则 UI | 条件/文本/动作在一个块 | 顺序/默认语义不显式 | 后续加提示与排序 |
| 测试数据 | 直接读实时 JSON | 用户编辑导致测试失败 | 用 `tests/fixtures/` 隔离 |
| 作用域 | 编辑器分 global/scene；运行时扁平 | 同名变量冲突 | 后续设计运行时命名空间 |

---

## 5. 桌子和可乐案例的设计问题

当前数据：

```json
{
  "if": [["flag", "kele", "==", false]],
  "text": "一张桌子，上面有你昨天买的可乐",
  "actions": [
    {"type": "set_flag", "kind": "flag", "name": "kele", "op": "set", "value": true}
  ]
}
```

**已能运行**：点一次显示文本并把 `kele` 设为 true，下一次匹配另一条状态。

**语义问题**：

- `kele` 同时表示“可乐还在”和“玩家调查过桌子”，语义混合。
- 建议拆成：
  - `desk_inspected`：是否调查过桌子；
  - `cola_taken`：是否拿走可乐。
- 但当前教程场景只有 9 个热点，没有独立的“可乐”按钮。要做“点击可乐拿取”，需要：
  - 在 `tutorial_home.tscn` 增加一个 `HotspotCola` 按钮；或
  - 第一版仍用“点击书桌”代表拿取可乐，只保留 `cola_taken`。

**第一版建议**：

- 先做单变量 `cola_taken`，点击书桌拿取可乐，验证状态 → 动作 → 描述刷新链路。
- `desk_inspected` 和独立可乐热点放到后续版本，避免第一版同时改场景 UI。

---

## 6. 调整后的开发优先级

### P0（第一版）

1. **测试数据隔离**：`tests/fixtures/`，先让现有测试稳定。
2. **`StateDatabase.variable_options()`**：统一读取变量定义。
3. **`ActionRegistry`**：动作元数据、默认值、校验。
4. **变量下拉（StateSelector）**：物品动作编辑不再手输变量名。
5. **`GameState.state_changed` + 描述刷新**：动作执行后当前物件文本立即重算。
6. **InteractionValidator 动作校验**：非法动作在编辑期报错。

### P1（第二版）

1. 对话编辑器接入同一套变量下拉/动作校验。
2. 动作排序、启用/禁用、动作说明。
3. 删除被引用变量时的即时警告。
4. `desk_inspected` + 独立可乐热点。
5. 条件的变量/类型联动、OR 的前置调研。

### P2（后续）

1. 统一 `ConditionEvaluator`（合并 GameState / StateTable）。
2. OR / 条件嵌套。
3. 稳定变量 `id` + 显示名 `label`。
4. 运行时作用域命名空间。
5. 动作事务、执行结果、调试工具。

---

## 7. 对现有实施计划的调整

现有计划 `docs/plans/2026-12-02-state-action-system.md` 的方向基本正确，但需要调整顺序：

- 保留 Task 0（测试数据隔离）。
- 把 ActionRegistry / 动作校验提前到变量下拉之前或并行。
- 变量下拉先做物品页，对话页放 P1。
- 桌子和可乐案例先做 `cola_taken` 单变量版本；`desk_inspected` 和独立可乐热点放 P1。
- 不新建 `StateManager` / `ActionExecutor`；继续复用 `GameState.apply_effects()`。
- 条件先保持 AND；OR 放 P2。

---

## 8. 待确认

1. 第一版是否采用“点击书桌拿取可乐”的单变量版本（只做 `cola_taken`）？
2. 是否同意把 `desk_inspected` 和独立可乐热点放到 P1？
3. 是否按上述优先级更新实施计划文档后再开始写代码？
