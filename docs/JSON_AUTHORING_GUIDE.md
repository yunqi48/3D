# 剧情 JSON 制作指南

> 更新：2026-12-03
> 适用范围：`Text/` 下的场景、对话、交互、状态、角色数据，以及「剧情编辑器」。
> 目标：知道每份 JSON 是干什么的、字段怎么写、在编辑器里点哪里、运行时会发生什么。

---

## 0. 先看结论：一个场景由 4 份数据组成

| 文件 | 作用 | 编辑入口 |
|---|---|---|
| `Text/Scenes.json` | 场景总索引：有哪些场景、场景之间怎么走、每个场景用哪些文件 | 场景管理器 |
| 对话 JSON（如 `Text/Accidental home.json`） | 台词、选项、检定、等待分支、转场、结局 | 工作区「对话」页 |
| 交互 JSON（如 `Text/tutorial_home_interactions.json`） | 点击物件的文本、状态、动作；可选的可视化交互图 | 工作区「物品」页 |
| 状态 JSON（如 `Text/States/accidental_home.json`） | 变量名、类型、默认值 | 工作区「状态」页 |

另外两类是共享数据：

- `Text/Characters.json`：角色姓名、颜色、立绘、角色卡。
- `Text/CoCData.json`：CoC 7e 技能/职业数据，只读参考。

数据关系：

```
Scenes.json
└─ scene: accidental_home
   ├─ files.dialogue     → Text/Accidental home.json
   ├─ files.interactions → Text/tutorial_home_interactions.json
   │                        └─ meta.home_dialogue_path → 同一份对话 JSON
   └─ files.states       → Text/States/accidental_home.json
```

运行时：

```
main.tscn
→ SceneDirector 读 Scenes.json，按转场进入场景
→ 场景脚本（如 tutorial_home.gd）加载 interactions / states / dialogue
→ InteractionRunner 执行点击热点、状态匹配、动作
→ GameState.vars 保存运行中的变量值
→ 对话面板（mainpanle.gd）播放对话、选项、检定、等待、转场
```

> 更偏“运行时内部怎么读”的说明见 [`docs/DATA_MAP.md`](DATA_MAP.md)；本文偏“怎么写数据”。

---

## 1. 打开编辑器

Godot 顶部菜单：

```
Project（项目） → Tools（工具） → 打开剧情编辑器
```

编辑器分两层：

1. **场景管理器**：管理 `Scenes.json` 的场景和转场。
2. **场景工作区**：选中场景后点「进入选中场景 →」，里面有 3 个标签页：
   - **对话**：编辑该场景的对话 JSON。
   - **物品**：编辑该场景的交互 JSON（热点、物件状态、交互图、状态表）。
   - **状态**：编辑该场景的状态 JSON（变量定义）。

工作区顶部有：`保存`、`撤销`、`重做`、`校验全部`。
`保存` 会把当前场景三个标签页里所有未保存的修改一起写入。

> 老插件 `Dialogue Graph` 里的「打开对话图编辑器」是独立旧入口，日常请用「剧情编辑器」，它会把数据写回正确场景。

---

## 2. 从零制作一个场景（推荐流程）

1. **状态页**：先定义变量。
   例如 `drawer_opened`、`coat_opened`、`seat_broken`，类型 `bool`，默认 `false`。
2. **对话页**：创建对话节点并串起来。
   每个节点有唯一的 `DialogueName`，建议 `场景ID.序号`，如 `home.001`。
3. **物品页**：为每个热点写点击文本和动作。
   例如点击抽屉时 `drawer_opened = true`。
4. **对话页**：在需要等待的地方加「等待分支」或「自动探索」。
   - 普通等待：条件满足自动续接，例如 `drawer_opened == true → 抽屉后续对话`。
   - 自动探索：房间保持自由交互，条件满足时立即播放出口对话，播完回到探索；
	 没有“结束探索”按钮。例如教程 `accidental_home.007` 的可乐/手枪/留言三个出口。
5. **场景管理器**：在 `Scenes.json` 里登记场景，填好四条路径与入口对话。
6. **场景管理器**：拖线建立转场，或添加显式转场。
7. **运行**：
   - 全量测试：见 §9。
   - 进游戏：F3 查看变量，F4 开关变量变化日志。

---

## 3. `Text/Scenes.json` — 场景总索引

### 3.1 顶层结构

```json
{
  "version": 1,
  "start": {
	"scene_id": "__start__",
	"name": "开始",
	"kind": "start",
	"text": "",
	"pos": [-280, 0]
  },
  "end": {
	"scene_id": "__end__",
	"name": "结束",
	"kind": "end",
	"text": "",
	"pos": [760, 0]
  },
  "scenes": [],
  "transitions": []
}
```

- `start` / `end` 是流程标记，不是普通场景，不能进入工作区。
- `start.text` 可写主场景开始文本（当前流程里主要作占位）。
- `pos` 只影响编辑器画布位置。

### 3.2 场景条目 `scenes[]`

```json
{
  "scene_id": "accidental_home",
  "name": "accidental_home",
  "path": "res://Scene/tutorial_home.tscn",
  "entry_dialogue_id": "accidental_home.001",
  "files": {
	"dialogue": "res://Text/Accidental home.json",
	"interactions": "res://Text/tutorial_home_interactions.json",
	"states": "res://Text/States/accidental_home.json"
  },
  "pos": [20, 0],
  "notes": ""
}
```

| 字段 | 必填 | 说明 |
|---|---|---|
| `scene_id` | 是 | 稳定 ID，转场和存档都靠它，不要随意改 |
| `name` | 否 | 显示名 |
| `path` | 否 | 有 Godot 场景路径时，导演会 `change_scene_to_file` 进入；空则只切对话 |
| `entry_dialogue_id` | 是 | 入口对话的 `DialogueName` |
| `files.dialogue` | 是 | 对话 JSON 路径 |
| `files.interactions` | 否 | 交互 JSON 路径 |
| `files.states` | 否 | 状态 JSON 路径 |
| `notes` | 否 | 编辑器备注 |

