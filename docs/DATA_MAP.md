# 剧情 / 状态数据地图

> 更新：2026-12-02
> 适用范围：`Text/` 下的数据文件、剧情编辑器、运行时读取关系。
> 目的：开发「状态修改系统」前，先明确每份 JSON 的职责、归属和读写者。
>
> 面向作者、按“怎么写 JSON / 去哪个页面改”组织的完整指南见
> [`JSON_AUTHORING_GUIDE.md`](JSON_AUTHORING_GUIDE.md)。

## 1. 总览

```
Text/
  Scenes.json                      场景总索引（场景管理器编辑，运行时 SceneDirector 读取）
  tutorial_home_interactions.json  accidental_home 的物件/交互数据（物品页编辑，tutorial_home 读取）
  GlobalStates.json                全局变量定义（空）
  States/
	Bunker.json                    Bunker 场景变量定义（归档，不参与当前场景流）
	Accidental.json                Accidental 场景变量定义（空）
	accidental_home.json           accidental_home 场景变量定义（当前只有 cola_taken）
  Text.json                        Bunker 主线对话（63 条，归档，不参与当前场景流）
  Accidental home.json             教程室内对话（6 条）
  Accidental discharge of firearms.json  出门后剧情对话（3 条）
  DialogueTemplate.json            对话模板示例（当前未被运行时引用）
  DialogueChecksDemo.json          检定演示（仅测试引用）
  Characters.json                  角色表（姓名/颜色/立绘/角色卡）
  CoCData.json                     CoC 7e 技能与职业数据（97 技能、28 职业）
  Backups/                         迁移备份（不参与运行）
```

主场景 `Scene/main.tscn` 始终由场景流驱动：运行主场景会走
`SceneDirector → Scenes.json → __start__ → accidental_home → Accidental → __end__`。
没有 `use_scene_flow` 开关，也没有 Bunker 回退入口；场景流配置错误时 `Main.gd` 直接报错。

`Bunker` 不在当前场景流里：`Text/Text.json` 与 `Text/States/Bunker.json` 保留为**归档数据**，
运行时不再读取。编辑器插件里的默认 `Text.json`（`SceneDatabase.DEFAULT_DIALOGUE`、
`dialogue_editor.gd`）只影响“新建场景”的默认值，不影响启动。

### 五阶段技术债清理后的边界

- **数据**：`res://Text/*` 是作者默认数据；`Text/States/*` 只定义变量；交互文件承载热点、交互图与 `state_tables`。
- **校验**：`InteractionValidator` 覆盖 `states[].actions`、`skill_graphs`、模式冲突与未知 `transition_id`；工作区「校验全部」汇总结果。
- **存档**：运行时资源写入 `user://character_state.json`（版本化覆盖层）；编辑器保存仍写 `res://Text/Characters.json`。
- **启动**：`Scene/main.tscn` → `SceneDirector` → `Text/Scenes.json` 是唯一入口，配置错误直接报错。
- **测试**：`tests/run_tests.gd` 分「机制 / 数据契约 / 真实流程」；真实场景切换由 `tests/test_scene_switch_real.gd` 覆盖。

## 2. `Text/Scenes.json` — 场景总索引

**编辑**：剧情编辑器 → 场景管理器（`SceneDatabase` / `SceneEditor`）
**读取**：`Sctipt/SceneDirector.gd`、`Sctipt/Main.gd`、`Sctipt/Transition/TransitionController.gd`
**格式**：`start` / `end` / `scenes[]` / `transitions[]`

当前场景：

| scene_id | dialogue | interactions | states |
|---|---|---|---|
| `Accidental` | `res://Text/Accidental discharge of firearms.json` | 空 | `res://Text/States/Accidental.json` |
| `accidental_home` | `res://Text/Accidental home.json` | `res://Text/tutorial_home_interactions.json` | `res://Text/States/accidental_home.json` |

`Bunker` 已从场景索引移除；`Text/Text.json` 与 `Text/States/Bunker.json` 保留为**归档数据**，
不在 `Scenes.json`，运行时不再读取。

当前转场：

```
__start__ → accidental_home → Accidental → __end__
```

约定：

- `scene_id` 是稳定 ID，不依赖数组下标。
- `entry_dialogue_id` 是对话节点里的 `DialogueName`。
- `files.dialogue / files.interactions / files.states` 决定这个场景的数据来源。
- 场景级转场 `transitions[].if` 使用统一条件格式。
- 场景管理器的转场 Inspector 可直接编辑 `transition_id` / `target_type` /
  `target_scene_path` / `entry_dialogue_id` / `transition_text`；目标章节从场景列表
  下拉选择，已被其它转场占用的目标会自动过滤。
