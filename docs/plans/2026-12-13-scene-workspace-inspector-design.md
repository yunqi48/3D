# 场景工作区右侧 Inspector 重构设计

> 状态：已确认（2026-12-13）
> 范围：先做对话页，物品页/状态页随后套用同一套规范。

## 1. 背景

场景工作区有三个标签页，各自维护右侧 Inspector：

- 对话页：`addons/dialogue_graph/dialogue_editor.gd`
- 物品页：`addons/dialogue_graph/scene_interaction_panel.gd`
- 状态页：`addons/narrative_editor/SceneWorkspace/StateEditor/StateEditor.gd`

当前问题不是功能缺失，而是**功能平铺、层级不清、重复表达**：

1. 三块 Inspector 宽度、标签宽度、标题样式不统一（320 / 280 / 无固定宽度；96 / 110 / 44px 标签）。
2. 所有分区默认全展开；对话节点可能同时出现身份、等待、探索、跳转、检定、set、选项、结局、富文本、pid、立绘。
3. 选项、等待分支、探索出口、set 效果、状态、动作全部展开完整表单，长滚动且难扫描。
4. 原始 JSON 和结构化表单混排；动作示例、调试说明等低频内容长期占主视野。
5. 整体重建 Inspector，焦点/滚动位置容易丢。
6. 没有分区级校验徽章；错误要去底部/全局校验列表找。
7. 部分字段该用选择器却仍是自由输入（技能、links、entry、hotspot、场景路径等）。
8. 物品页中间卡片与右侧 Inspector 重复显示名称/描述/内容/状态。

## 2. 目标与非目标

### 目标

- 让用户先看到“当前节点是什么、有哪些信息”，再按需展开编辑。
- 普通台词节点默认只展示最常用的两块：概览与台词。
- 复杂列表（选项、等待分支、探索出口、set 效果）先显示摘要行，选中后再编辑。
- 高级/低频字段默认折叠。
- 统一三块 Inspector 的 Shell、Row、Section、Badge、间距和宽度。
- 保留现有数据格式、撤销/重做、保存和运行时行为。

### 非目标（第一阶段不做）

- 不改变对话/交互/状态 JSON 的数据结构。
- 不重写 GraphEdit、校验器或运行时。
- 不做完整的“主从详情独立面板”（先做摘要行 + 行内展开）。
- 不做 Inspector 顶部子标签（作为后续可选增强）。
- 不先改物品页/状态页（先以对话页为样板验证）。

## 3. 设计原则

1. **先看形状，再改细节**：固定摘要头先告诉用户当前节点类型、关键信息和健康状态。
2. **按节点类型显示相关分区**：线性、分支、结局、等待、探索、检定节点只显示适用的能力。
3. **渐进披露**：常用分区默认展开；低频字段、原始 JSON、调试信息收进高级分区。
4. **列表先摘要，选中再编辑**：重复项不再全部展开完整表单。
5. **统一控件与视觉 token**：所有页面使用同一套 Section/Row/SummaryRow/Badge 组件。
6. **保留编辑语义**：撤销/重做、防抖、数据校验、保存行为不变。

## 4. 信息架构

### 4.1 三层结构

#### 第一层：固定摘要头
右侧栏顶部固定，不随内容滚动：

- 节点类型/图标：台词 / 分支 / 检定 / 结局 / 等待 / 探索 / 热点 / 动作节点
- 标题：`DialogueName` 或热点名
- 一行摘要：说话人、选项数、效果数、是否有检定
- 健康徽章：错误数 / 警告数
- 快捷操作：定位到画布、跳到入口/目标、复制、删除
- 当前节点能力提示：例如“线性节点：可添加等待 / 探索 / 选项 / 检定 / 结局”

#### 第二层：分区卡片
每个分区可折叠，标题显示数量/校验徽章：

**对话页**
- 概览：Scene、DialogueName、说话人、pid、立绘、links
- 台词：content、富文本工具、预览
- 分支：等待 / 探索 / 选项（按节点类型显示适用项）
- 效果：set、节点检定、场景跳转
- 结局
- 高级：原始节点 JSON、调试信息、低频字段

**物品页（后续）**
- 基础：名称、描述、内容、运行时说明
- 解锁：requires_skill、initially_hidden、unlocked_text
- 状态：状态列表
- 动作：主动检定成功动作、状态动作
- 高级：动作 JSON、示例、原始数据

**状态页（后续）**
- 定义：变量名、作用域、类型、默认值、说明
- 引用：读取/写入位置
- 校验

#### 第三层：摘要行 + 单项编辑
- 选项：`选项 1 · 文案摘要 · → target · [条件 2] · [检定]`
- 等待分支：`分支 1 · 条件摘要 · → target`
- 探索出口：`出口 1 · 显示文字 · 条件摘要 · → target`
- set 效果：`bool cola = true` / `num mp += -1`
- 状态：`#1 · 条件摘要 · 文本预览 · 2 个动作`
- 动作：`set_flag · cola = true` / `play_dialogue · entry` / `skill_check · 侦查`