### 3.3 转场 `transitions[]`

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

| 字段 | 缺省 | 说明 |
|---|---|---|
| `transition_id` | `from + "->" + to` | 全局唯一 ID；对话节点/选项/结局用 `transition` 字段引用它 |
| `from` / `to` | 必填 | 起点 / 终点 `scene_id`；`__start__`、`__end__` 是特殊节点 |
| `label` | 空 | 编辑器显示用 |
| `target_type` | `chapter` | `chapter` 只切对话；`scene` 只切 Godot 场景；`both` 先记 pending 再切场景 |
| `target_scene_path` | 空 | `scene` / `both` 必填，必须是存在的 Godot 场景 |
| `entry_dialogue_id` | 目标场景入口 | 覆盖目标场景的入口对话 |
| `transition_text` | 空 | 场景层过渡文字（如 `tutorial_home` 的开门文案） |
| `if` | `[]` | 统一条件数组；全部 AND |

两种推进方式要分清：

- **场景级顺序转场**：当前场景的对话自然结束后，`SceneDirector` 按 `transitions` 数组顺序找第一条 `from == 当前场景` 且 `if` 成立的转场。**数组顺序就是优先级。**
- **显式跳转**：对话节点、选项、结局里的 `transition: "leave_home"` 走 `TransitionController`，不依赖“对话自然结束”。

---

## 4. `Text/States/*.json` — 状态变量定义

### 4.1 格式

```json
{
  "version": 1,
  "scene_id": "accidental_home",
  "variables": [
	{
	  "name": "drawer_opened",
	  "type": "bool",
	  "default": false,
	  "description": "抽屉是否被打开"
	},
	{
	  "name": "trust",
	  "type": "num",
	  "default": 0,
	  "description": ""
	},
	{
	  "name": "note",
	  "type": "str",
	  "default": "",
	  "description": ""
	}
  ]
}
```

### 4.2 变量类型

| `type` | 值示例 | 可用操作 |
|---|---|---|
| `bool` | `true` / `false` | `set`、`toggle` |
| `num` | `0`、`1.5` | `set`、`add` |
| `str` | `"hello"` | `set` |

> 旧数据里的 `"type": "flag"`、`"kind": "flag"`、`["flag", ...]` 仍按 `bool` 兼容；
> 编辑器和运行时都会按 `bool` 处理，新保存的数据统一写 `bool`。

### 4.3 运行时规则

- 进入场景时读取 `Text/GlobalStates.json` + `Text/States/<scene_id>.json`。
- 只补齐 `GameState.vars` 里**还不存在**的变量，不覆盖已有运行值。
- 因此重复进入场景不会重置进度。
- 变量名建议蛇形命名、全局唯一。

---

## 5. 对话 JSON

对话文件是一个数组，每个元素是一个节点。

### 5.1 最小节点

```json
{
  "Scene": "home",
  "DialogueName": "home.001",
  "attributes": {
	"name": "七夏",
	"pid": 2,
	"avatar": ""
  },
  "content": "你知道阴天最享受的事情是什么吗？",
  "links": "home.002",
  "_editor": { "pos": [0, 0] }
}
```

### 5.2 字段表

| 字段 | 类型 | 说明 |
|---|---|---|
| `Scene` | string | 章节名；`start_scene()` 和校验使用 |
| `DialogueName` | string | 唯一 ID，全局跳转靠它；建议 `场景.序号` |
| `attributes.name` | string | 说话人显示名；留空时回退到角色表名字，角色表名字也为空则按旁白处理（不显示说话人和冒号） |
| `attributes.pid` | int | 角色编号；颜色从 `Characters.json` 读取 |
| `attributes.avatar` | string | 立绘路径；当前解析但不显示 |
| `content` | string | 台词，支持 BBCode |
| `links` | string / null | 下一条 `DialogueName`；分支/检定/结局节点写 `null` |
| `choices` | array | 选项；有选项时 `links` 必须为 `null` |
| `set` | array | 进入节点时执行的状态修改 |
| `if` | array | 节点级条件（当前运行时不据此跳过节点，见 §11） |
| `check` | object | 节点级被动检定 |
| `wait` | object | 等待分支（条件满足自动续接） |
| `explore` | object | 自动探索（条件满足立即播放出口对话，播完回到探索） |
| `transition` | string | 文本播完后显式转场 |
| `ending` | object | 结局元数据 |
| `_editor` | object | 编辑器坐标，运行时忽略 |

### 5.3 线性推进

```json
{"DialogueName": "home.001", "content": "第一句", "links": "home.002"}
{"DialogueName": "home.002", "content": "第二句", "links": null}
```

- 台词打完后按空格进入 `links`。
- `links` 为空且没有选项/结局/检定/等待时，对话自然结束。

### 5.4 选项（分支）

```json
{
  "DialogueName": "home.010",
  "content": "你要怎么做？",
  "links": null,
  "choices": [
	{
	  "text": "打开抽屉",
	  "links": "home.drawer"
	},
	{
	  "text": "检查衣架",
	  "links": "home.coat",
	  "if": [["bool", "can_investigate", "==", true]],
	  "set": [["num", "trust", "add", 1]]
	}
  ]
}
```

选项字段：

| 字段 | 说明 |
|---|---|
| `text` | 按钮文字 |
| `links` | 点选后跳转；有 `check` 时为失败/兜底目标 |
| `if` | 显示条件；不满足则隐藏；空数组=始终显示 |
| `set` | 点选后先执行，再跳转/检定 |
| `check` | 选项级主动检定 |
| `transition` | 点选后先尝试转场；成功则不再走 `links` |

规则：

- 有 `choices` 时节点 `links` 必须是 `null`，否则空格可能把分支跳过。
- 所有选项都被 `if` 过滤掉时，运行时会回退到线性 `links` 推进，避免软锁。

### 5.5 状态修改 `set`

节点进入时、选项点选时执行。格式与交互动作共用：