- 转场可选字段（旧数据兼容，缺省时运行时按回退值处理）：

| 字段 | 缺省 | 说明 |
|---|---|---|
| `transition_id` | `from + "->" + to` | 全局唯一 ID，供对话节点/选项引用 |
| `target_type` | `chapter` | `chapter` 加载剧情；`scene` 切 Godot 场景；`both` 写 pending 后切场景 |
| `target_scene_path` | 空 | `scene` / `both` 必填，且必须是存在的 Godot 场景 |
| `entry_dialogue_id` | 目标场景的入口 | 覆盖目标场景入口对话 |
| `transition_text` | 空 | 过渡表现层文案（场景层使用） |

示例（`accidental_home → Accidental`）：

```json
{
  "transition_id": "leave_home",
  "from": "accidental_home",
  "to": "Accidental",
  "label": "",
  "target_type": "chapter",
  "target_scene_path": "",
  "entry_dialogue_id": "",
  "transition_text": "你抓起钥匙，推开门。闷热的夜风扑面而来，远处传来一声闷雷。",
  "if": []
}
```

## 3. `Text/tutorial_home_interactions.json` — 物件/交互数据

**编辑**：剧情编辑器 →「物品」标签页（`addons/dialogue_graph/scene_interaction_panel.gd`）
**读取**：
- `Dode/tutorial_home.gd`（加载交互数据、应用物件文本）
- `Sctipt/SceneInteraction/InteractionRunner.gd`（执行热点状态与动作）
- `addons/narrative_editor/Core/InteractionValidator.gd`（结构校验）
- `StateDatabase.scan_references()`（扫描变量引用）

顶层字段：

| 字段 | 用途 |
|---|---|
| `version` | 数据版本 |
| `hotspots` | 热点（物件）定义 |
| `functions` | 交互图函数（当前只有 `describe`） |
| `state_tables` | 交互图节点用的状态表（条件 → 文本） |
| `meta` | 室内对话路径、目标、提示、检定奖励等（`story_path` / `door_transition_text` 为兼容字段，运行时以 `Scenes.json` 的 `leave_home` 为准） |

`hotspots` 当前 9 个：`window / coat / shoe / sofa / table / desk / drawer / machine / door`。
每个热点包含：

```json
{
  "label": "书桌",
  "mode": "object",
  "description": "悬停/观察描述",
  "content": "点击后的通用内容文本（先显示）",
  "initially_hidden": false,
  "unlocked_text": "解锁后按钮文字",
  "states": [
	{
	  "if": [["bool", "home_investigated_spot", "==", false]],
	  "text": "一张桌子",
	  "actions": [
		{"type": "set_flag", "kind": "bool", "name": "home_investigated_spot", "op": "set", "value": true}
	  ]
	}
  ]
}
```

### 物件模式（`mode: "object"`）

运行时点击顺序：

1. 先显示 `content`（通用点击文本；为空则用 `description`）；
2. 再显示命中的状态 `text`（为空或与 `content` 相同则不重复）；
3. 没有状态匹配时只显示 `content` / `description`；
4. 文本显示后执行该状态里的 `actions`。

> 真实游戏里，`content` 与状态文本之间、状态文本与动作之间各有约 1 秒停顿
> （`InteractionRunner.OBJECT_TEXT_HOLD`），避免两段文字同时出现或被动作瞬间覆盖。
> headless 测试里 runner 不在场景树中，会同步执行，便于断言。

支持的物件动作：

| 动作 | 字段 | 说明 |
|---|---|---|
| `set_flag` | `kind` / `name` / `op` / `value` | 修改 `GameState.vars` |
| `show_text` | `text` | 在物件文本之后追加一段旁白 |
| `unlock_hotspot` | `hotspot` | 显示/解锁热点 |
| `play_dialogue` | `entry` | 播放对话，等待对话结束 |
| `skill_check` | `skill` / `difficulty` / `success` / `failure` | 掷检定，按结果执行分支动作 |
| `change_transition` | `transition_id` | 交给 `TransitionController` 执行转场（门使用 `leave_home`） |
| `leave_scene` | — | 旧接口，仍兼容；新数据请用 `change_transition` |

`set_flag` 的 `kind`：

- `bool`：`op` 支持 `set` / `toggle`
- `num`：`op` 支持 `set` / `add`
- `str`：`op` 支持 `set`

> 旧数据里的 `"kind": "flag"` 仍按 `bool` 兼容；编辑器保存新动作时会写成 `bool`。

