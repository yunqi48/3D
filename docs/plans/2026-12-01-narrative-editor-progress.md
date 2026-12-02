# 剧情编辑器重构进度（M1 / M2）

> 目标：把原对话图编辑器与场景交互编辑器，收拢为「场景管理器 + 场景工作区」两层架构。
> 当前分支：`feature/coc-character-system`。旧 `dialogue_graph` 插件保持启用，运行时未改动。

## 已完成

### M1：主窗口与路由

- 新插件 `addons/narrative_editor`，菜单：项目 → 工具 → 打开剧情编辑器。
- `MainEditor` + `EditorRouter`：第一层场景管理器 ⇄ 第二层场景工作区。
- 两个页面只实例化一次，切换用 `visible`，页面状态自然保留。
- 返回前检查工作区未保存状态（`SceneWorkspace.has_unsaved_changes()`）。
- 工作区已有「对话 / 物品 / 状态」三个占位标签页。

### 运行时场景导演（可选启用）

- `Sctipt/SceneDirector.gd`：读取 `Text/Scenes.json`，把开始节点、场景转场、结束节点接入 `Mainpanle`。
- `Sctipt/Main.gd` 新增：
  - `use_scene_flow` 开关，默认 **false**，保持现有 `Bunker.001` 入口。
  - `scenes_path`，默认 `res://Text/Scenes.json`。
- 启用后：
  - 从 `__start__` 的出向转场进入第一个场景。
  - 用场景的 `files.dialogue` 加载对话文件，用 `entry_dialogue_id` 开始。
  - `dialogue_finished` 时按当前场景的出向转场进入下一个场景或结束。
  - 转场条件用 `GameState.evaluate_conditions` 判断。
- 带 `path` 的叙述场景会切换 Godot 场景：
  - `SceneDirector` 把 `scene_id` / `entry_dialogue_id` 写入静态 pending；
  - 调用 `change_scene_to_file(path)`；
  - 新场景（如 `tutorial_home.tscn`）在 `_ready` 中用 `NarrativeSceneDirector.consume_pending()` 取走入口并开始对话。
- 没有 `path` 的场景仍只切换对话文件，不切换 Godot 场景。
- 当前限制：
  - 结局节点（`ending`）仍视为终点，不自动继续场景流。
  - 2D 场景切换是单向的；切到 `tutorial_home.tscn` 后，暂时没有自动返回 `Scene/main.tscn` 的流程。
- **注意**：当前 `Scenes.json` 的流程是 `开始 → accidental_home → Accidental → 结束`，Bunker 未接入；启用场景流前请先在场景管理器整理转场。

### 场景开始 / 结束节点

- `Scenes.json` 新增项目级 `start` / `end` 节点：
  - 开始节点只有出口；结束节点只有入口。
  - 开始节点带 `text` 字段，作为主场景开始文本，当前为空，可在 Inspector 编辑。
  - 结束节点只作流程终点，不带结局元数据。
- 场景图显示顺序：开始 → 场景 → 结束。
- 场景 Inspector 支持：
  - 开始节点：编辑开始文本
  - 结束节点：查看入向转场
- 规则：
  - 开始节点不能有入口转场
  - 结束节点不能有出口转场
  - 开始/结束节点不能进入工作区、不能删除
- 校验器新增 `missing_start` / `missing_end` / `start_has_entrance` / `end_has_exit`。

### M6：数据迁移与系统测试

- `MigrationService`：
  - 迁移前备份到 `Text/Backups/<时间戳>/`，并生成 `report.md`。
  - 补齐 `Scenes.json` 缺失场景。
  - 为场景补齐 `files.states` 路径。
  - 从对话/交互文件导入缺失变量并保存状态文件。
  - `runtime_check()` 用运行时实际使用的 `JsonHelper` 重新读取所有对话/交互文件，检查入口和文件有效性。
- 兼容迁移策略：**不拆现有对话文件**，每个场景继续引用现有对话 JSON；运行时零改动。
- 命令行迁移工具：`tools/migrate_narrative.gd`
  - 演练：`godot --headless --path . --script res://tools/migrate_narrative.gd`
  - 执行：加 `-- --apply`
- 场景管理器工具栏新增「迁移检查」「执行迁移」；执行前有确认框，完成后显示备份路径和问题列表。
- 已实际执行一次迁移：备份目录 `Text/Backups/2026-12-01T15-25-46`，报告 0 问题、0 新增。
- `Text/Backups/` 已加入 `.gitignore`。

### M5：统一管理服务