```json
"set": [
  ["bool", "has_key", "set", true],
  ["bool", "light_on", "toggle"],
  ["num", "trust", "add", 1],
  ["str", "note", "set", "雨夜"]
]
```

### 5.6 条件 `if`

```json
["bool", "has_chip", "==", true]
["num", "trust", ">=", 1]
["str", "note", "!=", ""]
["skill", "侦查", ">=", 50]
["stat", "DEX", ">=", 60]
```

- 多条条件之间是 **AND**。
- 变量不存在时条件视为不满足。
- 对话/等待分支支持的 kind：`bool` / `num` / `str` / `skill` / `stat`。
- 交互图/物件状态额外支持 `unlocked`（见 §7.1）。

### 5.7 检定 `check`

**节点级（被动检定）**：台词打完后自动掷。

```json
{
  "DialogueName": "home.020",
  "content": "你侧耳倾听。",
  "links": null,
  "check": {
	"skill": "聆听",
	"difficulty": "regular",
	"bonus": 0,
	"penalty": 0,
	"success": "home.020a",
	"failure": "home.020b"
  }
}
```

**选项级（主动检定）**：玩家点选项后才掷。

```json
{
  "text": "搜查书桌（侦查）",
  "links": null,
  "check": {
	"skill": "侦查",
	"difficulty": "regular",
	"success": "home.021",
	"failure": "home.022"
  }
}
```

- `difficulty`：`regular` / `hard` / `extreme`。
- `bonus` / `penalty`：奖励骰 / 惩罚骰数量。
- `success` / `failure` 留空时回退到 `links`。
- 检定需要当前有角色卡；没有角色卡时走失败分支并 `push_warning`。
- 检定节点不要再放 `choices`；结局节点上的 `check` 不执行。

### 5.8 等待与多分支 `wait`

用于“先暂停主对话，让玩家去场景里点击物件，再按点击结果进入不同后续对话”。

```json
{
  "DialogueName": "home.wait",
  "content": "",
  "links": "home.fallback",
  "wait": {
	"branches": [
	  {
		"if": [["bool", "drawer_opened", "==", true]],
		"links": "home.drawer_after"
	  },
	  {
		"if": [["bool", "coat_opened", "==", true]],
		"links": "home.coat_after"
	  }
	]
  }
}
```

行为：

1. 本节点文本显示完后，从上到下匹配 `branches`。
2. 任一分支条件**已满足**：不暂停，直接进入该分支的 `links`。
3. 都不满足：对话暂停，场景操作解锁，玩家可以去点物件。
4. 等待期间变量变化：重新从上到下匹配，**任一条件满足就自动进入该分支**，不需要按空格。
5. 分支 `links` 留空时回退到节点的 `links`；节点 `links` 也为空则结束对话。

旧格式仍然兼容，会被当成一个分支：

```json
{"wait": {"if": [["bool", "cola_taken", "==", true]]}}
```

此时恢复目标为节点 `links`（也兼容 `wait.links`）。

> 注意：如果进入等待节点时某个分支的 bool 已经是 `true`，会立刻自动跳转、不会暂停。
> 若要表达“本次等待期间点击”，请在进入等待前把相关 bool 重置为 `false`。

编辑器：节点属性 →「等待状态（可多分支）」→「＋ 添加等待分支」。

每个等待分支会在节点上生成一个独立输出口（紫色，标签显示条件与目标）：

- **直接拖线**：从分支输出口拖到后续对话节点，即可写入该分支的 `links`。
- **断开连线**：清除该分支目标；若分支 `links` 为空，运行时仍会回退到节点 `links`。
- Inspector 里的「后续对话」输入框保留为辅助编辑，修改后会同步重画连线。
- 旧 `wait.if` 会显示为一个分支输出口，拖线时自动迁移成 `wait.branches`。

### 5.8.1 自动探索 `explore`

与 `wait` 互斥。`wait` 是“条件满足后自动续接主线的下一句”；`explore` 是“主线暂停、房间自由交互，
某个出口条件满足时立即播放该出口的对话，播完回到探索”。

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

行为：

1. 到达节点后主线暂停，房间创建 `RoomExplorationSession`；**不显示“结束探索”按钮**，房间照常可点。
2. 探索期间条件从 `false` 变 `true` 时，立即触发对应出口：房间播放 `links` 指向的对话。
   - 多个出口同时满足时，按数组顺序逐个播放；
   - 每个出口在一次探索中只播放一次；
   - 进入探索时已经满足的带条件出口视为基线，不重复播放；
   - 没有条件的出口 = 进入探索时立即触发。
3. 出口对话和普通对话一样：空格/回车/手柄 A **一次按下推进一句**，按住不会自动连播；
   自然结束后回到 `EXPLORING`，继续等待其它出口。
4. 出口对话以结局/转场结束时，探索会话随之结束。
5. 独立对话期间 session 保持 `DIALOGUE`，自然结束后回到探索；不同 JSON 文件的独立对话也支持，
   结束时重新加载源文件再启动目标。
6. 场景/章节切换成功、房间销毁 → 结束 session。
7. `default_link` 是可选的旧“主动结算”兜底，自动探索不依赖它；常规玩法请用房间热点/转场收束。

编辑器：节点属性 →「自动探索（条件触发对话）」；可添加/删除出口、编辑条件/显示文字/后续对话。
每个出口在节点上有可拖线输出口，兜底出口只显示不可拖线。已有 `wait` 可一键转换为探索出口。

教程例子：`accidental_home.007` 进入探索后，点击书桌并主动侦查成功 → 书桌动作设置 `cola = true`
→ 立即播放 `accidental_home.008` 的可乐剧情；抽屉找到手枪 → 立即播放 `.010`；点击座机 → `.011`。

### 5.9 场景跳转 `transition`

节点、选项、结局都可以写：

```json
{"DialogueName": "home.030", "content": "推门离开。", "transition": "leave_home"}
```

```json
{"text": "推门离开", "transition": "leave_home"}
```

```json
"ending": {
  "id": "home_good",
  "title": "结局·离开",
  "subtitle": "雨夜结束",
  "transition": "leave_home"
}
```