热点的技能结果由 `skill_graphs` 驱动；旧的 `requires_skill` / `skill_success_actions` 字段已移除，
点击热点本身**不会**触发检定。

### 交互图模式（`mode: "graph"`）

热点走 `graph.nodes / graph.edges`，执行流走 `exec` 引脚，数据引脚按拉取求值。
图节点可用 `show_text`、`get_state_text`、`branch`、`skill_check`、`play_dialogue`、`set_flag`、`unlock_hotspot`、`change_transition`、`leave_scene`、`end`、`function_call`、`literal`。

`change_transition` 节点/动作只填 `transition_id`，目标场景、入口、过渡文字都在
`Text/Scenes.json` 的转场里配置。

### 当前数据注意点

- 真实数据统一由物件状态驱动点击流程；`mode: "object"` 的热点不再携带 `graph`，
  交互文件顶层也不再携带 `state_tables` / `functions`。
- `coat` 的物件状态设置 `home_key`，`machine` 的物件状态设置 `message`。
- `desk` 点击只显示状态文本，**不会自动检定**；检定结果由 `skill_graphs` 驱动。
- 状态动作在编辑器的「物品」页里已经提供结构化控件（类型/变量/操作/值），不需要手写 JSON。
- `initially_hidden` / `unlocked_text` 只有配合 `unlock_hotspot` 动作时才有效。

## 4. `Text/States/*.json` — 状态变量定义

**编辑**：剧情编辑器 →「状态」标签页（`StateDatabase` / `StateEditor`）
**读取**：`GameState.apply_state_defaults()`（进入场景时补齐默认值）、`StateValidator`、`StateDatabase.scan_references()`

格式：

```json
{
  "version": 1,
  "scene_id": "accidental_home",
  "variables": [
	{"name": "home_investigated_spot", "type": "bool", "default": false, "description": ""}
  ]
}
```

变量类型：`bool` / `num` / `str`。旧数据里的 `flag` 仍兼容，编辑器和 `variable_options()` 会统一显示为 `bool`。

当前变量：

| 文件 | 变量 |
|---|---|
| `Text/States/accidental_home.json` | `cola`、`home_key`、`gun`、`message`、`home_investigated_spot`、`home_investigated_listen`（均为 bool，默认 false） |
| `Text/States/Bunker.json` | `accepted_chip`、`found_hound_tracks`、`has_chip`、`heard_second_breath`、`saw_linlan_wound`、`trust` |
| `Text/States/Accidental.json` | 空 |
| `Text/GlobalStates.json` | 空 |

运行时初始化规则：

- 进入场景时读取 `GlobalStates.json` + `Text/States/<scene_id>.json`；
- 只补齐 `GameState.vars` 里还不存在的变量，不覆盖已有运行值；
- 因此重复进入场景不会重置剧情进度。

### state_tables 归属

- `Text/States/*.json` 只拥有**变量定义**。
- 交互文件里的 `state_tables` 是**交互图节点的展示表**，不迁移到 `Text/States/`。
- 当前真实数据没有 `state_tables`；编辑器仍保留该能力，供图模式热点使用。

## 5. 对话 JSON

对话文件都是数组，每条包含 `Scene`、`DialogueName`、`content`、`links`、`choices`、`set`、`if`、`check`、`wait`、`explore`、`transition`、`ending` 等字段。

| 文件 | 条数 | 用途 | 读取者 |
|---|---|---|---|
| `Text/Text.json` | 63 | Bunker 主线（归档，不在当前场景流） | 无运行时读取；仅作编辑器“新建场景”默认值 |
| `Text/Accidental home.json` | 6 | 教程室内对话 | `tutorial_home.gd` 的 `home_dialogue_path` |
| `Text/Accidental discharge of firearms.json` | 3 | 出门后剧情 | `Scenes.json` 的 `Accidental` 场景（门转场 `leave_home` 经 `TransitionController` 进入） |
| `Text/DialogueTemplate.json` | 5 | 模板示例 | 当前未被运行时引用 |
| `Text/DialogueChecksDemo.json` | 7 | 检定演示 | 仅 `tests/test_coc_dialogue.gd` |

对话里的 `set` 效果和交互动作使用同一套 `GameState.apply_effects()`：

```json
"set": [
  ["bool", "has_chip", "set", true],
  ["num", "trust", "add", 1]
]
```

### 等待外部状态后继续（`wait`）

对话节点可以带一个可选的 `wait`，支持多个「条件 → 后续对话」分支：

