# 通用场景跳转系统 · 现状审查与兼容设计

> 日期：2026-12-03
> 范围：`SceneDirector`、`tutorial_home`、`Main`、`InteractionRunner`、`mainpanle`、`Scenes.json`、门交互配置
> 目标：为 P0 审查、P1 数据模型、P2 TransitionController 提供落地依据；对话编辑器作为第一优先配置入口。
> 状态：P1-P7 已实现（2026-12-03，见 `docs/plans/2026-12-03-transition-system.md`）。

---

## 1. 当前实际跳转链路

### 1.1 主场景启动（3D → 2D 教程）

```
Scene/main.tscn (use_scene_flow = true)
  → Main.gd 创建 SceneDirector
  → SceneDirector.load_scenes(Text/Scenes.json)
  → start() 读取 __start__ 的第一条 transition
  → _enter_scene(accidental_home)
      GameState.apply_state_defaults(...)
      scene.path = res://Scene/tutorial_home.tscn
      → 写入静态 pending_scene_id / pending_entry
      → get_tree().change_scene_to_file(tutorial_home.tscn)
```

`tutorial_home._ready()` 使用 `NarrativeSceneDirector.consume_pending()` 拿到入口对话并播放。

### 1.2 门的章节跳转（当前写死）

```
点击门
  → tutorial_home._on_hotspot("door")
  → InteractionRunner 物件模式匹配 door.states
  → 默认状态 actions:
       play_dialogue("")   // 空入口，立即 resume
       leave_scene
  → InteractionRunner 发出 leave_scene 信号
  → tutorial_home._on_runner_leave()
  → tutorial_home._leave_home()（Dode/tutorial_home.gd:525）
       设置 home_tutorial_done
       淡出、显示 meta.door_transition_text
       隐藏房间/描述/提示/技能面板
       加载 meta.story_path → Text/Accidental discharge of firearms.json
       从 Accidental.001 开始
       淡入
```

关键点：

- 门没有调用 `SceneDirector`；
- 没有使用 `Scenes.json` 的 `transitions[]`；
- 没有使用 `Scenes.json` 的 `Accidental` 场景记录；
- 目标文件、入口、过渡文字都来自 `tutorial_home_interactions.json` 的 `meta`，或写死在脚本里。

### 1.3 剧情结局的 next_scene

`Accidental discharge of firearms.json` 最后一条有：

```json
"ending": { "id": "accidental_tbc", "next_scene": "res://Scene/main.tscn" }
```

但 `mainpanle.gd`：

```gdscript
const AUTO_NEXT_SCENE: bool = false
```

所以当前不会自动切换回 `main.tscn`。

### 1.4 其他现有跳转入口

| 入口 | 现状 |
|---|---|
| `SceneDirector._enter_scene()` | 支持对话文件/入口切换；有 `path` 时切 Godot 场景；不处理条件失败提示 |
| `tutorial_home._leave_home()` | 写死淡出 + 加载 `meta.story_path` + `Accidental.001` |
| `mainpanle._show_ending()` | 仅当 `AUTO_NEXT_SCENE=true` 时调用 `change_scene_to_file(next_scene)` |
| `InteractionRunner.leave_scene` | 只发信号，由场景脚本解释 |
| `mainpanle` 对话 `links` | 只在同一对话文件内跳转 |

---

## 2. 字段兼容设计

### 2.1 `Scenes.json` 的 `transitions[]`

保留现有字段，新增可选字段；旧数据不迁移也能运行。

```json
{
  "transition_id": "leave_home",
  "from": "accidental_home",
  "to": "Accidental",
  "label": "",
  "target_type": "chapter",
  "target_scene_path": "",
  "entry_dialogue_id": "",
  "transition_text": "你推开门，走出了房间。",
  "if": []
}
```

兼容规则：

- `transition_id` 缺失时，运行时生成 `from + "->" + to`，保证旧数据有稳定引用。
- `target_type` 缺失时默认 `chapter`，与当前 `SceneDirector._enter_scene()` 行为一致。
- `target_scene_path` 为空时，不使用场景切换。
- `entry_dialogue_id` 为空时，使用目标剧情场景的 `entry_dialogue_id`。
- `transition_text` 为空时，使用触发方自己的默认文案。
- `SceneDatabase` / `SceneValidator` 需要保留未知字段并做基础校验：
  - `target_type` ∈ `chapter / scene / both`
  - `scene / both` 必须有 `target_scene_path`
  - `chapter / both` 必须有 `to`，且 `to` 必须存在（`__end__` 除外）

### 2.2 对话节点 / 选项

新增可选字段：

```json
{
  "DialogueName": "accidental_home.006",
  "content": "我记得我放在桌子上了",
  "transition": "leave_home"
}
```

选项：

```json
{
  "text": "推门离开",
  "transition": "leave_home"
}
```

兼容规则：