- `JsonService`：物品编辑器也接入无损读写；`JsonService` 增加 `parse/stringify` 供快照使用。
- `HistoryManager`：轻量快照历史；物品/状态使用，对话继续用 Godot `UndoRedo`。
- 工作区顶部撤销/重做按当前标签页分发；各编辑器历史变化会刷新按钮状态。
- 快捷键：`Ctrl+S` 保存当前场景；`Ctrl+Z / Ctrl+Y / Ctrl+Shift+Z` 按当前标签页撤销/重做。
- `ValidationService`：汇总场景 / 对话 / 物品 / 状态校验结果。
- 工作区工具栏「校验全部」：弹窗统一显示四类问题，点击可切到对应标签页并定位节点/热点/变量。
- `InteractionValidator`：节点 ID、类型、连线目标、事件节点、条件格式基础校验。
- 关闭窗口时检查未保存修改；返回场景管理器仍由 Router 检查工作区。
- 场景管理器也纳入未保存检查（`Scenes.json`）。

### M4：状态编辑器

- `States.json` 策略：只存变量定义与默认值；运行时值仍归 `GameState`。
- 项目级 `Text/GlobalStates.json`，场景级 `Text/States/<scene_id>.json`；`Scenes.json` 的 `files.states` 指向场景文件。
- `StateDatabase`：全局/场景变量增删、默认值、保存、引用扫描、从现有对话/交互导入缺失变量。
- `StateValidator`：空名、重复、跨作用域同名、非法类型、默认值类型、未定义引用、引用类型冲突。
- 工作区「状态」标签页：
  - 全局/场景变量列表
  - 变量 Inspector（类型、默认值、说明）
  - 引用分析（读取/写入位置、使用类型）
  - 校验结果，可点击定位变量
- 统一 `NarrativeConditionEditor`，供场景转场、交互编辑器、对话编辑器使用；对话条件允许 `flag/num/str/skill/stat`，交互/状态允许 `unlocked`。
- 状态表（条件 → 文本）仍留在「物品」标签页底部编辑。

### 物品编辑器补充（2026-12-02）

- 物件 Inspector 支持 `requires_skill`（需要技能）、`initially_hidden`（技能成功前隐藏）、`unlocked_text`（解锁后按钮文字），与运行时 `tutorial_home.gd` 对齐。
- 物件状态动作新增 `skill_check`：成功/失败分支分别执行 `success` / `failure` 动作数组，运行时 `InteractionRunner` 同步支持；编辑器提供技能下拉（读取 `Text/CoCData.json` 的 97 个技能）与难度下拉（常规/困难/极难）。
- 「状态」标签页变量名可编辑（重命名不会自动改写对话/交互里的旧引用）。
- 运行时进入场景时读取 `GlobalStates.json` + `Text/States/<scene_id>.json` 的默认值补齐 `GameState.vars`，使 `flag == false` 这类条件真正成立。

### M3：场景工作区

- `SceneContext`：当前场景 ID、名称、入口对话、对话/交互/状态文件路径。
- 工作区三个标签页：
  - **对话**：继承旧对话图编辑器核心，去掉文件管理/场景交互页签，由 SceneContext 提供文件路径。
  - **物品**：复用旧场景交互编辑器，隐藏其自带路径栏，由 SceneContext 提供交互文件。
  - **状态**：阶段四占位。
- 顶部工具栏：保存、撤销、重做；撤销/重做当前只作用于对话标签页。
- 返回场景管理器前，Router 检查对话/物品两个编辑器的未保存状态。
- 切换标签页不销毁编辑器实例，未保存数据保留。
- 对话数据策略采用方案 A：每个场景关联一个对话 JSON，编辑器编辑整个文件，运行时仍读原文件。
- `accidental_home` 已映射到 `Text/tutorial_home_interactions.json` 和 `Scene/tutorial_home.tscn`。

### M2：场景管理器

- 项目级数据文件 `Text/Scenes.json`。
- `SceneDatabase`：场景增删、转场增删、依赖检查、坐标、从对话 JSON 补齐缺失场景。
- `SceneGraphView` + `SceneNode`：场景关系图，拖线建立转场。
- `SceneInspector`：场景属性、关联文件、备注、出向转场、转场条件（复用旧 ConditionEditor）。
- 双击场景节点/列表进入工作区。
- `SceneValidator`：场景 ID、入口对话、对话文件、转场目标、自环等校验，错误可定位。
- 场景节点支持拖动，位置写回 `Scenes.json` 的 `pos`。
- 保存使用无损 `JsonService`（复用旧 `json_io.gd`），`Scenes.json` 已验证字节级往返一致。

## 目录

```
addons/narrative_editor/
  plugin.cfg / plugin.gd
  MainEditor/
    MainEditor.tscn / MainEditor.gd
    EditorRouter.gd
  SceneEditor/
    SceneEditor.tscn / SceneEditor.gd
    SceneGraphView.gd
    SceneNode.gd
    SceneInspector.gd
  SceneWorkspace/
    SceneWorkspace.tscn / SceneWorkspace.gd
    DialogueEditor/
      DialogueEditor.tscn / DialogueEditor.gd
    StateEditor/
      StateEditor.gd
  Shared/
    ConditionEditor.gd
  Core/
    SceneDatabase.gd
    SceneValidator.gd
    JsonService.gd
    SceneContext.gd
    StateDatabase.gd
    StateValidator.gd
    HistoryManager.gd
    InteractionValidator.gd
    ValidationService.gd
    MigrationService.gd
tools/
  migrate_narrative.gd
Sctipt/
  SceneDirector.gd
  Main.gd（use_scene_flow 开关）
Text/
  GlobalStates.json
  States/
    Bunker.json
    Accidental.json
    accidental_home.json
```