```json
{
  "DialogueName": "Home.wait",
  "content": "",
  "links": "Home.fallback",
  "wait": {
	"branches": [
	  {"if": [["bool", "drawer_opened", "==", true]], "links": "Home.drawer"},
	  {"if": [["bool", "coat_opened", "==", true]], "links": "Home.coat"}
	]
  }
}
```

运行时行为：

- 显示完本节点文本后从上到下匹配 `wait.branches`；
- 任一分支条件已满足：不会暂停，直接进入该分支的 `links`（并发出 `dialogue_wait_ready` / `dialogue_resumed`）；
- 都不满足：对话暂停，发出 `dialogue_paused`，`tutorial_home` 解锁场景操作；
- 等待期间 `GameState.state_changed` 触发时重新从上到下匹配，**任一条件满足就自动进入该分支的 `links`**，不需要按空格；
- 分支的 `links` 留空时回退到节点的 `links`。

旧数据（单条件）仍然可用，会被当作一个分支：

```json
{"wait": {"if": [["bool", "cola_taken", "==", true]]}}
```

此时恢复目标为节点自身的 `links`（也兼容 `wait.links`）。

编辑器入口：对话编辑器节点属性里的「— 等待状态（可多分支）—」→「＋ 添加等待分支」。
每个分支单独编辑条件与「后续对话」目标；建议给每个可点击物件各加一个分支。

### 自动探索（`explore`）

与 `wait` 互斥，用于“暂停主线 → 房间自由交互 → 条件满足立即播放对应对话 → 播完继续探索”。
没有“结束探索”按钮。

```json
{
  "DialogueName": "accidental_home.007",
  "content": "",
  "explore": {
	"prompt": "自由调查房间。找到线索后会立即继续剧情。",
	"exits": [
	  {"id": "cola", "label": "喝掉可乐", "if": [["bool", "cola", "==", true]], "links": "accidental_home.008"},
	  {"id": "gun", "label": "查看手枪", "if": [["bool", "gun", "==", true]], "links": "accidental_home.010"},
	  {"id": "message", "label": "听留言", "if": [["bool", "message", "==", true]], "links": "accidental_home.011"}
	]
  }
}
```

运行时行为：

- 对话到达 `explore` 节点后，`mainpanle` 结束当前主线会话（原因 `exploration`），发出
  `exploration_requested(context)`；房间保持自由交互。
- 房间创建 `RoomExplorationSession`；它在 `GameState.state_changed`、`check_resolved`、
  `sheet_changed`、房间解锁和锁定解除时重新计算当前满足的出口。
- 出口条件从 `false` 变 `true` → 立即发出 `exit_triggered`，房间播放该出口的 `links` 对话：
  - 每个出口在一次探索中只播放一次；
  - 多个出口同时满足时按定义顺序逐个播放；
  - 进入探索时已经满足的带条件出口作为基线，不重复播放；
  - 没有条件的出口 = 进入探索时立即触发。
- 出口对话自然结束后 session 回到 `EXPLORING`，继续等待其它出口；结局/转场则结束 session。
- 独立对话使用同一个 `DialoguePanel`；session 在 `DIALOGUE` 状态保持进度，自然结束后回到
  `EXPLORING`。不同 JSON 文件的独立对话也支持，触发出口时会重新加载源对话文件。
- 场景/章节切换成功、房间销毁 → `force_end`，不产生探索出口。
- `default_link` 是可选的旧“主动结算”兜底，自动探索不依赖它。

编辑器入口：对话节点属性 →「— 自动探索（条件触发对话）—」；可编辑提示、可选兜底剧情、
出口条件/显示文字/后续对话。每个出口在节点上有一个可拖线的输出口；兜底出口只显示不可拖线。
支持把现有 `wait` 分支一键转换为探索出口。

### 场景跳转（`transition`）

对话节点和选项可以带一个可选的 `transition`，值是 `Text/Scenes.json` 的 `transition_id`
（旧转场没有 ID 时用 `from->to` 回退）：

```json
{
  "DialogueName": "accidental_home.006",
  "content": "我记得我放在桌子上了",
  "transition": "leave_home"
}
```

```json
{"text": "推门离开", "transition": "leave_home"}
```

运行时行为：

- 节点：文本播放完、被动检定/等待条件处理完之后触发跳转；成功后不再显示选项、不再走 `links`；
  失败（未知转场、条件不满足、目标缺失等）由 `push_warning` 记录，并继续原 `links` 推进，避免软锁。
- 选项：先执行选项 `set`，再尝试跳转；成功后不再走选项 `links`；失败时继续 `check` / `links`。
- `target_type = chapter`：`TransitionController` 解析目标场景的 `files.dialogue` +
  `entry_dialogue_id`（转场可覆盖入口），让当前对话面板直接加载并开始。