规则：

- `transition` 的值必须是 `Scenes.json` 里已有的 `transition_id`。
- 节点：文本播放完、检定/等待处理完后尝试跳转；成功则不再走 `links`。
- 选项：先执行选项 `set`，再尝试跳转；成功则不再走选项 `links`。
- 结局：横幅出现后尝试跳转；成功则隐藏横幅并进入目标章节。
- 失败（未知 ID、条件不满足、目标缺失）只 `push_warning`，并继续原推进，避免软锁。
- 转场成功后旧对话会话终止；`chapter` 会先终止旧会话再启动目标章节对话，
  `scene` / `both` 会在切场景前终止旧会话，旧 `InteractionRunner` 不会在新场景继续。
- 转场校验/加载失败**不会**终止当前对话，原来的选项或节点逻辑继续执行。

### 5.10 结局 `ending`

```json
"ending": {
  "id": "home_good",
  "title": "结局·离开",
  "subtitle": "雨夜结束",
  "next_scene": "res://Scene/main.tscn"
}
```

- 结局节点必须 `links: null`，不能有 `choices`。
- 台词打完后弹横幅、发 `dialogue_ended`、把 `id` 记进存档。
- `next_scene` 当前不会自动切场景（`AUTO_NEXT_SCENE = false`）；要跳转请用 `transition`。

### 5.11 对话编辑器对应操作

| 想做的事 | 编辑器位置 |
|---|---|
| 新建节点 | 画布右键 →「新建对话节点」，或在空白处操作 |
| 改台词/说话人/links | 选中节点 → 右侧 Inspector |
| 加选项 | 节点属性里的选项编辑 |
| 加节点检定 | 「节点检定（进入自动掷，被动）」 |
| 加选项检定 | 选项行里的检定编辑 |
| 加等待分支 | 「等待状态（可多分支）」→「＋ 添加等待分支」 |
| 连接等待分支后续对话 | 从分支的紫色输出口拖线到目标节点 |
| 加场景跳转 | 「场景跳转」下拉 |
| 设结局 | 结局区块 |

---

## 6. 交互 JSON

以 `Text/tutorial_home_interactions.json` 为例。

### 6.1 顶层结构

```json
{
  "version": 1,
  "hotspots": {},
  "functions": {},
  "state_tables": {},
  "meta": {}
}
```

| 字段 | 说明 |
|---|---|
| `hotspots` | 热点/物件定义，key 是热点 ID（如 `drawer`） |
| `functions` | 交互图可复用的函数 |
| `state_tables` | 供交互图节点使用的“条件 → 文本”表 |
| `meta` | 场景脚本用的配置（对话路径、目标、提示、奖励骰等） |

### 6.2 热点公共字段

```json
"drawer": {
  "label": "抽屉",
  "mode": "object",
  "description": "悬停/观察描述",
  "content": "点击后的通用内容文本（先显示）",
  "initially_hidden": true,
  "unlocked_text": "抽屉",
  "states": [],
  "graph": { "nodes": [], "edges": [] }
}
```

| 字段 | 说明 |
|---|---|
| `label` | 按钮文字 |
| `mode` | `object`（物件模式）或 `graph`（交互图模式）；建议显式写 |
| `description` | 悬停/观察描述 |
| `content` | 点击后的通用内容文本，先于状态文本显示 |
| `initially_hidden` | 技能成功前是否隐藏 |
| `unlocked_text` | 解锁后的按钮文字 |
| `states` | 物件模式的状态列表 |
| `graph` | 交互图模式的节点/连线 |

> `initially_hidden` / `unlocked_text` 只有配合 `unlock_hotspot` 动作时才有效；检定结果统一由 `skill_graphs` 驱动。

### 6.3 物件模式（`mode: "object"`）

> `mode: "object"` 时 `graph` 不参与运行；同一热点不要同时维护物件状态和交互图两套逻辑，
> 技能结果统一放在 `skill_graphs`。

点击顺序：

1. 先显示 `content`（通用点击文本；为空则用 `description`）。
2. 再显示命中的状态 `text`（为空或与 `content` 相同则不重复）。
3. 没有状态匹配时只显示 `content` / `description`。
4. 文本显示后执行该状态的 `actions`。

> 真实游戏里，`content` 与状态文本之间、状态文本与动作之间各有约 1 秒停顿
> （`InteractionRunner.OBJECT_TEXT_HOLD`）；测试环境同步执行。

状态行：

```json
"states": [
  {
	"if": [["bool", "gun_taken", "==", false]],
	"text": "在一堆杂物中发现了一把左轮手枪。",
	"actions": [
	  {"type": "set_flag", "kind": "bool", "name": "gun_taken", "op": "set", "value": true}
	]
  },
  {
	"default": true,
	"text": "只有一些日常杂物。"
  }
]
```

- 普通行用 `if` + `text`。
- 兜底行用 `default: true` + `text`（`default` 可以是文本本身）。
- `actions` 在该行文本显示后执行。

### 6.4 物件动作

| 动作 | 字段 | 说明 |
|---|---|---|
| `set_flag` | `kind` / `name` / `op` / `value` | 修改变量 |
| `show_text` | `text` | 在物件文本之后追加一段旁白 |
| `unlock_hotspot` | `hotspot`（旧数据也认 `id`） | 显示/解锁热点 |
| `play_dialogue` | `entry` | 播放对话，等对话结束后继续 |
| `skill_check` | `skill` / `difficulty` / `success` / `failure` | 掷检定，按结果把分支动作插回动作列表 |
| `change_transition` | `transition_id` | 执行转场并结束当前交互 |
| `leave_scene` | — | 旧接口，仍兼容；新数据用 `change_transition` |

示例：

```json
"actions": [
  {"type": "set_flag", "kind": "bool", "name": "drawer_opened", "op": "set", "value": true},
  {"type": "play_dialogue", "entry": "home.drawer_dialogue"},
  {"type": "unlock_hotspot", "hotspot": "letter"}
]
```