每行显示摘要、校验徽章、编辑/删除/上移/下移。点击“编辑”后在行下方展开完整表单；同一时间只展开一个同类项。

## 5. 共享组件

新增目录：`addons/narrative_editor/Shared/Inspector/`

| 组件 | 职责 |
|---|---|
| `InspectorShell.gd` | 固定头部 + 滚动 body；三块 Inspector 共用 |
| `InspectorSection.gd` | 可折叠分区：标题、数量/徽章、折叠状态、body 容器 |
| `InspectorRow.gd` | 统一表单行：110px 标签、控件、帮助文本 |
| `InspectorSummaryRow.gd` | 摘要行：类型/摘要/徽章/操作按钮，支持展开详情 |
| `InspectorBadge.gd` | 错误/警告/数量徽章 |
| `InspectorTokens.gd` | 间距、颜色、字号、标签宽度常量 |

约束：

- 组件只负责 UI 表现，不直接修改业务数据。
- 折叠状态、展开项状态属于 UI 状态，不进撤销历史。
- 对话编辑器通过 preload 使用；`dialogue_graph` 已经 preload 了 `narrative_editor/Shared/ConditionEditor.gd`，跨插件依赖可接受。

## 6. 对话页第一阶段设计

### 6.1 布局改造

`addons/narrative_editor/SceneWorkspace/DialogueEditor/DialogueEditor.tscn`：

- 右侧由 `InspectorScroll` 改为 `InspectorPane`：
  - `InspectorPane`（VBoxContainer，最小宽度 320–340）
    - `InspectorHeader`（VBoxContainer/PanelContainer，固定）
    - `InspectorScroll`（ScrollContainer，占满剩余高度）
      - `Inspector`（VBoxContainer）
- `%InspectorHeader` 在 `_ready` 中获取；头部不参与滚动。

### 6.2 节点类型判定

在 `dialogue_editor.gd` 增加只读辅助函数：

```gdscript
func _node_kind(d: Dictionary, i: int) -> String:
	if not graph.ending_of(i).is_empty(): return "ending"
	if graph.has_choices(i): return "choices"
	if d.get("explore") is Dictionary and not d["explore"].is_empty(): return "explore"
	if not _wait_branches(d).is_empty(): return "wait"
	if not graph.check_of(i).is_empty(): return "check"
	return "linear"
```

（最终函数名/实现以实际 `DialogueGraph` API 为准；已有 `has_choices`、`ending_of`、`has_check`、`explore_of` 等接口。）

节点类型决定：

- 摘要头图标/标签/能力提示
- 分支分区显示哪一类编辑器
- 结局分区是否显示“设为结局”
- 效果分区是否允许场景跳转/节点检定

### 6.3 分区与默认展开

| 分区 | 默认 | 内容 |
|---|---|---|
| 概览 | 展开 | Scene、DialogueName、说话人、pid、立绘、links |
| 台词 | 展开 | content、富文本工具、预览 |
| 分支 | 折叠 | 选项摘要列表 / 等待分支摘要 / 探索出口摘要 / “添加能力”按钮 |
| 效果 | 折叠 | set 摘要列表、节点检定、场景跳转 |
| 结局 | 折叠 | 设为结局 / 结局字段 |
| 高级 | 折叠 | 原始 JSON 查看、调试信息、低频字段 |

折叠状态按编辑器实例保存；切换节点时保留全局折叠偏好，但展开项状态按节点重置。

### 6.4 摘要行

#### 选项
- 摘要：`选项 N · 文案前 24 字 · → target · [条件 x] · [检定]`
- 操作：编辑、删除、上移、下移（如果数据允许重排）
- 展开详情：文案、目标、条件、场景跳转、点选后 set、选项检定、删除
- 复用现有 `_build_condition_editor`、`_build_transition_picker`、`_build_set_editor`、`_build_check_editor`

#### 等待分支
- 摘要：`分支 N · 条件摘要 · → target`
- 展开详情：条件编辑器、后续对话行、删除
- 复用现有 `_wait_branch_links_row`

#### 探索出口
- 摘要：`出口 N · 显示文字 · 条件摘要 · → target`
- 展开详情：ID、显示文字、条件、后续对话、删除
- 复用现有 explore 编辑器逻辑

#### set 效果
- 摘要：`bool cola = true` / `num mp += -1` / `check 侦查`（按类型格式化）
- 展开详情：类型、变量、操作、值、删除
- 复用现有 `_build_set_row`

### 6.5 效果分区

- set 列表使用摘要行。
- 节点检定：保留启用开关、技能/难度/奖励/惩罚/成功/失败；技能用下拉，目标后续可换 picker。
- 场景跳转：保留下拉；失败时继续 links 的提示缩短为一行/tooltip。
- 根据节点类型隐藏不适用的子块（例如分支节点不显示节点级场景跳转）。

### 6.6 结局分区

- 线性节点：`＋ 设为结局`
- 结局节点：id/title/subtitle/next_scene + 移除
- 分支节点：显示“分支节点不能设为结局”的简短提示

### 6.7 高级分区