- `target_type = scene`：只调用 `change_scene_to_file(target_scene_path)`，不加载对话。
- `target_type = both`：先把 `scene_id + entry_dialogue_id` 写入
  `NarrativeSceneDirector.pending_*`，再切换 Godot 场景；新场景 `_ready()` 用
  `consume_pending()` 取走入口。
- 结局节点可以在 `ending` 里写 `transition`：结局横幅出现后自动进入目标章节；
  失败时保留结局横幅并 `push_warning`。

编辑器入口：对话编辑器节点/选项属性里的「— 场景跳转 —」下拉。第一版只能选择
`Scenes.json` 里已有的转场，新建/修改转场仍在场景管理器。

## 6. 角色 / 规则数据

| 文件 | 内容 | 读取者 |
|---|---|---|
| `Text/Characters.json` | 角色表（姓名、颜色、立绘、角色卡） | `CharacterDB`、角色编辑器 |
| `Text/CoCData.json` | 97 个技能、28 个职业、技能基础值 | `CoCData`、角色创建、对话编辑器、物品编辑器技能下拉 |

### 运行时持久化

- `res://Text/Characters.json` 是**作者默认数据**，运行时只读。
- 运行时资源改动（HP / MP / SAN / LUCK / 自定义资源）写入 `user://character_state.json`，
  由 `CharacterDB.save_runtime()` 负责；文件只包含当前玩家角色。
- 覆盖文件带 `version` 字段（当前 `1`）。版本不支持或 JSON 损坏时忽略覆盖层，
  回退到 `res://Text/Characters.json` 的默认值，并输出 warning。
- 写入失败（例如目录不存在）只 `push_warning`，不阻塞玩法。
- 编辑器保存仍调用 `CharacterDB.save_active()` 写回 `res://Text/Characters.json`；
  `Engine.is_editor_hint()` 下不会读取运行时覆盖层，避免编辑器显示游玩数据。

## 7. 备份

| 文件 | 状态 |
|---|---|
| `Text/Backups/` | 迁移备份，不参与运行，已加入 `.gitignore` |

## 8. 数据关系图

```
Scenes.json
├─ Accidental
│   ├─ dialogue → Text/Accidental discharge of firearms.json
│   └─ states   → Text/States/Accidental.json
└─ accidental_home
	├─ dialogue     → Text/Accidental home.json
	├─ interactions → Text/tutorial_home_interactions.json
	│                  └─ meta.home_dialogue_path → Text/Accidental home.json
	│                  └─ meta.story_path        → Text/Accidental discharge of firearms.json
	└─ states       → Text/States/accidental_home.json
```

运行时：

```
main.tscn（场景流唯一入口）
  → SceneDirector 读 Scenes.json
  → accidental_home：change_scene_to_file(tutorial_home.tscn)
  → tutorial_home 读取 interactions + states + dialogue
  → InteractionRunner 执行点击热点、状态匹配、动作
  → GameState.vars 保存运行值
```

## 9. 编辑入口对照

| 想改的东西 | 编辑位置 | 写入文件 |
|---|---|---|
| 场景、转场、场景关联文件 | 场景管理器 | `Text/Scenes.json` |
| 物件文本、状态、动作、技能检定 | 「物品」页 | `Text/tutorial_home_interactions.json` |
| 变量定义、默认值 | 「状态」页 | `Text/States/*.json` / `GlobalStates.json` |
| 对话台词、选项、检定 | 「对话」页 | 对应对话 JSON |
| 角色姓名/颜色/技能 | 角色编辑器 / `CoCData` | `Characters.json` / `CoCData.json` |

## 10. 状态修改系统相关入口

开发状态修改系统时，主要动这些地方：

### 数据层

- 变量定义：`Text/States/*.json`、`Text/GlobalStates.json`
- 交互动作：`tutorial_home_interactions.json` 里的 `states[].actions[]`
- 对话效果：对话 JSON 里的 `set[]`
- 统一效果格式：

```json
["bool", "kele", "set", true]
["num", "trust", "add", 1]
["str", "note", "set", "hello"]
["bool", "kele", "toggle"]
```

### 运行时

- `Sctipt/GameState.gd`
  - `apply_effects(effects)`：统一执行状态修改
  - `apply_state_defaults(scene_id, states_path)`：进入场景时补齐默认值
  - `_set_var(name, value)`：写入并触发 Debug 日志
  - `state_changed(var_name, old_value, new_value)`：任一变量变化时发出；第一版没有自动订阅，作为后续显式刷新接口