`skill_check` 动作：

```json
{
  "type": "skill_check",
  "skill": "侦查",
  "difficulty": "regular",
  "success": [{"type": "set_flag", "kind": "bool", "name": "found_clue", "op": "set", "value": true}],
  "failure": [{"type": "play_dialogue", "entry": "home.nothing"}]
}
```

编辑器提示：

- 顶层状态动作里，「＋ 追加状态修改动作」「＋ 追加技能检定动作」「＋ 追加场景切换动作」有结构化控件。
- 顶层 `play_dialogue` / `unlock_hotspot` / `leave_scene` 仍可直接编辑「动作 JSON」文本框。
- `skill_check` 的 `success` / `failure` 分支现在是**结构化动作列表**：可以在分支底部选择动作类型并点「＋ 追加」，支持 `set_flag`、`play_dialogue`、`unlock_hotspot`、`change_transition`、`leave_scene` 和嵌套 `skill_check`，不需要手写分支 JSON。
- **变量名只能从状态表选择**：物品页/对话页的 `set_flag` 变量使用带搜索的下拉，分支里的变量同样是带搜索的下拉；不再允许自由输入变量名。
- 条件编辑器在注入状态表后，`bool / num / str` 的变量名也改为状态表下拉；`skill / stat / unlocked` 仍手输。
- 类型统一显示为 `bool`；旧数据里的 `flag` 自动按 `bool` 处理。

`play_dialogue` 的生命周期：

- 只有对话**自然结束**（走到无 links / 无选项 / 无结局的节点）才会继续执行后面的节点或动作。
- 对话进入**结局**、触发**转场**、被**另一段对话替换**，或**加载/启动失败**时，
  当前 `InteractionRunner` 会被取消，后续节点不再执行。
- 图模式下自然结束从 `exec` 引脚继续；物件模式下继续执行动作数组的下一条。

### 6.5 交互图模式（`mode: "graph"`）

热点走 `graph.nodes` / `graph.edges`。执行流走白色 `exec` 引脚；数据按拉取方式求值。

```json
"graph": {
  "nodes": [
	{"id": "evt", "type": "hotspot_event", "pos": [0, 0]},
	{"id": "show", "type": "show_text", "pos": [320, 0], "table": "drawer_description"},
	{"id": "end", "type": "end", "pos": [640, 0]}
  ],
  "edges": [
	{"from": "evt", "from_pin": "exec", "to": "show", "to_pin": "exec"},
	{"from": "show", "from_pin": "exec", "to": "end", "to_pin": "exec"}
  ]
}
```

节点类型与引脚：

| 节点 | 输入 | 输出 | 说明 |
|---|---|---|---|
| `hotspot_event` | — | `exec` | 每个热点图的入口 |
| `show_text` | `exec`、`text`(数据) | `exec` | 显示文本；优先数据线，其次 `table`，最后 `text` |
| `get_state_text` | `table`(数据) | `text`(数据) | 按状态表求值 |
| `branch` | `exec`、`condition`(数据) | `true`、`false` | 条件分支 |
| `skill_check` | `exec` | `success`、`failure` | 异步掷检定 |
| `play_dialogue` | `exec` | `exec` | 异步播对话，结束后继续 |
| `set_flag` | `exec` | `exec` | 修改变量；也支持 `effects` 数组批量 |
| `unlock_hotspot` | `exec` | `exec` | 字段 `hotspot` |
| `change_transition` | `exec` | — | 字段 `transition_id`；执行后结束 |
| `leave_scene` | `exec` | — | 旧接口；执行后结束 |
| `end` | `exec` | — | 结束 |
| `literal` | — | `value`(数据) | 常量，如状态表名 |
| `function_call` | 函数输入(数据) | 函数输出(数据) | 调用 `functions` |
| `function_entry` | — | 函数输入(数据) | 函数图入口 |
| `function_return` | 函数输出(数据) | — | 函数图返回 |

连线规则：

- `exec` 输出每个引脚只能接一个目标。
- 数据输入每个引脚只能接一个来源。
- `branch.condition` 可以接数据线，也可以直接在节点字段里写 `condition`。
- 未识别的节点类型默认走 `exec` 继续。

字段示例：

```json
{"id": "br_spot", "type": "branch", "condition": [["unlocked", "spot", "==", true]]}
{"id": "set_key", "type": "set_flag", "kind": "bool", "name": "has_key", "op": "set", "value": true}
{"id": "talk", "type": "play_dialogue", "entry": "home.key_dialogue"}
```

`set_flag` 批量写法（高级）：

```json
{
  "type": "set_flag",
  "effects": [
	["bool", "has_key", "set", true],
	["num", "trust", "add", 1]
  ]
}
```

### 6.6 `functions` — 交互图函数

当前示例 `describe`：

```json
"functions": {
  "describe": {
	"inputs": [{"name": "table"}],
	"outputs": [{"name": "text"}],
	"graph": {
	  "nodes": [
		{"id": "entry", "type": "function_entry", "pos": [0, 0]},
		{"id": "state", "type": "get_state_text", "pos": [240, 0]},
		{"id": "ret", "type": "function_return", "pos": [480, 0]}
	  ],
	  "edges": [
		{"from": "entry", "from_pin": "table", "to": "state", "to_pin": "table"},
		{"from": "state", "from_pin": "text", "to": "ret", "to_pin": "text"}
	  ]
	}
  }
}
```

调用：

```json
{"id": "lit", "type": "literal", "value": "drawer_description"}
{"id": "call", "type": "function_call", "function": "describe"}
```

然后 `lit.value → call.table`，`call.text → show_text.text`。

### 6.7 `state_tables` — 状态表

供 `get_state_text` 或 `show_text.table` 使用：

```json
"state_tables": {
  "drawer_description": [
	{"if": [["bool", "drawer_opened", "==", true]], "text": "抽屉已经拉开了。"},
	{"if": [["unlocked", "spot", "==", true]], "text": "抽屉边缘有一道新划痕。"},
	{"default": "一个普通的抽屉。"}
  ]
}
```

