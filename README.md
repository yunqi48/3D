# CoC 7e 叙事项目

一个基于 **Godot 4.8** 的克苏鲁的呼唤 7e 视觉小说 / 叙事原型，包含：

- CoC 7e 角色卡、创建、d100 检定与技能值
- 对话图、场景交互图、状态变量、场景转场
- 场景管理器 + 场景工作区的剧情编辑器
- 全局技能鉴定系统（Tab 技能 HUD、点击/拖动使用、资源消耗）
- 数据和编辑器两套可独立运行的 JSON 管线

当前主场景是 `Scene/main.tscn`，始终由场景流驱动，从 `Text/Scenes.json` 开始节点进入 `Scene/tutorial_home.tscn` 的教程房间。

---

## 环境要求

- **Godot 4.8**（项目 `config/features` 为 `4.8`）
- Windows / macOS / Linux 均可；本项目主要在 Windows 上开发
- 仓库包含编辑器插件：
  - `narrative_editor`：场景管理器 / 工作区 / 技能配置
  - `dialogue_graph`：对话图 + 场景交互图编辑器
  - `character_editor`：调查员角色编辑器
  - `json_editor`：JSON 文件编辑

---

## 快速开始

1. 用 Godot 4.8 打开项目根目录的 `project.godot`。
2. 按 `F5` 运行主场景。
3. 当前场景流会从 `Scenes.json` 开始节点进入 `accidental_home`，加载 `Scene/tutorial_home.tscn`。
4. 剧情编辑入口：
   - **项目 → 工具 → 打开剧情编辑器**
   - **项目 → 工具 → 打开技能配置**
   - 也可以直接运行 `addons/narrative_editor/MainEditor/MainEditor.tscn` 或 `addons/narrative_editor/SkillEditor/SkillEditor.tscn`。

> 工具场景会停用游戏的鼠标捕获并显示指针，不需要先运行游戏。

---

## 操作

| 输入 | 作用 |
|---|---|
| 鼠标左键 | 点击热点、选择选项、拖拽技能 |
| 空格 / 回车 / 手柄 A | 推进对话、确认选项 |
| 按住 Tab | 展开顶部技能栏；松开收起 |
| Esc | 取消技能拖拽 / 关闭当前弹窗 |
| F3 | 打印全部剧情变量 |
| F4 | 开关变量变化日志 |
| F5 | 开关叙事诊断日志 |

房间热点只响应鼠标点击：Tab 不会切换热点，空格不会触发热点。

---

## 运行测试

先注册 `class_name` / autoload（改过脚本或新增资源后建议执行一次）：

```bash
godot --headless --editor --quit --path .
```

再跑全量 headless 测试：

```bash
godot --headless --path . --script res://tests/run_tests.gd
```

Windows 示例（把路径换成自己的 Godot 可执行文件）：

```bash
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --path . --script res://tests/run_tests.gd
```

当前基线：`checks=1173 failures=0`，`ALL TESTS PASSED`。

测试位于 `tests/`，入口是 `tests/run_tests.gd`，分「机制 / 数据契约 / 真实流程」三组；
新增测试需要加入对应的 `MECHANISM_TESTS` / `CONTRACT_TESTS` / `INTEGRATION_TESTS` 数组。

---

## 目录结构

```text
Dode/                          2D 对话面板、教程房间、技能 HUD 等 UI 脚本
Scene/                         Godot 场景（主场景、教程房间、角色、骰子等）
Sctipt/                        运行时脚本
  CoC/                         CoC 7e 规则、骰子、角色卡
  Skills/                      全局技能系统
  SceneInteraction/            交互图解释器
  Transition/                  章节 / 场景转场
  GameState.gd                 全局剧情状态、条件、效果、检定
  SceneDirector.gd             场景流导演
Text/                          JSON 数据
  Scenes.json                  场景、开始/结束节点、转场
  *.json                       对话文件
  tutorial_home_interactions.json  教程热点 / 交互图 / 技能图
  States/                      场景状态变量定义
  GlobalStates.json            全局状态变量定义
  Skills.json                  技能配置
  Characters.json              角色卡与玩家资源
  CoCData.json                 CoC 7e 技能 / 职业数据
addons/                        编辑器插件
  narrative_editor/            场景管理器、工作区、技能配置
  dialogue_graph/              对话图 / 场景交互图
  character_editor/            角色编辑器
  json_editor/                 JSON 编辑器
tests/                         headless 测试
tools/                         命令行工具
docs/                          数据地图、制作指南、设计与实施计划
```

---

## 数据模型

### 场景与转场

`Text/Scenes.json`：

- `start` / `end`：项目级开始、结束节点
- `scenes[]`：场景 ID、显示名、Godot 场景路径、入口对话、关联文件、图坐标、备注
- `transitions[]`：`from` / `to` / `transition_id` / `target_type` / 条件 `if` / 过渡文字

运行时由 `Sctipt/SceneDirector.gd` 和 `Sctipt/Transition/TransitionController.gd` 驱动。

### 对话

`Text/*.json` 是对话节点数组。常用字段：

- `DialogueName`、`Scene`、`attributes`、`content`
- `links`：线性下一句
- `choices`：选项（可带 `if`、`set`、`check`、`transition`）
- `check`：节点检定（成功/失败目标）
- `wait`：等待分支（条件满足自动续接）
- `explore`：自动探索（条件满足立即播放出口对话，播完回到探索）
- `transition`：节点播完后触发转场
- `ending`：结局元数据

### 场景交互

`Text/tutorial_home_interactions.json`：