- `Sctipt/SceneInteraction/InteractionRunner.gd`
  - 物件模式 `_run_next_action()`：执行 `set_flag` 等动作
  - 图模式 `_apply_effects()`：执行节点级 `set_flag`
  - `change_transition` 动作/节点：发出 `change_transition(transition_id)` 并结束，由场景脚本转交 `TransitionController`
  - `resume_dialogue()`：自然结束后续接（图模式走 `exec`，物件模式 `_object_index += 1`）
  - `cancel()`：结局/转场/新对话中断时由桥接层调用，与自然结束共用幂等的 `_finish()`
- `Sctipt/Transition/TransitionController.gd`（autoload）
  - `reload(path)`：读取 `Text/Scenes.json`，建立 `scenes` / `transitions` 索引
  - `request(transition_id, panel)`：查转场 → 检查 `if` → 按 `target_type` 分发：
	`chapter` 先校验/加载目标对话，再终止旧会话，最后启动新对话；
	`scene` / `both` 在 `change_scene_to_file` 之前终止旧会话。
	校验/加载失败时不终止当前对话
  - `scene_changer`：可替换的场景切换实现（测试注入；为空走 `change_scene_to_file`）
  - 失败原因：`unknown_transition` / `condition_failed` / `unsupported_target_type` /
	`target_scene_missing` / `target_dialogue_missing` / `missing_target_scene` /
	`target_scene_file_missing` / `no_dialogue_panel` / `load_failed` / `scene_change_failed` / `busy`
  - 信号：`transition_started` / `transition_finished` / `transition_failed`
- `Sctipt/NPCInteract.gd`
  - `transition_id` 非空时 `interact()` 直接执行转场；否则仍按 `first_entry` / `repeat_entry` 播对话
- `Sctipt/Transition/TransitionTrigger.gd`（Area3D）
  - `body_entered` 或手动 `trigger()` 时执行 `transition_id`；`one_shot`、对话中忽略
- `Dode/mainpanle.gd`
  - 统一会话生命周期：每次 `start_dialogue()` 分配递增的 `session_id`，先发
	`dialogue_session_started(session_id, entry)`，再显示第一条台词；
	结束统一发 `dialogue_terminated(session_id, reason)`，`reason` 为
	`natural` / `ending` / `transition` / `interrupted`；启动失败发
	`dialogue_start_failed(entry)`。旧的 `dialogue_finished` / `dialogue_ended` 保留。
  - `start_dialogue()` 先校验入口，校验通过后才中断旧会话；结局通过
	`_end_session(..., keep_display=true)` 终止会话但保留结局横幅。
  - 对话节点/选项的 `set` 效果也走 `GameState.apply_effects()`
  - 节点带 `wait` 分支且条件都不满足时：暂停对话，发出 `dialogue_paused`；
	监听 `GameState.state_changed`，任一分支条件满足后发出 `dialogue_wait_ready`，
	并立即发出 `dialogue_resumed` 自动前往该分支的 `links`（分支留空则回退节点 `links`）
  - 节点/选项带 `transition` 时调用 `TransitionController.request()`；
	成功后不再走 `links`，失败则继续原推进逻辑并 `push_warning`
  - 结局 `ending.transition`：结局横幅出现后调用 controller，成功后隐藏横幅并进入下一章节
  - 节点带 `explore` 时：发出 `exploration_requested(context)`，以
	`dialogue_terminated(session_id, "exploration")` 结束源会话；房间保持自由交互。
	`start_exploration_outcome(context, link)` 仍保留给旧的主动结算 API。
  - 新增 `dialogue_finished_session(session_id, entry)`，旧 `dialogue_finished` 保留。
- `Sctipt/RoomExploration/RoomExplorationSession.gd`（新增）
  - 状态：`EXPLORING / DIALOGUE / RESOLVING / ENDED`。
  - 监听 `state_changed` / `check_resolved` / `sheet_changed` / 房间解锁变化，
	重算当前满足出口；条件从 `false` 变 `true` 时立即发出 `exit_triggered`。
  - 一次性消费出口；进入时已满足的带条件出口作为基线；无条件出口进入即触发。
  - 出口对话自然结束后回到 `EXPLORING`；结局/转场 `force_end`；`trigger_failed` 可回落。
  - 旧的 `request_end()` / `choose_exit()` 仍保留，但常规玩法不再提供“结束探索”UI。