- `transition` 是 `transition_id`，不是文件路径。
- 节点有 `transition` 时：
  - 不显示 `choices`（编辑器禁止同时配置）；
  - 文本播放完毕后触发跳转；
  - 如果跳转失败，继续按 `links` 推进，避免软锁。
- 选项有 `transition` 时：
  - 先执行选项 `set` / `check`；
  - 然后触发跳转，不再走选项 `links`。
- `JsonHelper.parse_dialogue()` 需要把 `transition` 放进解析后的节点字典。
- `mainpanle.gd` 负责在节点/选项时机调用 `TransitionController.request()`。

### 2.3 物品动作

新增动作：

```json
{"type": "change_transition", "transition_id": "leave_home"}
```

- `ActionRegistry` 增加类型和校验；
- `InteractionRunner` 识别后发出 `change_transition` 信号；
- `tutorial_home`（或当前场景）把信号转给 `TransitionController`；
- 门的动作从 `leave_scene` 迁移为 `change_transition`。

---

## 3. 运行时建议

### 3.1 `TransitionController`（P2）

建议做成 autoload（`TransitionController`），职责：

```gdscript
func request(transition_id: String, source: Node = null) -> Dictionary
```

流程：

1. 从 `Text/Scenes.json` 读取转场（带缓存/重载）；
2. 找不到 → 返回 `{ok=false, error="unknown_transition"}`；
3. 检查 `transition.if`（`GameState.evaluate_conditions`）；
4. 校验目标剧情场景 / Godot 场景路径；
5. 防止重复触发（`_transitioning`）；
6. 根据 `target_type` 分发：
   - `chapter`：解析 `to` 场景的 `files.dialogue` + `entry`，让当前对话面板加载并开始；
   - `scene`：`change_scene_to_file(target_scene_path)`；
   - `both`：先写入跨场景 pending（scene_id + entry），再切换 Godot 场景；
7. 发出 `transition_started` / `transition_finished` / `transition_failed` 信号，供场景表现层播放淡入淡出和提示。

### 3.2 对话面板接入

`mainpanle.gd` 是对话编辑器的运行时：

- 节点有 `transition` 且文本/检定结束后调用 `TransitionController.request()`；
- 选项有 `transition` 时在 `_on_choice_selected()` 调用；
- 返回失败时：
  - 节点：继续 `links`；
  - 选项：继续选项 `links`（如果存在），否则结束；
- 成功后由 controller 负责加载新的对话文件/入口，或切换 Godot 场景。

### 3.3 教程场景表现

`tutorial_home.gd` 不再写死目标：

- 监听 `TransitionController.transition_started` → 淡出、隐藏房间、显示 `transition_text`；
- 监听 `transition_finished` → 淡入；
- 删除 `_leave_home()` 里的 `_story_path()` / `Accidental.001` 硬编码；
- 保留 `_leave_home` 的视觉逻辑，改成由 controller 触发。

### 3.4 跨 Godot 场景 pending

复用 `NarrativeSceneDirector.pending_scene_id/pending_entry`，或迁移到 `TransitionController` 的静态 pending：

- `both` / `scene` 切换前写入；
- 新场景 `_ready()` 读取并初始化剧情数据/入口；
- 读取后清空，避免重复播放。

---

## 4. 对话编辑器 UI（第一优先）

### 4.1 节点 Inspector

新增区块：

```
— 场景跳转 —
[选择转场 ▾]   （来自 Scenes.json 的 transition_id）
  目标：Accidental（chapter）
  入口：Accidental.001
  条件：...
[移除跳转]
```

- 下拉列表由 `Scenes.json` 动态读取；
- 目标类型、目标场景、入口、条件、过渡文字只读预览（真正配置在场景管理器的转场编辑里）；
- 节点与 `choices` 互斥；配置跳转时提示会禁用选项。

### 4.2 选项 Inspector

每个选项增加同样的转场下拉：

- 与 `links` 互斥（有 transition 时忽略 links）；
- 保留条件编辑器（选项 `if`）。

### 4.3 场景管理器

在现有转场编辑面板补齐：

- `transition_id`
- `target_type`
- `target_scene_path`（FileDialog / 下拉）
- `entry_dialogue_id`
- `transition_text`
- `if`

目标章节从场景列表下拉选择，不能手输不存在的 ID。

### 4.4 物品编辑器

`ActionRegistry` 增加 `change_transition`，结构化 UI：

```
动作类型：切换场景
转场 ID：[leave_home ▾]
```

不重复填写目标章节/场景/入口。

---

## 5. 建议实施顺序（对话编辑器优先）

### P0（已完成本次审查）

- 当前链路、字段兼容、运行时接口、UI 入口已明确。

### P1：转场数据模型（已实现）

- 扩展 `Scenes.json` transitions（兼容旧字段）；
- 增加 `transition_id` / `target_type` / `target_scene_path` / `entry_dialogue_id` / `transition_text`；
- 更新 `SceneDatabase` / `SceneValidator` / 场景管理器测试。

### P2：TransitionController（先只做 chapter）（已实现）