## Scenes.json 数据契约

```json
{
  "version": 1,
  "start": {
    "scene_id": "__start__",
    "name": "开始",
    "kind": "start",
    "text": "",
    "pos": [-360, 0]
  },
  "end": {
    "scene_id": "__end__",
    "name": "结束",
    "kind": "end",
    "text": "",
    "pos": [1080, 0]
  },
  "scenes": [
    {
      "scene_id": "Bunker",
      "name": "Bunker",
      "path": "",
      "entry_dialogue_id": "Bunker.001",
      "files": {
        "dialogue": "res://Text/Text.json",
        "interactions": "",
        "states": ""
      },
      "pos": [0, 0],
      "notes": ""
    }
  ],
  "transitions": [
    { "from": "Bunker", "to": "Accidental", "label": "", "if": [] }
  ]
}
```

约定：

- `scene_id` 是稳定 ID，不依赖数组下标；当前阶段只读。
- `entry_dialogue_id` 是对话节点 `DialogueName`，不是数组下标。
- 场景转场 `from/to` 只引用 `scene_id`；对话内部 `links` 只引用 `DialogueName`，两者不混用。
- `transitions[].if` 与对话条件结构一致，后续由统一 ConditionEditor 编辑。

## 当前验证

```bash
"D:/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
  --headless --path "D:/Project/GodotProject/3D" --script res://tests/run_tests.gd
```

结果：`checks=484 failures=0`，`ALL TESTS PASSED`。

新增测试：

- `tests/test_editor_router.gd`
- `tests/test_scene_database.gd`
- `tests/test_scene_validator.gd`
- `tests/test_scene_editor.gd`
- `tests/test_scene_context.gd`
- `tests/test_dialogue_editor_tab.gd`
- `tests/test_scene_workspace.gd`
- `tests/test_state_database.gd`
- `tests/test_state_validator.gd`
- `tests/test_state_editor.gd`
- `tests/test_history_manager.gd`
- `tests/test_interaction_validator.gd`
- `tests/test_validation_service.gd`
- `tests/test_migration_service.gd`
- `tests/test_scene_director.gd`

> 新增 `class_name` 后需先跑一次 `godot --headless --editor --quit` 让 Godot 注册全局类，再跑 headless 测试。

## 决策记录

已定：

- 对话数据采用方案 A：每个场景关联一个现有对话 JSON，工作区编辑整个文件，运行时零改动。
- 工作区通过 `SceneContext` 获取当前场景及其文件路径，不直接读取 `Scenes.json`。
- `States.json` 只存变量定义与默认值；运行值归 `GameState`，`state_tables` 暂留交互文件。
- 统一条件类型词表：`flag / num / str / skill / stat / unlocked`；其中 `skill/stat` 读角色卡，`unlocked` 只用于场景交互。

待定：

- 阶段六是否把多场景共用的对话文件拆开，或新增多文件加载器。
- 是否把 `state_tables` 从交互文件迁入状态数据。

## M1–M6 完成状态

- M1 主窗口与路由
- M2 场景管理器
- M3 场景工作区（对话/物品）
- M4 状态编辑器 + 统一条件编辑器
- M5 统一 IO / 历史 / 校验 / 保存 / 快捷键
- M6 迁移工具 + 备份 + 运行时兼容检查

数据迁移采用兼容策略：**不拆现有对话文件**，运行时继续读取原文件；场景转场、场景入口和状态默认值目前仍是编辑器数据，尚未接入游戏流程。

## 后续可选工作

- 拆分多场景共用的对话文件，或新增多文件加载器。
- 把 `state_tables` 从交互文件迁入状态数据。
- 场景转场和 `entry_dialogue_id` 接入游戏流程。
- 场景层面校验错误自动跳回场景管理器定位。
- 变量重命名与引用批量更新。
- 运行时预览 / 在编辑器内试跑当前场景。

## 已知限制（M6 结束）

- 一个场景仍对应一个完整对话 JSON；若多个场景共用同一文件，编辑内容会共享。
- 状态表（条件 → 文本）仍在物品标签页编辑。
- 物品编辑器首次保存会把文件排版从 2 空格转换为 Tab。
- 场景转场、场景入口、状态默认值未接入游戏运行时。
- 场景层面的校验错误在「校验全部」中只提示，不自动跳回场景管理器定位。