- 从上到下匹配，第一条成立即返回。
- `default` 行可以是 `{"default": "文本"}` 或 `{"default": true, "text": "文本"}`。
- `state_tables` 属于**交互文件**，是交互图节点的展示表，不在 `Text/States/`。
- `Text/States/*.json` 只拥有**变量定义**；不要把展示表写进状态文件。
- 当前真实数据没有 `state_tables`；编辑器仍保留该能力，供图模式热点使用。

### 6.8 `meta` — 场景脚本配置

以教程场景为例：

```json
"meta": {
  "story_path": "res://Text/Accidental discharge of firearms.json",
  "home_dialogue_path": "res://Text/Accidental home.json",
  "door_transition_text": "你抓起钥匙，推开门……",
  "check_bonus": 1,
  "objectives": {
	"initial": "检查房间，找到车钥匙",
	"after_message": "找到车钥匙，准备出门",
	"after_keys": "点击门，离开家"
  },
  "tips": {
	"initial": "点击房间里的物件进行观察。按 Tab 使用主动检定。",
	"spot_success": "你注意到外套右边口袋鼓着……",
	"listen_success": "你听见答录机里有磁带转动声……"
  }
}
```

| 字段 | 用途 |
|---|---|
| `home_dialogue_path` | `tutorial_home` 播放对话时加载的文件 |
| `story_path` | 兼容字段；真正转场以 `Scenes.json` 为准 |
| `door_transition_text` | 过渡文字回退值 |
| `check_bonus` | 主动检定奖励骰 |
| `objectives` | 目标栏文案 |
| `tips` | 提示文案 |

> `meta` 的字段是场景脚本（当前是 `tutorial_home.gd`）读取的，不是通用引擎字段。
> 新场景如果用自己的脚本，需要按脚本约定补。

### 6.9 全局技能配置（`Text/Skills.json`）

技能栏的按钮、消耗、使用方式都来自 `Text/Skills.json`，不要在场景里为技能手写固定按钮：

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
	  "mode": "instant",
	  "target_kinds": [],
	  "cost": {"resource": "MP", "amount": 1},
	  "interaction": {"default_graph": "skill_listen_default"}
	}
  }
}
```

| 字段 | 说明 |
|---|---|
| `mode` | `drag`：拖到目标上松开；`instant`：点击立即执行 |
| `target_kinds` | 拖动型允许的目标类型（当前 `hotspot`） |
| `cost.resource` | 从当前角色卡读取的资源（`MP` / `HP` / `SAN` / `LUCK`） |
| `cost.amount` | 每次启动消耗 |
| `interaction.default_graph` | 即时型技能使用的交互图 ID（在交互文件顶层 `skill_graphs` 里查） |

### 6.10 热点技能图（`skill_graphs`）

拖动型技能的图挂在热点上；即时型技能的默认图挂在交互文件顶层：

```json
"hotspots": {
  "desk": {
	"skill_graphs": {
	  "侦查": {
		"nodes": [
		  {"id": "evt", "type": "hotspot_event"},
		  {"id": "check", "type": "skill_check", "skill": "侦查", "difficulty": "regular"},
		  {"id": "ok", "type": "show_text", "text": "你从杂乱的桌子上找到了可乐"},
		  {"id": "set_cola", "type": "set_flag", "kind": "bool", "name": "cola", "op": "set", "value": true},
		  {"id": "end", "type": "end"}
		],
		"edges": [
		  {"from": "evt", "from_pin": "exec", "to": "check", "to_pin": "exec"},
		  {"from": "check", "from_pin": "success", "to": "ok", "to_pin": "exec"},
		  {"from": "ok", "from_pin": "exec", "to": "set_cola", "to_pin": "exec"},
		  {"from": "set_cola", "from_pin": "exec", "to": "end", "to_pin": "exec"}
		]
	  }
	}
  }
}
```

规则：

- **点击热点本身不会触发检定**；只有玩家在技能栏使用技能后才执行。
- 技能图内部继续用现有节点：`skill_check` / `show_text` / `set_flag` / `play_dialogue` / `unlock_hotspot` / `change_transition` / `leave_scene`。
- 检定结果由 `SkillManager` 的统一结果卡展示；关闭后按 `success` / `failure` 继续。
- 启动技能后立即扣除角色卡资源；之后失败、取消、场景切换都**不退款**。
- 同一时间只能执行一个技能；执行期间热点点击与技能栏都被阻止。
- `unlocked` 条件读取剧情变量（教程场景为 `home_investigated_spot` / `home_investigated_listen`），
  技能成功时用 `set_flag` 写入即可：

```json
[["unlocked", "spot", "==", true]]
```

### 6.10.1 旧的主动检定路径已移除

- 不再使用 `requires_skill` / `skill_success_actions` 驱动结果；迁移到 `skill_graphs`。
- 不再有 tutorial 自己的技能面板与结果卡。
- 所有检定（技能图、交互图 `skill_check`、对话节点 `check`、选项 `check`）都走
  `SkillManager.request_check()` 的**同一张全局结果卡**。
- 资源存在角色卡 `sheet.resources` 里，不在 `GameState.vars`。

### 6.11 物品页对应操作

| 想做的事 | 位置 |
|---|---|
| 改热点名称/描述/正文 | 左侧选热点 → 右侧 Inspector |
| 切换物件/交互图模式 | 顶部「物件 / 交互图」下拉 |
| 编辑物件状态与动作 | Inspector 里的状态块 |
| 加变量修改/检定/转场动作 | 状态块里的「＋ 追加…」按钮 |
| 编辑交互图 | 顶部「添加节点」，在画布连线 |
| 编辑状态表 | 底部「状态表」区域 |
| 查看动作 JSON 示例 | Inspector 底部提示 |

---

## 7. 条件与效果统一参考

### 7.1 条件

格式：

```json
["类型", "名字", "运算符", 值]
```

| 类型 | 说明 | 可用运算符 |
|---|---|---|
| `bool` | 布尔变量 | `==`、`!=` |
| `num` | 数字变量 | `==`、`!=`、`>`、`<`、`>=`、`<=` |
| `str` | 字符串变量 | `==`、`!=`、`>`、`<`、`>=`、`<=` |
| `skill` | 角色技能值 | 数字运算符 |
| `stat` | 角色属性/衍生值（HP/MP/SAN/STR/DEX/…） | 数字运算符 |
| `unlocked` | 交互上下文里的解锁状态，名字用 `spot` / `listen` | `==`、`!=` |

规则：

- 多条条件之间是 **AND**。
- 空数组 / 没有条件 = 始终成立。
- 变量不存在 = 条件不成立。
- 对话/等待分支不支持 `unlocked`；交互图和物件状态支持。

### 7.2 效果

格式：

```json
["类型", "名字", "操作", 值]
```

| 类型 | 操作 | 示例 |
|---|---|---|
| `bool` | `set` / `toggle` | `["bool", "has_key", "set", true]` |
| `num` | `set` / `add` | `["num", "trust", "add", 1]` |
| `str` | `set` | `["str", "note", "set", "雨夜"]` |

`toggle` 可以省略第 4 项：

```json
["bool", "light_on", "toggle"]
```

---

## 8. 角色与 CoC 数据

### 8.1 `Text/Characters.json`

```json
[
  {
	"avatar": "",
	"color": "#ffcc66",
	"is_player": true,
	"name": "七夏",
	"pid": 2,
	"sheet": {
	  "system": "coc7e",
	  "age": 30,
	  "occupation": "记者",
	  "characteristics": {
		"STR": 60, "CON": 60, "SIZ": 55, "DEX": 75,
		"APP": 15, "INT": 65, "POW": 60, "EDU": 55
	  },
	  "luck": 45,
	  "credit_rating": 15,
	  "skills": {},
	  "background": {}
	}
  }
]
```

| 字段 | 说明 |
|---|---|
| `pid` | 角色编号；对话节点 `attributes.pid` 引用它 |
| `name` | 默认显示名；**允许为空**，空名字角色在对话中按旁白处理 |
| `color` | 说话人名字颜色 |
| `avatar` | 默认立绘 |
| `is_player` | 是否玩家角色 |
| `sheet` | CoC 7e 角色卡；技能/属性检定使用 |

对话节点里的 `attributes.name` / `avatar` 可以覆盖角色表默认值。

**空名字 = 旁白**：

- 角色编辑器允许保存空名字；列表里显示为「（旁白）」，实际 JSON 仍写 `""`。
- 对话节点 `attributes.name` 为空时回退到角色表名字；如果角色表名字也为空，
  对话面板不显示说话人，也不会留下孤立的冒号。
- 对话编辑器画布与预览会把空名字显示为「旁白」，方便区分。

### 8.2 `Text/CoCData.json`

97 个技能、28 个职业、技能基础值。只读参考，供角色创建、对话检定、物品编辑器技能下拉使用。

---

## 9. 校验、运行、调试

### 9.1 全程测试

```bash
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --path "D:/Project/GodotProject/3D" \
  --script res://tests/run_tests.gd