- 默认折叠。
- 提供“查看原始 JSON”按钮/弹窗（只读），避免把原始 JSON TextEdit 常驻。
- 低频字段如立绘可留在概览；如果后续觉得干扰，可移入高级。
- 长说明/动作示例移到 tooltip 或高级，不常驻主视野。

### 6.8 校验徽章

- 在 `_build_inspector` 时调用 `DialogueValidator.validate(graph)`，按当前 `node_index` 过滤。
- 摘要头显示 total errors/warnings。
- 分区标题显示该分区相关问题的数量。
- 摘要行可显示行级徽章（例如选项目标不存在）。
- 点击徽章滚动/定位到对应控件或展开对应行。
- 校验失败不阻止编辑；只提示。

### 6.9 状态保持

第一阶段保留整体重建，但保存并恢复：

- 分区的折叠状态（编辑器级）
- 当前展开的选项/等待/探索/set 项索引（节点级）
- 滚动位置

文本输入继续使用现有防抖；不在每次按键时重建。焦点保持作为后续优化，第一阶段只保证不打断文本输入和折叠状态。

## 7. 物品页与状态页（后续阶段）

### 物品页

- 同样使用 Shell/Section/SummaryRow。
- 物件模式分区：基础 / 解锁 / 状态 / 动作 / 高级。
- 状态与动作改为摘要行 + 单项展开。
- 中间卡片与右侧 Inspector 去重：卡片只保留标题/状态摘要，详细编辑放右侧。
- 底部状态表保留，但可折叠/独立面板；不塞进右侧 Inspector。

### 状态页

- 分区：定义 / 引用 / 校验。
- 左侧变量列表增加搜索/过滤。
- 引用列表按“读取/写入”分组，点击定位。
- 删除变量放到危险区/底部。

## 8. 测试策略

### 共享组件

- Section 折叠/展开、徽章显示、SummaryRow 展开/收起。
- 组件不修改业务数据。

### 对话页

- 节点类型判定：线性/分支/结局/等待/探索/检定。
- 默认展开分区正确；高级默认折叠。
- 选项/等待/探索/set 摘要行：
  - 摘要文本正确；
  - 展开/收起；
  - 编辑后数据正确、撤销/重做正确；
  - 删除/新增/重排后索引正确。
- 校验徽章：错误/警告数量与 `DialogueValidator` 一致。
- 现有测试回归：`test_dialogue_editor_tab`、`test_graph_model`、`test_dialogue_lifecycle`、`test_scene_workspace`、`test_editor_router`。
- headless 场景实例化：`DialogueEditor.tscn` 能加载、`_ready` 不报错。

### 手动验收

- 1920×1080 下右侧栏宽度可读。
- 普通台词节点不再出现整墙表单。
- 分支节点能快速扫选项摘要并编辑单项。
- 高级字段默认不干扰主流程。

## 9. 风险与处理

| 风险 | 处理 |
|---|---|
| `dialogue_editor.gd` 体积大，重构易破坏撤销/数据 | 保持 `_begin_edit`/`_commit_edit` 语义；分区只包 UI，不改数据写入路径 |
| 场景 tscn 结构调整影响实例化/测试 | 先改 `DialogueEditor.tscn` 并用 headless 实例化测试 |
| 整体重建导致焦点/滚动丢失 | 第一阶段恢复折叠/展开/滚动；文本输入用现有防抖；焦点保持后续优化 |
| 校验器每次重建调用有开销 | 图规模小；必要时按 graph version 缓存校验结果 |
| 摘要行展开索引在删除/重排后错位 | 使用稳定 UI key（节点 index + 项 index + generation）或删除后重置展开项 |
| 跨插件依赖 | 复用已存在的 `narrative_editor/Shared` 依赖模式；组件不反向依赖 dialogue_graph |
| headless 无法验证视觉层级 | 组件逻辑用测试；视觉用编辑器手动验收 |

## 10. 分阶段落地

1. **P1 共享组件 + 对话页样板**
   - 新增 Shell/Section/Row/SummaryRow/Badge/tokens。
   - 改造 `DialogueEditor.tscn` 为固定头部 + 滚动 body。
   - 对话页分区化；选项/等待/探索/set 摘要行；高级折叠；校验徽章。
2. **P2 物品页**
   - 套用 Shell/Section；状态/动作摘要行；卡片去重；状态表折叠。
3. **P3 状态页**
   - 定义/引用/校验分区；列表搜索；引用分组。
4. **P4 增强**
   - links/entry/hotspot/技能 picker；
   - 可选 Inspector 子标签；
   - 完整主从详情面板；
   - 焦点保持与键盘导航。

## 11. 验收标准

- 普通台词节点默认只看到“概览 / 台词”两个展开分区，其余折叠。
- 分支节点以选项摘要列表呈现，一次只展开一个选项详情。
- 等待/探索/set 使用摘要行，不再全部展开。
- 高级/原始 JSON 默认折叠。
- 分区/摘要头有错误/警告徽章。
- 现有数据保存后字节级语义不变（只改 UI 呈现，不改字段）。
- 所有 headless 测试通过。
- 手动验收通过后，再进入物品页和状态页。