- `Dode/tutorial_home.gd`
  - 点击物件时先显示 `content`（通用内容），再显示命中的状态文本；
	状态动作修改变量后，下一次点击才显示新的状态文本
	（例如抽屉第一次先显示“你拉开抽屉…”，再显示发现手枪；第二次显示枪已拿走）
  - 对话回调按 `session_id` 绑定：`dialogue_session_started` 到达时绑定，
	`dialogue_terminated` 只在 id 匹配时处理；自然结束调用 `runner.resume_dialogue()`，
	结局/转场/中断/启动失败调用 `runner.cancel()`，避免旧 Runner 被新章节对话误恢复
  - `_play_dialogue()` 先校验入口，再替换对话数据/中断旧会话；空文本节点同步结束时，
	回调已通过 `dialogue_session_started` 提前绑定
  - 监听对话面板的 `dialogue_paused` / `dialogue_resumed`：等待状态时解锁场景操作，
	恢复后重新锁定
  - 房间探索：`exploration_requested` → 创建 `RoomExplorationSession` + UI；
	锁状态改为 `_lock_sources` 集合（dialogue/runner/check/transition/skill_text），
	避免多个回调互相覆盖
  - `_play_dialogue(entry, after, cancel, dialogue_path)` 支持独立对话加载不同 JSON；
	探索结束时重新加载源文件
  - 门的 `change_transition`：`_run_transition()` 负责淡出/过渡文字，然后调用
	`TransitionController.request()` 加载目标章节并淡入；成功后销毁探索会话，
	失败则恢复房间/探索 UI 并保留会话

### 编辑器

- 物品页：`addons/dialogue_graph/scene_interaction_panel.gd`
  - `_build_set_flag_editors()` / `_build_set_flag_editor()`：结构化状态修改动作
  - 字段：类型（bool/num/str）、变量、操作（set/add/toggle）、值
  - 变量**只能从状态表选择**：使用带搜索的 `StateSelector` 下拉，不再提供自由输入的变量名
  - `set_state_variables()`：由工作区注入状态页的变量列表
  - `_build_change_transition_editors()` / `_build_change_transition_editor()`：场景切换动作的转场下拉
  - `_build_skill_check_editor()`：技能/难度下拉；`success` / `failure` 现在是结构化动作列表，
	可追加 `set_flag` / `play_dialogue` / `unlock_hotspot` / `change_transition` /
	`leave_scene` / 嵌套 `skill_check`，不需要手写分支 JSON
  - 交互图 `change_transition` 节点：Inspector 里选择转场，不用手写 `transition_id`
- 对话编辑器：`addons/dialogue_graph/dialogue_editor.gd`
  - 「等待状态（可多分支）」：条件满足自动续接。
  - 「自动探索（条件触发对话）」：prompt/可选兜底 default_link/exits；出口可拖线；
	`wait` 可一键转换为探索出口；不再要求 default_link。
  - `graph_model.gd` / `dialogue_node.gd` 支持 explore 出口输出口与连线读写。
  - `validator.gd` 校验 explore 结构、出口链接/条件、`wait+explore` 互斥。
- 状态页：`addons/narrative_editor/SceneWorkspace/StateEditor/StateEditor.gd`
  - 变量定义、默认值、作用域、引用扫描；`variable_options()` 供其他编辑器读取
  - 类型下拉使用 `bool / num / str`；旧 `flag` 自动按 `bool` 显示
- 动作元数据：`addons/narrative_editor/Core/ActionRegistry.gd`
  - `set_flag` 的类型/操作/默认值与参数校验
  - `change_transition` 校验 `transition_id` 非空
- 变量下拉：`addons/narrative_editor/Shared/StateSelector.gd`
  - 物品/对话编辑器共用；带搜索框，只列状态表里的变量
  - 旧数据的 `flag` 归一显示为 `bool`
- 校验：`addons/narrative_editor/Core/InteractionValidator.gd`
  - 现在会校验 `states[].actions[]`，复用 `ActionRegistry`
- 条件编辑器：`addons/narrative_editor/Shared/ConditionEditor.gd`
  - 支持 `bool / num / str / unlocked / skill / stat`
  - 注入变量列表后，`bool / num / str` 的变量名也改为状态表下拉；`skill / stat / unlocked` 仍手输
  - 场景管理器的转场条件会读取当前场景 `files.states` + 全局状态，把变量注入条件编辑器
- 工作区：`SceneWorkspace._sync_interaction_state_variables()` 会把状态页变量同时注入
  物品编辑器和对话编辑器

### 验证方式