- `hotspots`：热点，支持 `mode: "object"` 状态列表或 `mode: "graph"` 交互图
- `skill_graphs`：技能图（顶层默认图，或挂在热点下的目标图）
- `functions`：交互图函数（可选能力；当前真实数据没有）
- `state_tables`：条件 → 文本状态表（交互图展示表；当前真实数据没有）
- `meta`：目标、提示、对话路径等场景脚本配置

运行时由 `Sctipt/SceneInteraction/InteractionRunner.gd` 解释执行。

### 状态变量

- `Text/GlobalStates.json`：全局变量定义
- `Text/States/<scene_id>.json`：场景变量定义

变量定义只描述类型和默认值；运行时值保存在 `GameState.vars`。

### 技能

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
      "mode": "instant",
      "target_kinds": [],
      "cost": {"resource": "MP", "amount": 1},
      "interaction": {"default_graph": "skill_listen_default"}
    }
  }
}
```

- `mode: "drag"`：拖到合法目标后执行
- `mode: "instant"`：点击立即执行，使用 `default_graph`
- `cost.resource` 指向角色卡资源（如 `MP`）
- 技能值来自 `Text/Characters.json` 的 `sheet.skills`，未配置时回退到 `Text/CoCData.json`

技能结果由 `InteractionRunner` 执行；技能图里的 `skill_check` 节点走统一的全局检定结果卡。

### 角色卡与资源

`Text/Characters.json` 中玩家角色：

- `sheet.characteristics`：STR/CON/SIZ/DEX/APP/INT/POW/EDU
- `sheet.skills`：技能覆盖值
- `sheet.resources`：当前资源，如 `{"MP": 12}`
- 没有 `resources` 时，HP/MP/SAN 回退到派生值，LUCK 回退到 `luck`

资源可以通过「项目 → 工具 → 打开技能配置」编辑。

---

## 运行时架构

Autoload（`project.godot`）：

| 名称 | 作用 |
|---|---|
| `GameState` | 剧情变量、条件、效果、d100 检定、角色卡注入 |
| `InputManager` | Tab / 推进 / 指针 / 输入动作统一入口 |
| `Debug` | F3/F4/F5 调试与叙事日志 |
| `TransitionController` | 章节 / Godot 场景切换 |
| `SkillManager` | 全局技能状态机、资源、目标注册、唯一检定结果卡 |

主要数据流：

```text
Scenes.json
   ↓
SceneDirector / TransitionController
   ↓
DialoguePanel（mainpanle.tscn）
   ↓ 节点 check / wait / explore / transition / ending
GameState / InteractionRunner / SkillManager
   ↓
Text/*.json、Text/States/*.json、Text/Characters.json
```

技能流：

```text
Tab（InputManager）
   ↓
SkillToolbar
   ↓ request_execute(skill, target)
SkillManager（状态机 / 资源检查 / 扣除）
   ↓
SkillExecutor
   ↓
InteractionRunner（skill_graphs）
   ↓
show_text / skill_check / play_dialogue / set_flag / transition
```

---

## 剧情编辑器

入口：**项目 → 工具 → 打开剧情编辑器**。

- **场景管理器**：场景列表、场景关系图、转场、校验、迁移
- **场景工作区**：
  - **对话**：对话图、条件、等待、探索、设置、检定、结局
  - **物品**：热点物件模式 / 交互图模式、状态、动作、技能检定
  - **状态**：变量定义、默认值、引用分析、校验
- **技能配置**：独立入口，也可从场景管理器工具栏打开

技能配置编辑器可以维护：

- 技能列表、显示名、`drag` / `instant`
- 目标类型、消耗资源、消耗数量、默认技能图
- 玩家 HP / MP / SAN / LUCK 及自定义资源

> 技能图内容（节点/连线）目前仍在交互 JSON 的 `skill_graphs` 中维护；技能配置编辑器负责技能本身和资源。

更详细的数据规则：

- `docs/JSON_AUTHORING_GUIDE.md`：面向 JSON 作者的字段、行为、常见做法
- `docs/DATA_MAP.md`：数据文件、运行时模块、信号和限制
- `docs/plans/`：编辑器、状态系统、转场、技能系统的设计与实施计划

---

## 当前状态与已知限制

这是一个持续开发中的原型，不是完整游戏。

- 主 3D 场景较简；当前主要可玩内容是 `tutorial_home` 的 2D 调查房间。
- 技能图内容仍需手写 JSON；技能配置编辑器只维护技能、资源和默认图 ID。
- 角色资源运行时通过 `CharacterDB.save_runtime()` 写入 `user://character_state.json`；
  `res://Text/Characters.json` 保留为作者默认数据，编辑器保存仍写回该文件。
- `state_tables` 是交互图展示表，归属交互文件；`Text/States/` 只放变量定义。
- Bunker 数据（`Text/Text.json`、`Text/States/Bunker.json`）保留为归档，不参与当前场景流。
- 目录名 `Sctipt/`、`Dode/` 为历史命名，暂未整理。
- 仓库暂未包含 `LICENSE` 文件；如需开源请补充许可证。

---

## 开发约定

- 改 JSON 数据后先跑一次 headless editor，让 Godot 完成导入/类注册。
- 提交前运行全量测试，保证 `ALL TESTS PASSED`。
- 新增运行时脚本/测试后，把测试加入 `tests/run_tests.gd` 的 `TESTS` 数组。
- 编辑器插件只在 Godot 编辑器内加载；工具场景会停用 `InputManager` 的鼠标捕获。
- 提交信息使用现有风格：`feat:`、`fix:`、`docs:`、`test:`、`chore:`。