```

截至 2026-12-13 基线：**1173 checks / 0 failures**。

### 9.2 编辑器校验

- 工作区顶部「校验全部」：汇总场景 / 对话 / 物品 / 状态问题。
- 场景管理器也有自己的校验按钮。
- 校验会检查：重复 `DialogueName`、缺失跳转目标、未知转场、未知变量、动作字段缺失等。

### 9.3 运行时

- `F3`：打印所有剧情变量。
- `F4`：开关变量变化日志。
- 对话推进：空格 / 回车 / 手柄 A；**一次按下推进一句**，按住时的系统按键重复不会连续跳文本。
- 变量变化会通过 `Debug.log_change` 输出。
- 对话面板信号：`dialogue_paused` / `dialogue_wait_ready` / `dialogue_resumed` / `dialogue_finished` / `dialogue_ended`。

### 9.4 相关测试文件

| 测试 | 覆盖 |
|---|---|
| `tests/test_dialogue_wait.gd` | 等待暂停、自动续接、多分支 |
| `tests/test_room_exploration_session.gd` | 自动触发、一次性消费、基线、锁定挂起、独立对话、旧主动结算 |
| `tests/test_exploration_flow.gd` | mainpanle explore 入口、auto_trigger 上下文、手动兜底 |
| `tests/test_room_exploration_flow.gd` | 房间 session、即点即播、对话后回到探索、不同 JSON、技能成功路径 |
| `tests/test_exploration_validator.gd` | explore 结构、出口链接/条件校验 |
| `tests/test_dialogue_transition.gd` | 节点/选项/结局转场 |
| `tests/test_interaction_runner.gd` | 物件模式、交互图、动作 |
| `tests/test_state_table.gd` | 状态表匹配 |
| `tests/test_transition_controller.gd` | chapter / scene / both |
| `tests/test_tutorial_home.gd` | 教程场景集成 |

---

## 10. 常见做法

### 10.1 点击抽屉和衣架，各自进入不同后续对话

1. **状态页** 定义：
   - `drawer_opened`（bool，默认 false）
   - `coat_opened`（bool，默认 false）
2. **物品页** 给两个热点加状态动作：
   - 抽屉：`set_flag drawer_opened = true`
   - 衣架：`set_flag coat_opened = true`
3. **对话页** 建好两条后续对话节点，例如 `home.drawer_after`、`home.coat_after`。
4. **对话页** 等待节点添加两个分支：
   - `drawer_opened == true → home.drawer_after`
   - `coat_opened == true → home.coat_after`
5. 需要“本次等待期间点击”时，在进入等待前把两个 bool 重置为 false。

### 10.2 点击物件直接播放一段对话

- **交互图模式**：加 `play_dialogue` 节点，`entry` 填对话 `DialogueName`。
- **物件模式**：在「动作 JSON」里写：

```json
[{"type": "play_dialogue", "entry": "home.drawer_dialogue"}]
```

### 10.3 一次性拿取物品

```json
"states": [
  {
	"if": [["bool", "gun_taken", "==", false]],
	"text": "你找到一把左轮手枪。",
	"actions": [
	  {"type": "set_flag", "kind": "bool", "name": "gun_taken", "op": "set", "value": true}
	]
  },
  {
	"if": [["bool", "gun_taken", "==", true]],
	"text": "抽屉里只剩杂物。"
  }
]
```

### 10.4 技能成功后解锁隐藏热点

热点字段：

```json
"initially_hidden": true,
"unlocked_text": "抽屉"
```

玩家通过技能图（`skill_graphs`）检定成功后，用 `unlock_hotspot` 动作让热点出现/改名；
`initially_hidden` / `unlocked_text` 只有配合该动作时才有效。

### 10.5 选项 + 主动检定

```json
{
  "DialogueName": "home.search",
  "content": "房间中央有一张书桌。",
  "links": null,
  "choices": [
	{
	  "text": "搜查书桌（侦查）",
	  "links": null,
	  "check": {
		"skill": "侦查",
		"difficulty": "regular",
		"success": "home.search_ok",
		"failure": "home.search_fail"
	  }
	},
	{"text": "离开", "links": "home.leave"}
  ]
}
```

### 10.6 场景跳转

1. 场景管理器建转场，填 `transition_id`（如 `leave_home`）。
2. 对话节点/选项/结局写 `"transition": "leave_home"`。

### 10.7 动态文本用状态表

```json
"state_tables": {
  "door_text": [
	{"if": [["bool", "has_key", "==", false]], "text": "门锁着。"},
	{"if": [["bool", "has_key", "==", true]], "text": "你握住了钥匙。"},
	{"default": "一扇旧木门。"}
  ]
}
```

交互图里用 `show_text.table: "door_text"`，或 `literal → get_state_text.table → show_text.text`。

### 10.8 复用文本逻辑用函数

`functions.describe` 就是“按状态表取文本”的复用封装。新函数按同样结构加：

- `inputs` / `outputs` 定义引脚；
- `graph` 里用 `function_entry` 和 `function_return`；
- 调用方用 `function_call`，按输入名连数据线。

---

## 11. 已知限制与注意事项

1. **节点级 `if` 当前不生效**：对话节点可以写 `if`，`parse_dialogue` 也会解析，但运行时不据此跳过节点。需要分支请用「选项」「等待分支」或「探索出口」。
2. **对话编辑器的 `set` 仍是手输**：变量下拉已用于物品/状态页；对话节点 `set` 目前要自己写数组。
3. **物件模式的 `play_dialogue` / `unlock_hotspot` 没有专用按钮**：可以编辑「动作 JSON」文本，或改用交互图模式。
4. **状态表仍在交互文件里**：`state_tables` 不在 `Text/States/`，不要找错文件。
5. **`unlocked` 条件**：普通对话/等待分支编辑器不提供；探索出口编辑器提供，并由房间提供解锁上下文。
6. **等待分支的“已满足即跳过”**：进入等待节点时 bool 已为 true 会立即跳转；需要“本次点击”语义时先重置 bool。
7. **自动探索没有“结束探索”按钮**：出口按“假 → 真”的变化触发；进入时已满足的带条件出口不会重播。
8. **自动探索的 `default_link` 是可选的**：只用于旧的主动结算 API；常规玩法请用热点动作或转场收束。
9. **`target_type = scene / both`** 的真实切场景已由 `tests/test_scene_switch_real.gd` 覆盖；淡入淡出与过渡文字仍需进游戏手动验收。
10. **转场数组顺序就是优先级**：同一个 `from` 有多条转场时，`SceneDirector` 取第一条 `if` 成立的。
11. **`DialogueName` 必须全局唯一**：重命名节点后记得检查所有 `links` / `success` / `failure` / `transition` 引用。

---

## 12. 字段速查

### 对话节点

```json
{
  "Scene": "home",
  "DialogueName": "home.001",
  "attributes": {"name": "七夏", "pid": 2, "avatar": ""},
  "content": "台词",
  "links": "home.002",
  "choices": [],
  "set": [],
  "check": {},
  "wait": {"branches": []},
  "transition": "",
  "ending": {},
  "_editor": {"pos": [0, 0]}
}
```

### 选项

```json
{
  "text": "选项文字",
  "links": "home.003",
  "if": [],
  "set": [],
  "check": {},
  "transition": ""
}
```

### 热点

```json
{
  "label": "抽屉",
  "mode": "object",
  "description": "悬停描述",
  "content": "点击正文",
  "initially_hidden": false,
  "unlocked_text": "抽屉",
  "states": [],
  "graph": {"nodes": [], "edges": []}
}
```

### 物件状态行

```json
{
  "if": [["bool", "opened", "==", false]],
  "text": "文本",
  "actions": []
}
```

或：

```json
{"default": true, "text": "兜底文本", "actions": []}
```

### 交互图节点

```json
{"id": "n1", "type": "show_text", "pos": [320, 0], "table": "table_id", "text": ""}
```

### 交互图连线

```json
{"from": "n1", "from_pin": "exec", "to": "n2", "to_pin": "exec"}
```

### 状态变量

```json
{"name": "flag_name", "type": "bool", "default": false, "description": ""}
```

### 场景

```json
{
  "scene_id": "scene_id",
  "name": "显示名",
  "path": "res://Scene/xxx.tscn",
  "entry_dialogue_id": "scene.001",
  "files": {
	"dialogue": "res://Text/xxx.json",
	"interactions": "res://Text/xxx_interactions.json",
	"states": "res://Text/States/xxx.json"
  },
  "pos": [0, 0],
  "notes": ""
}
```

### 转场

```json
{
  "transition_id": "leave",
  "from": "scene_a",
  "to": "scene_b",
  "label": "",
  "target_type": "chapter",
  "target_scene_path": "",
  "entry_dialogue_id": "",
  "transition_text": "",
  "if": []
}
```