- 运行时按 `F3`：Debug 打印全部剧情变量
- `Debug.log_change()`：变量变化时自动打印到 Output
- **运行时叙事诊断日志**：`Debug.narrative(category, message, data)` 同时打印到
  Output 并追加到 `user://narrative_debug.log`。游戏启动时 Output 会打印该文件的
  绝对路径；每次运行覆盖写入，`F5` 切换开关。记录类别：
  - `dialogue`：节点显示、会话开始/结束、选项、检定、结局、跳转失败
  - `wait`：等待分支定义、进入节点/状态变化时的逐分支条件求值、暂停/恢复
  - `state`：`GameState` 变量变化及来源
  - `interaction` / `hotspot`：热点点击、物件状态命中、动作执行、runner 生命周期
  - `transition`：转场请求、条件失败、成功目标
  - `scene`：SceneDirector 选转场、进入场景、切换 Godot 场景
- 工作区「校验全部」：汇总场景 / 对话 / 物品 / 状态问题
- 转场测试：`tests/test_transition_controller.gd`（chapter/scene/both）、
  `tests/test_dialogue_transition.gd`（节点/选项/结局）、
  `tests/test_transition_trigger.gd`（区域触发）、
  `tests/test_transition_compat.gd`（旧数据回退与真实数据引用完整性）

## 11. 当前已知限制

- 物品页的状态修改动作目前只支持 `bool / num / str`，`check` 类型仍需要手写或走技能检定动作。
- 物品页的变量名已改为从「状态」页变量列表下拉选择；对话编辑器的 `set` 效果仍是手输（P1）。
- 状态修改动作没有“条件式修改”（例如只在某条件下才设置），需要放在状态条件里。
- 场景/脚本目录尚未整理（`Scene`、`Dode`、`Sctipt`、`Text` 仍是当前结构）。
- 淡入淡出、过渡文字与场景重入仍需进游戏手动验收（真实 `change_scene_to_file` 已由 `tests/test_scene_switch_real.gd` 覆盖）。

## 12. 全局技能鉴定系统

### 核心入口

- `Sctipt/Skills/SkillManager.gd`（autoload，唯一实例）
  - `request_execute(skill_id, target)`：唯一技能启动入口；扣除角色卡资源后不退款
  - `request_check(skill, difficulty, bonus, penalty, on_resolved)`：技能图 / 交互图 / 对话节点 / 选项的**唯一检定入口**
  - `present_check(runner, skill, difficulty)`：`InteractionRunner.skill_check` 的桥接
  - `can_open_toolbar()` / `is_input_blocked()`：对话、等待、转场、执行期间禁止技能栏
  - `register_scene_adapter()` / `register_target()` / `clear_targets()`：场景生命周期接口
- `Sctipt/Skills/SkillConfig.gd`：读取 `Text/Skills.json`（`mode` / `target_kinds` / `cost` / `default_graph`）
- `Sctipt/Skills/SkillTarget.gd` + `SkillTargetDetector.gd`：用 Callable 适配 2D/3D 目标，负责命中与高亮
- `Sctipt/Skills/SkillExecutor.gd`：接管 `InteractionRunner` 的技能图信号，统一接线
- `Dode/SkillToolbar.gd` + `Dode/SkillButton.gd`：顶部技能栏；按住 Tab 展开，拖动型技能用独立 DragIcon
- `Dode/CheckPopup.gd`：全局唯一检定结果卡（由 `SkillManager` 持有）

### 数据

- `Text/Skills.json`：技能配置（拖动/即时、消耗资源、默认技能图）
- 交互文件 `hotspots.<id>.skill_graphs`：拖动型技能的图
- 交互文件顶层 `skill_graphs`：即时型技能默认图（`interaction.default_graph` 引用）
- 角色卡 `sheet.resources`：`HP/MP/SAN/LUCK` 的运行时覆盖值；无覆盖时回退派生值/luck

### 运行时约定

- `CharacterDB.save_active()` 保存当前角色卡；`reload_from_disk()` 读盘
  （不要命名成 `reload`：会与 `Script.reload()` 冲突并重置静态变量）
- `InteractionRunner.terminated(run_id, reason)`：自然结束/取消/转场/启动失败统一通知
- `InputManager.ui_open_gate`：Tab 展开前的许可回调；`ui_toggled` 跟随按住/松开 Tab
- `InputManager.hold_cursor()/release_cursor()`：拖拽期间保持指针可见

### 测试

- `tests/test_skill_config.gd`、`test_skill_target_detector.gd`、`test_skill_manager.gd`
- `tests/test_skill_runner.gd`、`test_dialogue_global_check.gd`、`test_skill_toolbar.gd`
- `tests/test_skill_tutorial_integration.gd`：单例、扣费/不退款、场景切换取消、统一结果卡