- 读取 Scenes.json；
- 检查 transition.if；
- chapter 跳转：加载目标场景对话文件 + 入口；
- 失败返回原因；
- 单元测试。

### P3：对话编辑器接入（已实现）

- 节点 / 选项增加 `transition` 字段；
- 对话编辑器增加转场下拉；
- `mainpanle` 在节点播完/选项选择后调用 controller；
- 测试：成功跳转、条件不满足、目标不存在、无转场配置。

### P4：迁移门（已实现）

- `door` 的 `leave_scene` 改为 `change_transition` + `leave_home`（物件动作与图节点都已迁移）；
- `tutorial_home._run_transition()` 保留淡出/过渡文字表现，然后调用
  `TransitionController.request()` 解析目标文件/入口（不再使用 `_story_path()` / `Accidental.001` 硬编码）；
- 旧 `leave_scene` 仍兼容，场景脚本会把它视为 `leave_home`；
- 已验证门流程：`leave_home` 加载 `Accidental discharge of firearms.json` 并从 `Accidental.001` 开始。

### P5：scene / both（已实现）

- `TransitionController.request()` 支持 `chapter / scene / both`：
  `scene` 直接 `change_scene_to_file(target_scene_path)`；`both` 先写
  `NarrativeSceneDirector.pending_scene_id / pending_entry` 再切场景；
- `SceneValidator` 对 `scene / both` 校验 `target_scene_path` 必填且文件存在，
  `chapter / both` 要求 `to` 可解析；`scene` 允许 `to` 为空；
- 失败原因新增 `missing_target_scene` / `target_scene_file_missing` / `scene_change_failed`；
- 测试用可注入的 `scene_changer` 验证切换路径和 pending，教程场景继续用
  `consume_pending()` 接收入口（重入链路已有测试覆盖）。

### P6：物品编辑器和其他触发（已实现）

- 物品页：状态动作增加 `change_transition` 的结构化转场下拉与「＋ 追加场景切换动作」；
  交互图 `change_transition` 节点 Inspector 也改为转场下拉；`InteractionValidator` 校验缺失 ID；
- NPC：`NPCInteract.transition_id` 非空时 `interact()` 直接执行转场；
- 区域触发：新增 `Sctipt/Transition/TransitionTrigger.gd`（Area3D），
  支持 `one_shot` 与对话中忽略；
- 对话结束自动跳转：结局 `ending.transition` 在横幅出现后调用 controller，
  成功后隐藏横幅进入下一章节。

### P7：完整兼容性测试与文档（已实现）

- 新增 `tests/test_transition_compat.gd`：旧转场（无 ID/无 target_type）执行、
  旧对话字段缺省、旧 `leave_scene` 兼容、真实 Scenes.json ID 唯一性与校验、
  真实对话/交互数据引用完整性、SceneDirector 读取真实数据、编辑器节点类型；
- `docs/DATA_MAP.md` 补齐 `chapter / scene / both`、pending、结局跳转、
  物品页转场下拉、NPC/区域触发器与验证入口。

---

## 6. 待确认

1. 节点跳转时机：文本播放完自动跳，还是等玩家按一次继续再跳？
   - 建议：自动跳（过渡文字由 controller/场景层负责），避免多一次输入。
2. 跳转失败（条件不满足/目标不存在）时：
   - 节点：继续 `links`；
   - 选项：继续选项 `links` 或结束；
   - 是否在对话框显示失败提示？
3. `transition_id` 是否必须全局唯一？建议是。
4. 对话编辑器的转场下拉是否允许“+ 新建转场”直接创建，还是必须先去场景管理器创建？
   - 建议第一版只允许选择已有转场，避免两个编辑器同时写 Scenes.json。
5. `both` 类型切换 Godot 场景后，目标场景如何接收 pending 入口？
   - 建议复用 `NarrativeSceneDirector.consume_pending()`，后续再迁到 `TransitionController`。

---

## 7. 兼容性测试覆盖（P7）

| 测试 | 覆盖 |
|---|---|
| `tests/test_transition_controller.gd` | 章节跳转、条件失败、未知转场、scene/both、pending、失败原因 |
| `tests/test_dialogue_transition.gd` | 节点/选项/结局 `transition`、失败继续 `links` |
| `tests/test_transition_trigger.gd` | Area3D 触发器、one_shot、目标缺失 |
| `tests/test_transition_compat.gd` | 旧数据回退、真实数据引用完整性、SceneDirector 兼容 |
| `tests/test_scene_database.gd` / `test_scene_validator.gd` | 转场字段、`target_type`、场景路径校验 |
| `tests/test_action_registry.gd` / `test_interaction_runner.gd` | `change_transition` 动作校验与执行 |
| `tests/test_tutorial_home.gd` | 门经 `TransitionController` 进入 Accidental |

运行方式：

```bash
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --path "D:/Project/GodotProject/3D" \
  --script res://tests/run_tests.gd
```

预期：`checks=643 failures=0` 与 `ALL TESTS PASSED`（数量随测试增加而变化）。
