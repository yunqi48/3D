# 克苏鲁的呼唤 7e 人物系统实施计划

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** 把现有 `pid/name/color/avatar` 角色表升级为 CoC 7e 调查员系统：角色卡、创建流程、d100 技能检定，并让检定结果通过现有对话条件系统驱动剧情分支。

**Architecture:** 纯逻辑与表现分离。`Sctipt/CoC/` 下的 `RefCounted` 类负责骰子、规则、角色卡和创建流程，不依赖场景树，可 headless 测试；`CharacterDB` 继续作为 `Text/Characters.json` 的唯一入口，角色数据以内嵌 `sheet` 字段扩展；`GameState` 新增 `skill` / `stat` 条件和 `check` 效果，把检定结果写成普通变量，现有 `if` / `set` 对话系统零改动即可分支；表现层先在对话面板弹结果卡，3D 骰子以后接同一个 `check_resolved` 信号。

**Tech Stack:** Godot 4.7.2（GDScript）、JSON、headless `SceneTree` 测试（仓库现有自写断言框架）。

**状态：** 已实现（2026-11-19，分支 `feature/coc-character-system`）。当前 headless 测试 **206 checks / 0 failures**。实际实现与原始计划的差异、以及最终使用方法见 §0.1 与 §10。

> 实现后的最终检定形态：**节点级 `check` = 被动检定，选项级 `check` = 主动检定**，两者都有 `success` / `failure` 两个出口。原始计划里 `GameState` 的 `["check", ...]` 效果作为兼容旧数据的简写保留，不再是对话作者的主要配置方式。

---

## 0. 现状与依据（已验证）

| 事实 | 依据 |
|---|---|
| 角色表只有 `pid / name / color / avatar`，静态类 `CharacterDB` 读取 `Text/Characters.json` | `Sctipt/CharacterDB.gd:3-32` |
| 角色编辑器手写 UI、保留未知字段、保存前校验 pid 唯一/名字非空 | `addons/character_editor/character_editor.gd:205-216, 262-280` |
| 对话条件支持 `flag/num/str`，效果支持 `set/add/toggle` | `Sctipt/GameState.gd:30-67, 73-94` |
| 节点级 `set` 在显示台词前执行；选项 `if` 在生成选项时求值 | `Dode/mainpanle.gd:181-182, 270, 309` |
| 对话图编辑器已可视化编辑 `set` 和 `if` | `addons/dialogue_graph/dialogue_editor.gd:831-981, 990-1090` |
| 测试入口是 `tests/run_tests.gd`，从 `TESTS` 数组加载测试脚本 | `tests/run_tests.gd:3-9` |
| Godot 可执行文件与测试命令可用 | 已验证 83 checks / 0 failures |
| 规则书分栏版已生成，可检索 | `Downloads/克苏鲁的呼唤第七版守秘人规则书 Version1907 (分栏版).md` |

**现有测试命令（Git Bash）：**

```bash
GODOT="/d/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe"
"$GODOT" --headless --path . --script res://tests/run_tests.gd
```

预期：`checks=<N> failures=0`、`ALL TESTS PASSED`。

> 新增带 `class_name` 的脚本后，先跑一次编辑器扫描再跑测试，否则 headless 可能找不到全局类：
>
> ```bash
> "$GODOT" --headless --path . --editor --quit
> ```

---

## 0.1 实现进度（2026-11-19）

| 任务 | 状态 | 实际落点 / 偏差 |
|---|---|---|
| 1 规则数据 | ✅ | `Text/CoCData.json`：**97 个技能键 + 28 个职业**（不是子集） |
| 2 d100 / 奖励惩罚骰 | ✅ | `Sctipt/CoC/CoCDice.gd` |
| 3 成功等级 / 难度 / 大失败 | ✅ | `Sctipt/CoC/CoCRules.gd` |
| 4 派生值 / DB / MOV | ✅ | `CoCRules.derived()`、`db_build()` |
| 5 年龄调整 | ✅ | `CoCRules.apply_age()`；15–19 幸运双掷由向导处理 |
| 6 角色卡包装 | ✅ | `Sctipt/CoC/CharacterSheet.gd`；信用评级走 `credit_rating` 字段 |
| 7 创建预算 | ✅ | `Sctipt/CoC/CharacterCreation.gd` |
| 8 CharacterDB | ✅ | 新增 `active()` / `active_sheet()` / `sheet_for()`；保存时校验 sheet 与玩家唯一性 |
| 9 `skill` / `stat` 条件 | ✅ | `GameState.evaluate_condition()` |
| 10 检定入口 | ✅ | 新增 `GameState.roll_check()` 与 `check_resolved` 信号；旧 `set` 的 `check` 保留兼容 |
| 11 结果卡 | ✅ | `Dode/CheckPopup.gd`，由 `mainpanle.gd` 接入 |
| 12 调查员面板 | ✅ | `addons/character_editor/sheet_panel.gd`；**没有 Tab**，身份字段在上、面板在下 |
| 13 创建向导 | ✅ | `addons/character_editor/creation_wizard.gd`；自动分配技能点，创建后可在面板微调 |
| 14 对话图编辑器 | ✅ | 节点/选项均可配置 `check`；节点显示 `✓成功` / `✗失败` 两个出口 |
| 15 演示与收尾 | ⚠️ 部分 | `Text/DialogueChecksDemo.json`、校验器与测试已完成；**编辑器 UI 的手动验收清单待逐项点过** |

**最终检定设计（覆盖原 Task 10 的效果式写法）：**

```json
"check": {
  "skill": "聆听",
  "difficulty": "regular",
  "bonus": 0,
  "penalty": 0,
  "success": "Scene.success",
  "failure": "Scene.failure"
}
```

- 放在**节点**上 = 被动：台词打完后自动掷。
- 放在**选项**上 = 主动：玩家点选后才掷。
- `success` / `failure` 留空回退到该节点/选项的 `links`。
- 旧的 `"set": [["check", "侦查", "regular", "var"]]` 仍可用，但它只写变量、不自动分支。

---

## 1. 范围与非目标

**首期范围（已确认）：**

- 调查员角色卡：8 项属性 + LUCK、派生值、年龄、职业、信用评级、技能、背景备注。
- 角色创建：掷属性、年龄调整、职业与技能点分配、合法性校验。
- d100 技能检定：常规/困难/极难、奖励骰/惩罚骰、大成功/大失败。
- 对话分支：节点级检定效果 + 选项条件；结果先弹 UI 卡片。
- 完整技能表：规则书第四章的 47 个核心技能 + 50 个专精，共约 97 个技能键。
- 完整职业表：规则书“范例职业”的 28 个职业，含信用区间、点数公式与选择组。

**非目标（本期不做）：**

- 战斗轮、伤害/重伤、理智与疯狂、魔法、追逐。
- NPC/怪物完整数据卡（`sheet` 对 NPC 可选，不强制）。
- 3D 骰子物理动画（只预留 `check_resolved` 信号）。
- 孤注一掷、对抗检定的游戏内 UI（规则类可先实现纯函数，后续接）。
- 运行时技能成长、存档迁移工具。

---

## 2. 关键决策（先定死）

| 决策 | 选择 | 理由 |
|---|---|---|
| 数据真源 | `Text/Characters.json`，每项可选内嵌 `"sheet"` | 不引入第二份角色文件；现有编辑器“保留未知字段”天然兼容 |
| 派生值 | 实时计算，不落盘 | 避免属性改动后 HP/SAN 等漂移 |
| 技能存储 | 存**最终总值**（基础值 + 分配点） | 运行时读取简单；创建向导负责校验分配过程 |
| 基础技能值 | `Text/CoCData.json` | 与角色数据分离，便于补全规则书数据 |
| 动态基础值 | `闪避 = DEX/2`、`母语 = EDU` 在代码里解析 | 不能写死 |
| 检定结果桥接 | `check` 效果写入 `GameState.vars` | 复用现有 `if` / `set`，对话图编辑器只加下拉项 |
| 检定的目标值 | 结果中同时保留 `roll / target / level` | UI 可显示“D100=42 ≤ 60”；分支只依赖 `level` |
| 运行时可变值 | 后续放 `GameState.vars` 存 `user://`，**不写 `res://`** | 导出后 `res://` 只读；本期只做角色卡，不改运行时 HP/SAN |
| 骰子表现 | 先 UI 卡片，后接 3D | 逻辑与表现解耦，3D 只需监听同一信号 |
| 玩家角色 | 角色表加 `"is_player": true`，`CharacterDB.active()` 回退到第一个有 `sheet` 的角色 | 不引入新存档字段；编辑器保证最多一个 |
| 测试 | 纯逻辑全 headless；UI 用人工清单 | 与仓库现有测试方式一致 |

---

## 3. 数据模型

### 3.1 `Text/CoCData.json`

```json
{
  "version": 1,
  "skills": {
	"侦查": {"base": 25, "category": "感知"},
	"闪避": {"base": "DEX/2", "category": "战斗"},
	"母语": {"base": "EDU", "category": "语言"},
	"格斗（斗殴）": {"base": 25, "family": "格斗", "category": "战斗"}
  },
  "occupations": [
	{
	  "id": "private_eye",
	  "name": "私家侦探",
	  "credit": [9, 30],
	  "point_formulas": [
		{"label": "教育×2＋敏捷×2", "terms": [["EDU", 2], ["DEX", 2]]},
		{"label": "教育×2＋力量×2", "terms": [["EDU", 2], ["STR", 2]]}
	  ],
	  "skills": ["艺术与手艺（摄影）", "乔装", "法律", "图书馆使用", "心理学", "侦查"],
	  "choices": [
		{"label": "社交技能", "count": 1, "from": ["取悦", "话术", "恐吓", "说服"]},
		{"label": "自选技能", "count": 1, "from": "any"}
	  ]
	}
  ]
}
```

**完整核心技能（47 项，基础值来自规则书 4.6 技能列表）：**

| 技能 | 基础 | 技能 | 基础 | 技能 | 基础 |
|---|---:|---|---:|---|---:|
| 会计 | 5 | 动物驯养 | 5 | 人类学 | 1 |
| 估价 | 5 | 考古学 | 1 | 取悦 | 15 |
| 攀爬 | 20 | 计算机使用 | 5 | 信用评级 | 0 |
| 克苏鲁神话 | 0 | 乔装 | 5 | 闪避 | DEX/2 |
| 电气维修 | 10 | 电子学 | 1 | 话术 | 5 |
| 急救 | 30 | 历史 | 5 | 恐吓 | 15 |
| 跳跃 | 20 | 语言（其他） | 1 | 母语 | EDU |
| 法律 | 5 | 图书馆使用 | 20 | 聆听 | 20 |
| 锁匠 | 1 | 机械维修 | 10 | 医学 | 1 |
| 博物学 | 10 | 导航 | 10 | 神秘学 | 5 |
| 操作重型机械 | 1 | 说服 | 10 | 精神分析 | 1 |
| 心理学 | 10 | 骑术 | 5 | 妙手 | 10 |
| 侦查 | 25 | 潜行 | 20 | 游泳 | 20 |
| 投掷 | 20 | 追踪 | 10 | 潜水 | 1 |
| 爆破 | 1 | 读唇 | 1 | 催眠 | 1 |
| 炮术 | 1 | 学问 | 1 | | |

**专精技能（50 项，平铺为独立键；`family` 字段用于 UI 分组）：**

| 家族 | 专精与基础 |
|---|---|
| 格斗 | 斗殴 25、斧 15、链锯 10、连枷 10、绞索 15、剑 20、矛 20、鞭 5 |
| 射击 | 手枪 20、步枪 25、霰弹枪 25、冲锋枪 15、弓 15、重武器 10、火焰喷射器 10、机枪 10 |
| 科学 | 天文学 1、生物学 1、植物学 1、化学 1、密码学 1、工程学 1、司法科学 1、地质学 1、数学 10、气象学 1、药学 1、物理学 1、动物学 1 |
| 艺术与手艺 | 美术 5、表演 5、摄影 5、伪造 5、文学 5、乐器 5、农事 5、设计图纸 5 |
| 其他语言 | 拉丁文 1、英语 1、法语 1、德语 1、希腊语 1、阿拉伯语 1 |
| 生存 | 沙漠 10、海洋 10、极地 10、城市 10 |
| 驾驶 | 汽车 20、飞行器 1、船 1 |

> 技能键统一写成 `家族（专精）`，如 `格斗（斗殴）`、`射击（步枪）`、`科学（数学）`、`语言（拉丁文）`。`闪避` 和 `母语`（即规则书的“语言（母语）”）由代码解析动态基础值；`克苏鲁神话` 永远是 0。
>
> 开放专精（其他语言 / 艺术与手艺 / 科学 / 生存）先录入规则书示例；玩家要自定义专精时，在数据文件追加一个键即可，UI 按 `family` 自动归组。
>
> 职业里写的“格斗”“射击”“科学”等泛称，在分配技能点时必须落到具体专精（如 `格斗（斗殴）`）。

**完整职业表（28 个，来自规则书“范例职业”）：**

| 职业 | 信用 | 本职技能点 | 固定技能与选择组 |
|---|---:|---|---|
| 古文物学家/古董收藏家 | 30–70 | EDU×4 | 估价、历史、图书馆使用、侦查；语言×1、社交×1、艺术与手艺×1、自选×1 |
| 艺术家 | 9–50 | EDU×2+POW×2 或 EDU×2+DEX×2 | 心理学、侦查；艺术与手艺×1、历史/博物学×1、语言×1、社交×1、自选×2 |
| 运动员 | 9–70 | EDU×2+DEX×2 或 EDU×2+STR×2 | 攀爬、跳跃、骑术、游泳、投掷；格斗×1、社交×1、自选×1 |
| 作家 | 9–30 | EDU×4 | 艺术与手艺（文学）、历史、图书馆使用、母语、心理学；博物学/神秘学×1、语言×1、自选×1 |
| 神职人员 | 9–60 | EDU×4 | 会计、历史、图书馆使用、聆听、心理学；语言×1、社交×1、自选×1 |
| 罪犯 | 5–65 | EDU×2+DEX×2 或 EDU×2+STR×2 | 心理学、侦查、潜行；社交×1；从[估价,乔装,格斗,射击,锁匠,机械维修,妙手]选×4 |
| 业余艺术爱好者 | 50–99 | EDU×2+APP×2 | 骑术；艺术与手艺×1、射击×1、语言×1、社交×1、自选×3 |
| 医生 | 30–80 | EDU×4 | 急救、语言（拉丁文）、医学、心理学、科学（生物学）、科学（药学）；学术/专业×2 |
| 流浪者 | 0–5 | EDU×2+APP×2 或 EDU×2+DEX×2 或 EDU×2+STR×2 | 攀爬、跳跃、聆听、导航、潜行；社交×1、自选×2 |
| 工程师 | 30–60 | EDU×4 | 艺术与手艺（设计图纸）、电气维修、图书馆使用、机械维修、操作重型机械、科学（工程学）、科学（物理学）；自选×1 |
| 艺人/演艺人员 | 9–70 | EDU×2+APP×2 | 艺术与手艺（表演）、乔装、聆听、心理学；社交×2、自选×2 |
| 农民 | 9–30 | EDU×2+DEX×2 或 EDU×2+STR×2 | 艺术与手艺（农事）、驾驶（汽车）、机械维修、博物学、操作重型机械、追踪；社交×1、自选×1 |
| 黑客 | 10–70 | EDU×4 | 计算机使用、电气维修、电子学、图书馆使用、侦查；社交×1、自选×2 |
| 记者 | 9–30 | EDU×4 | 艺术与手艺（摄影）、历史、图书馆使用、心理学；语言×1、社交×1、自选×2 |
| 律师 | 30–80 | EDU×4 | 会计、法律、图书馆使用、心理学；社交×2、自选×2 |
| 图书馆管理员 | 9–35 | EDU×4 | 会计、图书馆使用、母语；语言×1、阅读专业×4 |
| 军官 | 20–70 | EDU×2+DEX×2 或 EDU×2+STR×2 | 会计、导航、心理学；射击×1、社交×2、生存×1、自选×1 |
| 传教士 | 0–30 | EDU×4 | 机械维修、医学、博物学；艺术与手艺×1、社交×1、自选×2 |
| 音乐家 | 9–30 | EDU×2+DEX×2 或 EDU×2+POW×2 | 艺术与手艺（乐器）、聆听、心理学；社交×1、自选×4 |
| 超心理学家 | 9–30 | EDU×4 | 人类学、艺术与手艺（摄影）、历史、图书馆使用、神秘学、心理学；语言×1、自选×1 |
| 飞行员 | 20–70 | EDU×2+DEX×2 | 电气维修、机械维修、导航、操作重型机械、驾驶（飞行器）、科学（天文学）；自选×2 |
| 警探 | 20–50 | EDU×2+DEX×2 或 EDU×2+STR×2 | 法律、聆听、心理学、侦查；艺术与手艺（表演）/乔装×1、射击×1、社交×1、自选×1 |
| 警察 | 9–30 | EDU×2+DEX×2 或 EDU×2+STR×2 | 急救、法律、心理学、侦查；格斗×1、射击×1、社交×1、驾驶（汽车）/骑术×1 |
| 私家侦探 | 9–30 | EDU×2+DEX×2 或 EDU×2+STR×2 | 艺术与手艺（摄影）、乔装、法律、图书馆使用、心理学、侦查；社交×1、自选×1 |
| 教授 | 20–70 | EDU×4 | 图书馆使用、母语、心理学；语言×1、学术/专业×4 |
| 士兵 | 9–30 | EDU×2+DEX×2 或 EDU×2+STR×2 | 闪避、潜行；攀爬/游泳×1、格斗×1、射击×1、生存×1；从[急救,机械维修,语言]选×2 |
| 部落成员 | 0–15 | EDU×2+DEX×2 或 EDU×2+STR×2 | 攀爬、博物学、聆听、神秘学、侦查、游泳；格斗/投掷×1、生存×1 |
| 狂热者 | 0–30 | EDU×2+APP×2 或 EDU×2+POW×2 | 历史、心理学、潜行；社交×2、自选×3 |

> “格斗/射击/艺术与手艺/语言/生存×1”是选择组，必须落到具体专精；“自选×N”从 `family:任意` 中选；“阅读专业×4”“学术/专业×4”暂用 `"any"`，后续可收窄。

> 依据：规则书“范例职业”与“快速参考：创建调查员”。自选技能的实现见 Task 7。
>
> `choices[].from` 支持三种写法：技能名数组（如社交四选一）、`"any"`（任意技能）、`"family:其他语言"`（展开该家族全部专精）。

### 3.2 `Text/Characters.json` 扩展

```json
{
  "pid": 2,
  "name": "幸存者",
  "color": "#ffcc66",
  "avatar": "",
  "is_player": true,
  "sheet": {
	"system": "coc7e",
	"age": 30,
	"occupation": "记者",
	"point_formula": 0,
	"credit_rating": 20,
	"characteristics": {
	  "STR": 55, "CON": 50, "SIZ": 65, "DEX": 60,
	  "APP": 50, "INT": 70, "POW": 55, "EDU": 75
	},
	"luck": 55,
	"skills": {
	  "侦查": 45, "聆听": 40, "图书馆使用": 55, "心理学": 35
	},
	"background": {
	  "description": "", "beliefs": "", "people": "",
	  "locations": "", "possessions": "", "traits": ""
	}
  }
}
```

规则：

- `sheet` 可选；老数据不需要迁移。
- `skills` 只写**与基础值不同**的技能，读取时缺省回退到 `CoCData` 基础值。
- `is_player` 可选；最多一个为 true。
- `background` 全部可空。

---

## 4. 规则实现细节

### 4.1 属性与派生值

| 项目 | 公式 / 规则 |
|---|---|
| STR/CON/DEX/APP/POW | 3D6 × 5 |
| SIZ/INT/EDU | (2D6 + 6) × 5 |
| LUCK | 3D6 × 5；年龄 15–19 时掷两次取高 |
| HP | `floor((CON + SIZ) / 10)` |
| MP | `floor(POW / 5)` |
| SAN | `POW`（上限） |
| MOV | STR、DEX 均 < SIZ → 7；任一 ≥ SIZ → 8；均 > SIZ → 9；再减年龄惩罚 |
| DB / 体格 | 见下表 |

**DB / 体格表（STR + SIZ）：**

| 合计 | DB | 体格 |
|---|---|---|
| 2–64 | −2 | −2 |
| 65–84 | −1 | −1 |
| 85–124 | 0 | 0 |
| 125–164 | +1D4 | 1 |
| 165–204 | +1D6 | 2 |
| 205–284 | +2D6 | 3 |
| 285–364 | +3D6 | 4 |
| 365–444 | +4D6 | 5 |
| 445–524 | +5D6 | 6 |

> ≥205 时：`dice = 2 + floor((sum - 205) / 80)`，`build = dice + 1`。

### 4.2 年龄调整（规则书“快速参考”）

| 年龄 | 属性调整 | EDU 增强检定 | MOV |
|---|---|---|---|
| 15–19 | STR + SIZ 合计 −5，EDU −5；LUCK 掷两次取高 | 0 | — |
| 20–39 | 无 | 1 次 | — |
| 40–49 | STR + CON + DEX 合计 −5，APP −5 | 2 次 | −1 |
| 50–59 | STR + CON + DEX 合计 −10，APP −10 | 3 次 | −2 |
| 60–69 | STR + CON + DEX 合计 −20，APP −15 | 4 次 | −3 |
| 70–79 | STR + CON + DEX 合计 −40，APP −20 | 4 次 | −4 |
| 80–89 | STR + CON + DEX 合计 −80，APP −25 | 4 次 | −5 |

EDU 增强检定：掷 1D100，结果 **大于** 当前 EDU 时，EDU + 1D10（上限 99）。

### 4.3 技能点

- 本职技能点：按职业 `point_formulas` 选中一项计算；只能分配到本职技能与信用评级。
- 兴趣技能点：`INT × 2`，可分配到除克苏鲁神话外的任意技能（含信用评级）。
- 信用评级必须落在职业的 `credit` 区间内。
- 技能最终值 = 基础值 + 本职点 + 兴趣点，上限 99。
- 未分配点数不保留（创建完成即丢弃）。

### 4.4 检定

**成功等级（从高到低）：** 大成功（01）> 极难（≤ 技能/5）> 困难（≤ 技能/2）> 常规（≤ 技能）> 失败 > 大失败。

**大失败阈值**（按本次检定的**目标值**判断）：

- 目标值 ≥ 50：只有 100 是大失败。
- 目标值 < 50：96–100 都是大失败。

**难度等级：** `regular` 目标值 = 技能；`hard` = `floor(skill/2)`；`extreme` = `floor(skill/5)`。难度是“最低要求”，掷骰等级仍按完整技能计算。

**奖励骰 / 惩罚骰：** 额外掷十位骰；奖励取能组成更小结果的那个十位，惩罚取更大；净奖励/惩罚可叠加，二者互相抵消。

---

## 5. 文件清单

```
Sctipt/CoC/
  CoCData.gd              # class_name CoCData：加载/缓存 Text/CoCData.json
  CoCDice.gd              # class_name CoCDice：d10/d100、奖励惩罚骰
  CoCRules.gd             # class_name CoCRules：成功等级、派生值、年龄、DB
  CharacterSheet.gd       # class_name CharacterSheet：角色卡包装
  CharacterCreation.gd    # class_name CharacterCreation：创建草稿与校验
Text/
  CoCData.json            # 完整技能表 + 28 个职业
  DialogueChecksDemo.json # 手动验收用对话（不接入主流程）
Dode/
  CheckPopup.gd           # 检定结果卡片（代码构建 UI）
tests/
  test_coc_data.gd
  test_coc_dice.gd
  test_coc_rules.gd
  test_coc_sheet.gd
  test_coc_creation.gd
  test_coc_dialogue.gd
```

**修改文件：**

- `Sctipt/CharacterDB.gd`：sheet 访问、active 玩家、校验。
- `Sctipt/GameState.gd`：`skill` / `stat` 条件、`check` 效果、`check_resolved` 信号。
- `Dode/mainpanle.gd`：结果卡接入与输入暂停。
- `addons/character_editor/character_editor.gd`：Tab 化 + 调查员面板 + 创建向导入口。
- `addons/character_editor/sheet_panel.gd`（新建）：角色卡编辑面板。
- `addons/character_editor/creation_wizard.gd`（新建）：创建向导。
- `addons/dialogue_graph/dialogue_editor.gd`：条件/效果下拉项扩展。
- `tests/run_tests.gd`：注册新测试。

---

## 6. 任务拆解

### Task 1: 规则数据文件与加载器

**Files:**
- Create: `Text/CoCData.json`
- Create: `Sctipt/CoC/CoCData.gd`
- Create: `tests/test_coc_data.gd`
- Modify: `tests/run_tests.gd:3-9`

**Step 1: 写失败测试**

```gdscript
extends RefCounted

const CoCData = preload("res://Sctipt/CoC/CoCData.gd")

func run(t) -> void:
	var data: Dictionary = CoCData.load_data()
	t.expect_true(data.has("skills"), "有 skills")
	t.expect_true(data.has("occupations"), "有 occupations")
	t.expect(data["skills"]["侦查"]["base"], 25, "侦查基础值")
	t.expect(data["skills"]["闪避"]["base"], "DEX/2", "闪避是动态基础值")
	t.expect(data["skills"]["母语"]["base"], "EDU", "母语是动态基础值")
	t.expect(data["skills"]["克苏鲁神话"]["base"], 0, "克苏鲁神话基础 0")
	t.expect_true(data["skills"].size() >= 90, "技能表完整（约 97 键）")
	t.expect(data["skills"]["会计"]["base"], 5, "会计基础")
	t.expect(data["skills"]["动物驯养"]["base"], 5, "动物驯养基础")
	t.expect(data["skills"]["格斗（斗殴）"]["base"], 25, "格斗专精基础")
	t.expect(data["skills"]["射击（步枪）"]["base"], 25, "射击专精基础")
	t.expect(data["skills"]["射击（霰弹枪）"]["base"], 25, "霰弹枪专精基础")
	t.expect(data["skills"]["科学（天文学）"]["base"], 1, "科学专精基础")
	t.expect(data["skills"]["科学（数学）"]["base"], 10, "数学按本译文为 10")
	t.expect(data["skills"]["艺术与手艺（摄影）"]["base"], 5, "艺术专精基础")
	t.expect(data["skills"]["驾驶（飞行器）"]["base"], 1, "驾驶专精基础")
	t.expect(data["skills"]["格斗（斗殴）"]["family"], "格斗", "family 分组字段")
	t.expect_true(data["occupations"].size() >= 28, "完整 28 个职业")
	var names := []
	for o in data["occupations"]:
		names.append(str(o.get("name", "")))
	t.expect_true(names.has("私家侦探"), "有私家侦探")
	t.expect_true(names.has("记者"), "有记者")
	t.expect_true(names.has("医生"), "有医生")
	t.expect_true(names.has("黑客"), "有黑客")
	t.expect_true(names.has("士兵"), "有士兵")
	t.expect_true(names.has("狂热者"), "有狂热者")
	var pi := CoCData.occupation_by_name("私家侦探")
	t.expect(pi["credit"], [9, 30], "私家侦探信用区间")
	t.expect_true(pi["choices"].size() >= 2, "私家侦探有选择组")
```

**Step 2: 运行，确认失败**

```bash
"$GODOT" --headless --path . --script res://tests/run_tests.gd
```

预期：加载 `CoCData.gd` 失败 / `data` 为空。

**Step 3: 实现**

`CoCData.gd`：

```gdscript
class_name CoCData
extends RefCounted

const PATH := "res://Text/CoCData.json"

static var _cache: Dictionary = {}
static var _loaded := false

static func load_data() -> Dictionary:
	if not _loaded:
		var raw = JsonHelper.read_json_file(PATH)
		_cache = raw if raw is Dictionary else {}
		_loaded = true
	return _cache

static func skill_base(name: String, characteristics: Dictionary = {}) -> int:
	var entry: Dictionary = load_data().get("skills", {}).get(name, {})
	var base = entry.get("base", 0)
	if base is String:
		if base == "DEX/2":
			return int(int(characteristics.get("DEX", 0)) / 2)
		if base == "EDU":
			return int(characteristics.get("EDU", 0))
		return 0
	return int(base)

static func occupation_by_name(name: String) -> Dictionary:
	for o in load_data().get("occupations", []):
		if str(o.get("name", "")) == name:
			return o
	return {}

static func reload() -> void:
	_loaded = false
```

同时按第 3.1 节写入 `CoCData.json`（约 97 个技能键 + 28 个职业）。

**Step 4: 运行，确认通过**

预期：`ALL TESTS PASSED`。

**Step 5: Commit**

```bash
git add Text/CoCData.json Sctipt/CoC/CoCData.gd tests/test_coc_data.gd tests/run_tests.gd
git commit -m "feat: add CoC 7e rules data and loader"
```

---

### Task 2: d100 与奖励/惩罚骰

**Files:**
- Create: `Sctipt/CoC/CoCDice.gd`
- Create: `tests/test_coc_dice.gd`
- Modify: `tests/run_tests.gd`

**Step 1: 写失败测试（用可注入的 stub RNG）**

```gdscript
extends RefCounted

const CoCDice = preload("res://Sctipt/CoC/CoCDice.gd")

class StubRng:
	var queue: Array = []
	func _init(values: Array) -> void:
		queue = values.duplicate()
	func randi_range(_lo: int, _hi: int) -> int:
		return int(queue.pop_front())

func run(t) -> void:
	# 基础：个位 2，十位 3 → 32
	var r1 = CoCDice.d100(StubRng.new([2, 3]))
	t.expect(r1["value"], 32, "普通 d100")
	# 奖励骰：92 与 32 取小 → 32
	var r2 = CoCDice.d100(StubRng.new([2, 9, 3]), 1, 0)
	t.expect(r2["value"], 32, "奖励骰取小")
	# 惩罚骰：取大 → 92
	var r3 = CoCDice.d100(StubRng.new([2, 9, 3]), 0, 1)
	t.expect(r3["value"], 92, "惩罚骰取大")
	# 00 = 100，奖励骰应避开
	var r4 = CoCDice.d100(StubRng.new([0, 0, 5]), 1, 0)
	t.expect(r4["value"], 50, "00 视为 100")
	# 奖励与惩罚抵消
	var r5 = CoCDice.d100(StubRng.new([2, 3]), 1, 1)
	t.expect(r5["value"], 32, "奖励惩罚抵消")
```

**Step 2: 运行，确认失败**

预期：`CoCDice.gd` 不存在。

**Step 3: 实现**

```gdscript
class_name CoCDice
extends RefCounted

static func d10(rng) -> int:
	return int(rng.randi_range(0, 9))

## 返回 { value, ones, tens_dice, kept_tens }
static func d100(rng, bonus := 0, penalty := 0) -> Dictionary:
	var net := bonus - penalty
	var ones := d10(rng)
	var count := 1 + absi(net)
	var values: Array[int] = []
	var tens_dice: Array[int] = []
	for i in count:
		var tens := d10(rng)
		tens_dice.append(tens)
		var v := tens * 10 + ones
		if v == 0:
			v = 100
		values.append(v)
	var kept: int = values[0]
	if net > 0:
		for v in values:
			kept = mini(kept, v)
	elif net < 0:
		for v in values:
			kept = maxi(kept, v)
	return {
		"value": kept,
		"ones": ones,
		"tens_dice": tens_dice,
		"kept_tens": int(kept / 10) if kept < 100 else 0,
	}
```

**Step 4: 运行，确认通过**

**Step 5: Commit**

```bash
git add Sctipt/CoC/CoCDice.gd tests/test_coc_dice.gd tests/run_tests.gd
git commit -m "feat: add CoC percentile dice with bonus and penalty"
```

---

### Task 3: 成功等级、难度与大失败

**Files:**
- Create: `Sctipt/CoC/CoCRules.gd`
- Create: `tests/test_coc_rules.gd`
- Modify: `tests/run_tests.gd`

**Step 1: 写失败测试**

```gdscript
const CoCRules = preload("res://Sctipt/CoC/CoCRules.gd")

func run(t) -> void:
	# 技能 60：极难 ≤12，困难 ≤30，常规 ≤60
	t.expect(CoCRules.level_for(1, 60)["level"], CoCRules.Level.CRITICAL, "01 大成功")
	t.expect(CoCRules.level_for(12, 60)["level"], CoCRules.Level.EXTREME, "12 极难")
	t.expect(CoCRules.level_for(30, 60)["level"], CoCRules.Level.HARD, "30 困难")
	t.expect(CoCRules.level_for(60, 60)["level"], CoCRules.Level.REGULAR, "60 常规")
	t.expect(CoCRules.level_for(61, 60)["level"], CoCRules.Level.FAILURE, "61 失败")
	t.expect(CoCRules.level_for(100, 60)["level"], CoCRules.Level.FUMBLE, "技能 60 只有 100 大失败")
	t.expect(CoCRules.level_for(96, 60, "hard")["level"], CoCRules.Level.FUMBLE, "困难目标 30，96 大失败")
	t.expect(CoCRules.level_for(30, 60, "hard")["success"], true, "困难目标 30 成功")
	t.expect(CoCRules.level_for(31, 60, "hard")["success"], false, "困难目标 31 失败")
	t.expect(CoCRules.effective_target(60, "hard"), 30, "困难目标值")
	t.expect(CoCRules.effective_target(60, "extreme"), 12, "极难目标值")
	t.expect(CoCRules.compare_levels(CoCRules.Level.HARD, CoCRules.Level.REGULAR), 1, "困难胜常规")
	t.expect(CoCRules.compare_levels(CoCRules.Level.REGULAR, CoCRules.Level.REGULAR), 0, "同级平手")
```

**Step 2~4: 实现并验证**

```gdscript
class_name CoCRules
extends RefCounted

enum Level { FUMBLE = 0, FAILURE = 1, REGULAR = 2, HARD = 3, EXTREME = 4, CRITICAL = 5 }
const LEVEL_NAMES := ["大失败", "失败", "常规成功", "困难成功", "极难成功", "大成功"]
const DIFFICULTY_LEVEL := {"regular": Level.REGULAR, "hard": Level.HARD, "extreme": Level.EXTREME}

static func effective_target(skill: int, difficulty := "regular") -> int:
	match difficulty:
		"hard":
			return int(skill / 2)
		"extreme":
			return int(skill / 5)
		_:
			return skill

static func level_for(roll: int, skill: int, difficulty := "regular") -> Dictionary:
	var target := effective_target(skill, difficulty)
	var level: int
	if roll == 1:
		level = Level.CRITICAL
	elif roll == 100 or (target < 50 and roll >= 96):
		level = Level.FUMBLE
	elif roll <= int(skill / 5):
		level = Level.EXTREME
	elif roll <= int(skill / 2):
		level = Level.HARD
	elif roll <= skill:
		level = Level.REGULAR
	else:
		level = Level.FAILURE
	var required: int = DIFFICULTY_LEVEL.get(difficulty, Level.REGULAR)
	return {
		"level": level,
		"level_name": LEVEL_NAMES[level],
		"success": level >= required,
		"required": required,
		"target": target,
	}

static func compare_levels(a: int, b: int) -> int:
	if a == b:
		return 0
	return 1 if a > b else -1
```

**Step 5: Commit**

```bash
git add Sctipt/CoC/CoCRules.gd tests/test_coc_rules.gd tests/run_tests.gd
git commit -m "feat: add CoC success levels and difficulty rules"
```

---

### Task 4: 派生值、DB/体格、MOV

**Files:**
- Modify: `Sctipt/CoC/CoCRules.gd`
- Modify: `tests/test_coc_rules.gd`

**Step 1: 追加失败测试**

```gdscript
	var c := {"STR": 60, "CON": 50, "SIZ": 65, "DEX": 70, "APP": 50, "INT": 60, "POW": 55, "EDU": 70}
	var d: Dictionary = CoCRules.derived(c, 30)
	t.expect(d["HP"], 11, "HP = (CON+SIZ)/10 向下取整")
	t.expect(d["MP"], 11, "MP = POW/5")
	t.expect(d["SAN"], 55, "SAN = POW")
	t.expect(d["MOV"], 8, "DEX 大于 SIZ → MOV 8")
	var c2 := c.duplicate(true)
	c2["STR"] = 70
	t.expect(CoCRules.derived(c2, 30)["MOV"], 9, "STR 与 DEX 均大于 SIZ → MOV 9")
	t.expect(CoCRules.db_build(64)["db"], "-2", "64 → -2")
	t.expect(CoCRules.db_build(85)["db"], "0", "85 → 0")
	t.expect(CoCRules.db_build(125)["db"], "+1D4", "125 → +1D4")
	t.expect(CoCRules.db_build(165)["db"], "+1D6", "165 → +1D6")
	t.expect(CoCRules.db_build(205)["db"], "+2D6", "205 → +2D6")
	t.expect(CoCRules.db_build(285)["db"], "+3D6", "285 → +3D6")
	t.expect(CoCRules.db_build(285)["build"], 4, "285 → 体格 4")
	t.expect(CoCRules.derived(c, 45)["MOV"], 7, "40-49 岁 MOV -2")
```

**Step 2~4: 实现并验证**

```gdscript
static func db_build(total: int) -> Dictionary:
	if total <= 64: return {"db": "-2", "build": -2}
	if total <= 84: return {"db": "-1", "build": -1}
	if total <= 124: return {"db": "0", "build": 0}
	if total <= 164: return {"db": "+1D4", "build": 1}
	if total <= 204: return {"db": "+1D6", "build": 2}
	var dice := 2 + int((total - 205) / 80)
	return {"db": "+%dD6" % dice, "build": dice + 1}

static func age_mov_penalty(age: int) -> int:
	if age >= 80: return 5
	if age >= 70: return 4
	if age >= 60: return 3
	if age >= 50: return 2
	if age >= 40: return 1
	return 0

static func derived(c: Dictionary, age: int) -> Dictionary:
	var str_v := int(c.get("STR", 0))
	var con := int(c.get("CON", 0))
	var siz := int(c.get("SIZ", 0))
	var dex := int(c.get("DEX", 0))
	var pow := int(c.get("POW", 0))
	var mov := 7
	if str_v > siz and dex > siz:
		mov = 9
	elif str_v >= siz or dex >= siz:
		mov = 8
	mov -= age_mov_penalty(age)
	var db := db_build(str_v + siz)
	return {
		"HP": int((con + siz) / 10),
		"MP": int(pow / 5),
		"SAN": pow,
		"MOV": mov,
		"DB": db["db"],
		"BUILD": db["build"],
	}
```

**Step 5: Commit**

```bash
git add Sctipt/CoC/CoCRules.gd tests/test_coc_rules.gd
git commit -m "feat: add CoC derived stats and damage bonus"
```

---

### Task 5: 年龄调整与 EDU 增强检定

**Files:**
- Modify: `Sctipt/CoC/CoCRules.gd`
- Modify: `tests/test_coc_rules.gd`

**Step 1: 追加失败测试（复用 StubRng）**

```gdscript
	# 45 岁：STR/CON/DEX 合计 -5，APP -5，EDU 2 次增强
	var aged: Dictionary = CoCRules.apply_age(c, 45, StubRng.new([10, 10]), {"STR": 3, "CON": 2, "DEX": 0})
	t.expect(aged["characteristics"]["STR"], 57, "STR 减 3")
	t.expect(aged["characteristics"]["CON"], 48, "CON 减 2")
	t.expect(aged["characteristics"]["APP"], 45, "APP 减 5")
	t.expect(aged["characteristics"]["EDU"], 70, "EDU 两次增强检定都没过")
	# 15 岁：STR+SIZ 合计 -5，EDU -5，LUCK 掷两次取高（由调用方处理）
	var teen: Dictionary = CoCRules.apply_age(c, 15, StubRng.new([20, 20]), {"STR": 5, "SIZ": 0})
	t.expect(teen["characteristics"]["STR"], 55, "15 岁 STR -5")
	t.expect(teen["characteristics"]["EDU"], 65, "15 岁 EDU -5")
```

**Step 2~4: 实现并验证**

```gdscript
static func age_rule(age: int) -> Dictionary:
	if age <= 19: return {"physical": 5, "physical_keys": ["STR", "SIZ"], "edu": -5, "app": 0, "edu_checks": 0}
	if age <= 39: return {"physical": 0, "physical_keys": ["STR", "CON", "DEX"], "edu": 0, "app": 0, "edu_checks": 1}
	if age <= 49: return {"physical": 5, "physical_keys": ["STR", "CON", "DEX"], "edu": 0, "app": 5, "edu_checks": 2}
	if age <= 59: return {"physical": 10, "physical_keys": ["STR", "CON", "DEX"], "edu": 0, "app": 10, "edu_checks": 3}
	if age <= 69: return {"physical": 20, "physical_keys": ["STR", "CON", "DEX"], "edu": 0, "app": 15, "edu_checks": 4}
	if age <= 79: return {"physical": 40, "physical_keys": ["STR", "CON", "DEX"], "edu": 0, "app": 20, "edu_checks": 4}
	return {"physical": 80, "physical_keys": ["STR", "CON", "DEX"], "edu": 0, "app": 25, "edu_checks": 4}

## dist: {属性名: 扣减点数}，合计必须等于 rule.physical
static func apply_age(c: Dictionary, age: int, rng, dist: Dictionary) -> Dictionary:
	var out := c.duplicate(true)
	var rule := age_rule(age)
	var spent := 0
	for k in dist:
		var v := int(dist[k])
		spent += v
		out[k] = int(out.get(k, 0)) - v
	if spent != int(rule["physical"]):
		push_error("年龄调整分配不合法: %d != %d" % [spent, rule["physical"]])
	out["APP"] = int(out.get("APP", 0)) - int(rule["app"])
	out["EDU"] = int(out.get("EDU", 0)) + int(rule["edu"])
	for i in int(rule["edu_checks"]):
		if int(rng.randi_range(1, 100)) > int(out["EDU"]):
			out["EDU"] = mini(99, int(out["EDU"]) + int(rng.randi_range(1, 10)))
	return {"characteristics": out, "rule": rule}
```

> 注意：15–19 的 LUCK 双掷由创建流程调用端处理；`apply_age` 只负责属性。

**Step 5: Commit**

```bash
git add Sctipt/CoC/CoCRules.gd tests/test_coc_rules.gd
git commit -m "feat: add CoC age adjustments"
```

---

### Task 6: CharacterSheet 角色卡包装

**Files:**
- Create: `Sctipt/CoC/CharacterSheet.gd`
- Create: `tests/test_coc_sheet.gd`
- Modify: `tests/run_tests.gd`

**Step 1: 写失败测试**

```gdscript
const CharacterSheet = preload("res://Sctipt/CoC/CharacterSheet.gd")

func run(t) -> void:
	var raw := {
		"system": "coc7e",
		"age": 30,
		"occupation": "记者",
		"characteristics": {"STR": 50, "CON": 50, "SIZ": 60, "DEX": 60, "APP": 50, "INT": 70, "POW": 55, "EDU": 75},
		"luck": 55,
		"skills": {"侦查": 45},
	}
	var s := CharacterSheet.from_dict({"sheet": raw})
	t.expect(s.characteristic("INT"), 70, "读取属性")
	t.expect(s.skill_value("侦查"), 45, "已分配技能用总值")
	t.expect(s.skill_value("聆听"), 20, "未分配技能回退基础值")
	t.expect(s.skill_value("母语"), 75, "母语 = EDU")
	t.expect(s.skill_value("闪避"), 30, "闪避 = DEX/2")
	t.expect(s.derived()["HP"], 11, "HP 派生")
	t.expect(s.derived()["SAN"], 55, "SAN 派生")
	t.expect(s.validate(), [], "合法角色卡无错误")
	var bad := s.to_dict()
	bad["sheet"]["characteristics"]["STR"] = 0
	t.expect_true(not CharacterSheet.from_dict(bad).validate().is_empty(), "非法属性被拒绝")
```

**Step 2~4: 实现并验证**

```gdscript
class_name CharacterSheet
extends RefCounted

static func from_dict(raw) -> CharacterSheet:
	if not (raw is Dictionary) or not (raw.get("sheet") is Dictionary):
		return null
	var s := CharacterSheet.new()
	s.data = raw
	return s

var data: Dictionary = {}

func sheet() -> Dictionary:
	return data.get("sheet", {})

func characteristics() -> Dictionary:
	return sheet().get("characteristics", {})

func characteristic(name: String) -> int:
	return int(characteristics().get(name, 0))

func skill_value(name: String) -> int:
	var skills: Dictionary = sheet().get("skills", {})
	if skills.has(name):
		return int(skills[name])
	return CoCData.skill_base(name, characteristics())

func derived() -> Dictionary:
	return CoCRules.derived(characteristics(), int(sheet().get("age", 30)))

func validate() -> Array:
	var errors: Array = []
	for k in ["STR", "CON", "SIZ", "DEX", "APP", "INT", "POW", "EDU"]:
		var v := characteristic(k)
		if v < 1 or v > 99:
			errors.append("%s 超出 1-99: %d" % [k, v])
	var age := int(sheet().get("age", 30))
	if age < 15 or age > 89:
		errors.append("年龄超出 15-89: %d" % age)
	for name in sheet().get("skills", {}):
		var v := int(sheet()["skills"][name])
		if v < 0 or v > 99:
			errors.append("技能 %s 超出 0-99" % name)
	return errors

func to_dict() -> Dictionary:
	return data.duplicate(true)
```

**Step 5: Commit**

```bash
git add Sctipt/CoC/CharacterSheet.gd tests/test_coc_sheet.gd tests/run_tests.gd
git commit -m "feat: add CoC character sheet wrapper"
```

---

### Task 7: 创建草稿、技能点与校验

**Files:**
- Create: `Sctipt/CoC/CharacterCreation.gd`
- Create: `tests/test_coc_creation.gd`
- Modify: `tests/run_tests.gd`

**Step 1: 写失败测试**

```gdscript
const CharacterCreation = preload("res://Sctipt/CoC/CharacterCreation.gd")

func run(t) -> void:
	var c := {"STR": 60, "CON": 50, "SIZ": 65, "DEX": 70, "APP": 50, "INT": 60, "POW": 55, "EDU": 70}
	t.expect(CharacterCreation.occupation_points(c, [["EDU", 4]]), 280, "EDU×4")
	t.expect(CharacterCreation.occupation_points(c, [["EDU", 2], ["DEX", 2]]), 280, "EDU×2 + DEX×2")
	t.expect(CharacterCreation.personal_points(c), 120, "INT×2")
	var draft := CharacterCreation.new()
	draft.setup("记者", c, 30, 20)
	t.expect(draft.occupation_remaining(), 280, "初始本职点")
	t.expect(draft.add_occupation("心理学", 25), true, "本职技能可加点")
	t.expect(draft.occupation_remaining(), 255, "剩余点扣减")
	t.expect(draft.add_occupation("游泳", 10), false, "非本职技能不能加本职点")
	t.expect(draft.add_personal("心理学", 10), true, "兴趣点可加到本职技能")
	t.expect(draft.add_personal("克苏鲁神话", 1), false, "克苏鲁神话不能加兴趣点")
	t.expect(draft.total_value("心理学"), 10 + 25 + 10, "总值 = 基础 + 本职 + 兴趣")
	t.expect(draft.validate_credit(20), true, "记者信用 20 合法")
	t.expect(draft.validate_credit(40), false, "记者信用 40 非法")
	t.expect(draft.to_sheet()["skills"]["心理学"], 45, "导出总值")
```

**Step 2~4: 实现并验证**

实现要点：

- `occupation_points(characteristics, terms)`：`sum(characteristics[term] * multiplier)`。
- `personal_points(characteristics)`：`INT * 2`。
- `draft.setup(occupation_name, characteristics, age, credit_rating)`：
  - 从 `CoCData.occupation_by_name` 取职业；
  - 默认选中第一个 `point_formulas`；
  - `occ_budget` / `int_budget` / `occ_spent` / `int_spent` / `occ_by_skill` / `int_by_skill`；
  - `occupation_skills()` 返回固定技能；`choices` 先不参与“可加点”判定，留到 Task 13 由 UI 选中后加入。
- `add_occupation(skill, points)`：只能加本职技能或信用评级；返回 bool。
- `add_personal(skill, points)`：除克苏鲁神话外任意技能；返回 bool。
- `total_value(skill)`：`CoCData.skill_base + occ + interest`。
- `validate_credit(value)`：落在职业 `credit` 区间。
- `validate()`：剩余点不为负、信用合法、技能 ≤99、选择组数量正确。
- `to_sheet()`：写出 `skills` 总值（只写与基础不同的）、年龄、职业、公式索引、信用评级、属性、luck。

> 选择组（社交/自选）由 Task 13 的 UI 调用 `draft.choose_option(group_index, skills)` 扩展 `occupation_skills()`；本期先把接口留好并在草稿里校验数量。

**Step 5: Commit**

```bash
git add Sctipt/CoC/CharacterCreation.gd tests/test_coc_creation.gd tests/run_tests.gd
git commit -m "feat: add CoC character creation budgeting"
```

---

### Task 8: 扩展 CharacterDB

**Files:**
- Modify: `Sctipt/CharacterDB.gd`
- Modify: `tests/test_characters.gd`

**Step 1: 追加失败测试**

> 在 `tests/test_characters.gd` 顶部加 `const CharacterSheet = preload("res://Sctipt/CoC/CharacterSheet.gd")`。

```gdscript
	# 玩家角色与角色卡
	var active := CharacterDB.active()
	t.expect_true(active is Dictionary, "存在玩家角色（is_player 或回退）")
	var sheet := CharacterDB.active_sheet()
	t.expect_true(sheet == null or sheet is CharacterSheet, "active_sheet 类型正确")
	# 未知字段保留
	var first: Dictionary = CharacterDB.all()[0]
	t.expect_true(first.has("pid"), "基础字段")
```

**Step 2~4: 实现并验证**

在 `CharacterDB.gd` 增加：

```gdscript
static func active() -> Dictionary:
	var fallback := {}
	for c in all():
		if c is Dictionary:
			if bool(c.get("is_player", false)):
				return c
			if fallback.is_empty() and c.get("sheet") is Dictionary:
				fallback = c
	if not fallback.is_empty():
		return fallback
	return all()[0] if not all().is_empty() else {}

static func active_sheet() -> CharacterSheet:
	var c := active()
	if c.is_empty() or not (c.get("sheet") is Dictionary):
		return null
	return CharacterSheet.from_dict(c)

static func sheet_for(pid: int) -> CharacterSheet:
	var c := get_character(pid)
	if c.is_empty() or not (c.get("sheet") is Dictionary):
		return null
	return CharacterSheet.from_dict(c)
```

保存校验追加：

```gdscript
	var player_count := 0
	for c in items:
		if bool(c.get("is_player", false)):
			player_count += 1
	if player_count > 1:
		return false  # 调用方负责提示
```

> `CharacterSheet` 是全局 `class_name`；若 headless 首次运行找不到，先用编辑器打开一次项目或把测试改为 `preload`。

**Step 5: Commit**

```bash
git add Sctipt/CharacterDB.gd tests/test_characters.gd
git commit -m "feat: add character sheet access to CharacterDB"
```

---

### Task 9: GameState 支持 skill / stat 条件

**Files:**
- Modify: `Sctipt/GameState.gd:30-67`
- Create: `tests/test_coc_dialogue.gd`
- Modify: `tests/run_tests.gd`

**Step 1: 写失败测试**

```gdscript
extends RefCounted

const CharacterSheet = preload("res://Sctipt/CoC/CharacterSheet.gd")

func run(t) -> void:
	var gs = load("res://Sctipt/GameState.gd").new()
	var raw := {
		"pid": 1, "name": "测试", "sheet": {
			"age": 30, "occupation": "记者",
			"characteristics": {"STR": 50, "CON": 50, "SIZ": 60, "DEX": 60, "APP": 50, "INT": 70, "POW": 55, "EDU": 75},
			"luck": 55, "skills": {"侦查": 60},
		},
	}
	var sheet := CharacterSheet.from_dict(raw)
	gs.sheet_provider = func() -> CharacterSheet: return sheet
	t.expect(gs.evaluate_condition(["skill", "侦查", ">=", 50]), true, "技能条件成立")
	t.expect(gs.evaluate_condition(["skill", "聆听", ">=", 50]), false, "技能条件不成立")
	t.expect(gs.evaluate_condition(["stat", "SAN", ">=", 55]), true, "派生 stat 条件")
	t.expect(gs.evaluate_condition(["stat", "STR", "==", 50]), true, "属性 stat 条件")
	gs.free()
```

**Step 2~4: 实现并验证**

```gdscript
## 由 CharacterDB 注入；测试可替换
var sheet_provider: Callable

func _ready() -> void:
	if not sheet_provider.is_valid():
		sheet_provider = func() -> CharacterSheet: return CharacterDB.active_sheet()

func _active_sheet() -> CharacterSheet:
	return sheet_provider.call() if sheet_provider.is_valid() else null
```

> **必须先改一处现有逻辑：** `evaluate_condition` 现在在 `match` 之前统一执行 `if not vars.has(var_name): return false`。`skill` / `stat` 的 `var_name` 是技能名或属性名，不在 `vars` 里，会被提前判死。把这个存在性检查移进 `flag/num/str` 分支（或对 `skill/stat` 跳过），再增加新分支。

在 `evaluate_condition` 的 `match kind` 中增加：

```gdscript
		"skill":
			var s := _active_sheet()
			if s == null:
				return false
			var a := float(s.skill_value(var_name))
			var b := float(expected)
			match op:
				"==": return is_equal_approx(a, b)
				"!=": return not is_equal_approx(a, b)
				">": return a > b
				"<": return a < b
				">=": return a >= b
				"<=": return a <= b
		"stat":
			var s := _active_sheet()
			if s == null:
				return false
			var a := float(_stat_value(s, var_name))
			var b := float(expected)
			match op:
				"==": return is_equal_approx(a, b)
				"!=": return not is_equal_approx(a, b)
				">": return a > b
				"<": return a < b
				">=": return a >= b
				"<=": return a <= b

func _stat_value(s: CharacterSheet, name: String) -> int:
	match name:
		"HP", "MP", "SAN", "MOV", "BUILD":
			return int(s.derived().get(name, 0))
		"LUCK":
			return int(s.sheet().get("luck", 0))
		_:
			return s.characteristic(name)
```

**Step 5: Commit**

```bash
git add Sctipt/GameState.gd tests/test_coc_dialogue.gd tests/run_tests.gd
git commit -m "feat: support skill and stat conditions in dialogue"
```

---

### Task 10: check 效果与 check_resolved 信号

> **实现备注：** 最终采用 §0.1 的节点/选项 `check` 对象作为作者入口；本节描述的 `["check", 技能, 难度, 变量]` 效果保留兼容旧数据，内部改为调用 `GameState.roll_check()`。

**Files:**
- Modify: `Sctipt/GameState.gd:73-94`
- Modify: `tests/test_coc_dialogue.gd`

**Step 1: 追加失败测试**

```gdscript
	var results: Array = []
	gs.check_resolved.connect(func(r: Dictionary) -> void: results.append(r))
	gs.apply_effects([["check", "侦查", "regular", "check_look"]])
	t.expect(gs.vars.has("check_look"), "写入等级变量")
	t.expect(gs.vars.has("check_look_success"), "写入成功标志")
	t.expect(gs.vars.has("check_look_roll"), "写入骰值")
	t.expect(results.size(), 1, "发出一次信号")
	t.expect_true(results[0].has("level"), "结果含等级")
```

**Step 2~4: 实现并验证**

```gdscript
signal check_resolved(result: Dictionary)

func apply_effects(effects: Array) -> void:
	for e in effects:
		...
		match kind:
			...
			"check":
				_run_check(var_name, op, str(value))

func _run_check(skill_name: String, difficulty: String, store_var: String) -> void:
	var s := _active_sheet()
	if s == null:
		push_warning("check 效果没有可用角色卡")
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var dice: Dictionary = CoCDice.d100(rng)
	var result: Dictionary = CoCRules.level_for(int(dice["value"]), s.skill_value(skill_name), difficulty)
	result["skill"] = skill_name
	result["roll"] = int(dice["value"])
	result["difficulty"] = difficulty
	result["store_var"] = store_var
	_set_var(store_var, int(result["level"]))
	_set_var(store_var + "_success", bool(result["success"]))
	_set_var(store_var + "_roll", int(result["roll"]))
	check_resolved.emit(result)
```

> `check` 的数组约定：`["check", 技能名, 难度, 结果变量名]`。
> 本期随机数不可注入；测试只断言变量和信号存在，不断言具体点数。后续如需确定性测试，给 `_run_check` 加 `rng` 参数。

**Headless 测试注意：** `_set_var()` 里对 `Debug` 的调用改为可空检查，否则脱离场景树的测试实例会报错：

```gdscript
var dbg := get_node_or_null("/root/Debug") if is_inside_tree() else null
if dbg != null and dbg.has_method("log_change"):
	dbg.log_change(var_name, old, value, "GameState")
```

**Step 5: Commit**

```bash
git add Sctipt/GameState.gd tests/test_coc_dialogue.gd
git commit -m "feat: add skill check effect and signal to GameState"
```

---

### Task 11: 对话中的检定结果卡片

**Files:**
- Create: `Dode/CheckPopup.gd`
- Modify: `Dode/mainpanle.gd`
- Modify: `tests/run_tests.gd`（不需要新测试，但保持套件通过）

**Step 1: 实现 CheckPopup（代码构建 UI）**

```gdscript
extends PanelContainer

signal dismissed

var _title: Label
var _body: RichTextLabel
var _button: Button

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	custom_minimum_size = Vector2(360, 0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var box := VBoxContainer.new()
	add_child(box)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 20)
	box.add_child(_title)
	_body = RichTextLabel.new()
	_body.bbcode_enabled = true
	_body.fit_content = true
	_body.custom_minimum_size = Vector2(0, 96)
	box.add_child(_body)
	_button = Button.new()
	_button.text = "继续"
	_button.pressed.connect(func() -> void:
		hide()
		dismissed.emit())
	box.add_child(_button)
	hide()

func show_result(r: Dictionary) -> void:
	_title.text = "%s检定" % str(r.get("skill", ""))
	var ok := bool(r.get("success", false))
	var color := "#7fd88f" if ok else "#ff6b6b"
	_body.text = "[color=#%s]%s[/color]\nD100 = %d   目标 ≤ %d\n需要：%s" % [
		color, str(r.get("level_name", "")), int(r.get("roll", 0)),
		int(r.get("target", 0)), str(r.get("difficulty", "regular")),
	]
	show()
	_button.grab_focus()
```

**Step 2: 接入 mainpanle**

在 `_ready()` 里：

```gdscript
var _check_popup: Control
var _awaiting_check := false
var _skip_advance_frame := false

func _ready() -> void:
	...
	_check_popup = preload("res://Dode/CheckPopup.gd").new()
	add_child(_check_popup)
	GameState.check_resolved.connect(_on_check_resolved)
	_check_popup.dismissed.connect(func() -> void:
		_awaiting_check = false
		_skip_advance_frame = true)

func _on_check_resolved(result: Dictionary) -> void:
	_awaiting_check = true
	_check_popup.show_result(result)
```

在 `_process` 的推进判断前加：

```gdscript
	if _awaiting_check:
		return
	if _skip_advance_frame:
		_skip_advance_frame = false
		return
```

关闭卡片时同时置 `_skip_advance_frame = true`，避免“继续”按钮那一帧被当成 ADVANCE 把下一句跳过。

> 注意：`GameState.apply_effects` 在 `_show_dialogue` 开头同步执行，信号会在台词显示前弹出；结果卡关闭后台词继续。验收时确认不会跳过台词、不会重复弹卡。

**Step 3: 手动验证**

1. 新建 `Text/DialogueChecksDemo.json`（Task 15）。
2. 打开 `Scene/mainpanle.tscn`，临时把 `dialogue_path` 指向 demo、`auto_start_entry` 设为入口。
3. F6 运行：进入节点 → 弹结果卡 → 点“继续” → 台词正常推进。
4. 验收后把场景里的临时修改还原（`git checkout -- Scene/mainpanle.tscn`）。

**Step 4: Commit**

```bash
git add Dode/CheckPopup.gd Dode/mainpanle.gd
git commit -m "feat: show skill check result popup in dialogue"
```

---

### Task 12: 角色编辑器——调查员面板

> **实现备注：** 最终没有使用 `TabContainer`。右侧上方保留身份字段（PID/名字/颜色/立绘/预览），下方直接是「— 调查员 —」面板；创建向导入口在面板顶部。

**Files:**
- Create: `addons/character_editor/sheet_panel.gd`
- Modify: `addons/character_editor/character_editor.gd`
- Modify: `addons/character_editor/character_editor.tscn`（仅当需要新节点；优先代码构建）

**目标 UI：**

右侧改为 `TabContainer`：

- “基础”页：现有 PID / 名字 / 颜色 / 立绘 / 预览。
- “调查员”页：`SheetPanel`。

`SheetPanel` 结构（全部代码构建，放在 `ScrollContainer` 内）：

1. **基础行**：年龄 `SpinBox`（15–89）、职业 `OptionButton`（来自 `CoCData`）、信用评级 `SpinBox`、玩家角色 `CheckBox`。
2. **属性区**：8 个 `SpinBox` + LUCK，旁边“掷骰”按钮（3D6×5 / (2D6+6)×5，15–19 幸运双掷）。
3. **派生值**：只读 Labels（HP/MP/SAN/MOV/DB/BUILD），任何属性变化后重算。
4. **技能区**：搜索框 + 按 `family` 分组的折叠区块（核心技能一组，格斗/射击/科学/艺术与手艺/其他语言/生存/驾驶各一组）。每组内每行 `技能名 | 基础值 | SpinBox(总值)`；改变时写回 `skills`。约 97 行放在 `ScrollContainer` 内，默认只展开有已分配值的组，避免一屏几百行。
5. **背景区**：6 个 `TextEdit`（描述/信念/重要之人/地点/宝物/特质）。
6. **校验提示**：底部 Label 显示 `CharacterSheet.validate()` 结果。

**集成方式：**

- `character_editor.gd` 的 `_fill_form()` / `_write()` 增加 sheet 读写；`_write()` 不覆盖 `sheet`，除非用户改动。
- 保存时调用 `CharacterDB.save_all()`；`CharacterDB.save_all` 增加 `is_player` 唯一性校验，失败时在状态栏提示。
- 保留未知字段逻辑不变。

**手动验收：**

1. 打开角色编辑器（插件菜单）。
2. 选一个角色 → “调查员”页 → 改 STR/年龄 → 派生值立即变化。
3. 加技能点 → 保存 → 关闭重开 → 数据保留。
4. 两个角色同时勾选“玩家角色” → 保存被拒绝并提示。
5. 没有 `sheet` 的老角色打开不报错，保存后自动生成 `sheet`。

**Commit**

```bash
git add addons/character_editor/sheet_panel.gd addons/character_editor/character_editor.gd
git commit -m "feat: add character sheet editor panel"
```

---

### Task 13: 创建调查员向导

> **实现备注：** 向导会自动把本职点/兴趣点平均分配到可用技能（信用评级优先）；创建完成后进入「调查员」面板手动微调。面板只校验数值范围，不强制还原本职/兴趣预算。

**Files:**
- Create: `addons/character_editor/creation_wizard.gd`
- Modify: `addons/character_editor/character_editor.gd`

**目标流程（单窗口滚动画布）：**

1. 名字、年龄、职业。
2. “掷骰”按钮生成属性；40+ 时显示 STR/CON/DEX 分配 `SpinBox`（合计必须等于规则要求的扣减）；15–19 显示 STR/SIZ 分配。
3. 选择职业公式（`point_formulas` 下拉）。
4. 选择职业选择组：
   - `from` 是数组 → 下拉单选（count 个）；
   - `from` 是 `"any"` → 下拉列出所有技能（排除克苏鲁神话、已选项）。
5. 技能分配表：显示本职/兴趣两个剩余点数；本职列只允许本职技能 + 信用评级。技能列表带搜索框，按 `family` 分组；97 个键不能平铺成一整屏。
6. 实时校验：剩余点、信用区间、技能 ≤99、选择组数量。
7. “创建”按钮 → `draft.to_sheet()` → 生成新角色（新 pid）→ 保存 → 关闭。

**实现要点：**

- 复用 `CharacterCreation` 草稿，不把分配中间态写进角色表。
- 复用 `SheetPanel` 的属性/技能渲染逻辑（把公共部分抽成函数，或在向导里独立渲染）。
- 所有随机使用 `RandomNumberGenerator.new()` + `randomize()`。
- 失败时状态 Label 给出具体原因，不关闭窗口。

**手动验收：**

1. 新建调查员 → 掷属性 → 选记者 → 分配 280 本职点 + 120 兴趣点。
2. 故意超额 → 创建按钮禁用/提示。
3. 信用评级设 40（记者上限 30）→ 提示并禁止保存。
4. 正常创建 → 角色表出现新条目 → 重新打开编辑器数据完整。
5. 创建“私家侦探”，验证两种公式与社交/自选组。

**Commit**

```bash
git add addons/character_editor/creation_wizard.gd addons/character_editor/character_editor.gd
git commit -m "feat: add CoC investigator creation wizard"
```

---

### Task 14: 对话图编辑器支持新条件/效果

**Files:**
- Modify: `addons/dialogue_graph/dialogue_editor.gd:857-981, 1016-1090`

**条件：**

- `types` 增加 `"skill"`、`"stat"`（`_build_condition_row:871`）。
- 把 `_parse_cond_value` / `_default_cond_value` 的 `"num"` 分支扩展为 `"num" / "skill" / "stat"`，值按数字解析，默认 0。
- 变量名输入框的 tooltip 分别提示“技能名（如 侦查）”/“属性或派生值（STR/HP/SAN/LUCK）”。
- 删除/新增逻辑不变。

**效果：**

- `types` 增加 `"check"`。
- 选中 `check` 时：
  - 操作下拉变为 `["regular", "hard", "extreme"]`；
  - 变量输入框 = 技能名；
  - 值输入框 = 结果变量名（默认 `check_result`）；
  - 数组写为 `["check", 技能名, 难度, 结果变量名]`。
- 切回 `flag/num/str` 时恢复原操作集合，并修正数组长度（避免脏数组导致运行时崩）。

**手动验收：**

1. 打开对话图编辑器，选一个节点。
2. 节点级“＋状态”→ 类型选 `check` → 填 `侦查 / regular / check_look` → 保存。
3. 打开 `Text.json` 确认数组正确。
4. 新建选项 → “＋条件”→ 类型选 `skill` → `侦查 >= 50` → 保存。
5. 重新加载图，Inspector 显示正确；游戏里选项按条件显示。

**Commit**

```bash
git add addons/dialogue_graph/dialogue_editor.gd
git commit -m "feat: edit CoC skill checks in dialogue graph editor"
```

---

### Task 15: 演示对话、全量测试与文档

**Files:**
- Create: `Text/DialogueChecksDemo.json`
- Modify: `tests/run_tests.gd`
- Modify: `docs/plans/2026-11-19-character-system-coc7e.md`（勾选完成情况）

**Step 1: 写演示对话**

```json
[
  {
	"Scene": "Demo",
	"DialogueName": "Check.001",
	"attributes": {"name": "叙述", "pid": 1},
	"content": "你俯身检查地上的痕迹。",
	"links": "Check.002",
	"set": [["check", "侦查", "regular", "check_look"]]
  },
  {
	"Scene": "Demo",
	"DialogueName": "Check.002",
	"attributes": {"name": "叙述", "pid": 1},
	"content": "（按调查结果推进）",
	"links": null,
	"choices": [
	  {"text": "你发现了关键线索。", "links": null, "if": [["num", "check_look", ">=", 2]]},
	  {"text": "你什么也没发现。", "links": null, "if": [["num", "check_look", "<", 2]]}
	]
  }
]
```

**Step 2: 运行全量测试**

```bash
"$GODOT" --headless --path . --script res://tests/run_tests.gd
```

预期：`failures=0`、`ALL TESTS PASSED`，新增测试全部计入 `checks`。

**Step 3: 手动验收清单**

- [ ] 老角色数据（无 sheet）能正常加载、编辑、保存。
- [ ] 新建调查员：属性/年龄/职业/技能点/信用评级校验全部生效。
- [ ] 编辑器重开后数据一致；未知字段未丢失。
- [ ] 对话检定弹卡，成功/失败分支正确。
- [ ] 条件 `skill`/`stat` 在选项中生效。
- [ ] 对话图编辑器的 `check`/`skill` 配置可保存、可重载。
- [ ] 现有对话流程（`Text/Text.json`）不受影响。

**Step 4: Commit**

```bash
git add Text/DialogueChecksDemo.json tests/run_tests.gd docs/plans/2026-11-19-character-system-coc7e.md
git commit -m "test: add CoC check demo and finish character system plan"
```

---

## 7. 验收标准

1. **数据兼容**：`Text/Characters.json` 旧条目不加 `sheet` 也能加载；编辑器保存不丢未知字段。
2. **规则正确**：属性/派生值/DB/年龄/技能点/成功等级与大失败阈值符合第 4 节，测试覆盖边界值。
3. **创建可用**：能通过向导创建一个合法调查员，非法输入无法保存。
4. **对话可用**：节点级 `check`（被动）在台词打完后自动掷骰，选项级 `check`（主动）点选后掷骰；成功/失败跳转正确；`skill`/`stat` 条件按角色卡求值。
5. **编辑器可用**：角色编辑器能编辑完整角色卡；对话图编辑器能配置新条件和效果。
6. **零回归**：现有测试全过，`Text/Text.json` 对话照常运行。

---

## 8. 风险与回滚

| 风险 | 缓解 |
|---|---|
| `class_name` 新脚本在 headless 首次运行未注册 | 测试用 `preload`；必要时先用编辑器打开项目一次 |
| 角色编辑器 UI 膨胀难维护 | 拆出 `sheet_panel.gd` / `creation_wizard.gd`，主编辑器只做集成 |
| 中文字符串比较/技能名拼写不一致 | 所有技能名以 `CoCData.json` 为唯一来源；UI 下拉不手填 |
| 检定被重复触发 | 节点/选项进入时只掷一次；`if` 条件只读结果变量，不掷骰；结果卡期间锁住推进 |
| 导出版 `res://` 只读 | 角色卡只在编辑器写；运行时状态留给 `user://` 存档（本期不做） |
| 规则书数据录入错误 | 本计划第 3、4 节已核对规则书；新增数据必须写测试断言 |

**回滚：** 所有新文件独立；移除 `sheet` 字段与 `GameState` 新分支即可回到现状。数据文件只增可选字段，不需要迁移。

---

## 9. 后续迭代（不在本期）

1. 3D 骰子：监听 `GameState.check_resolved`，用 `resources/Model/dice.glb` 做物理动画，结果仍以逻辑值为准。
2. 运行时 HP/MP/SAN/LUCK：`GameState` 增加 `actors` 状态树，存档写 `user://`。
3. 理智与疯狂、战斗、伤害。
4. 对抗检定与孤注一掷 UI。
5. NPC/怪物数据卡；调查员手册中的扩展职业（本期的 28 个范例职业已覆盖规则书第三章）。
6. 从规则书 Markdown 自动抽取技能/职业数据（人工校对后合并）。

---

## 10. 使用手册（当前实现）

### 10.1 角色数据与玩家角色

角色仍以 `Text/Characters.json` 为唯一真源；调查员数据放在可选的 `sheet` 字段里：

```json
{
  "pid": 1,
  "name": "Moss",
  "color": "#7fb3ff",
  "avatar": "",
  "is_player": true,
  "sheet": {
    "system": "coc7e",
    "age": 30,
    "occupation": "记者",
    "point_formula": 0,
    "credit_rating": 15,
    "characteristics": {
      "STR": 50, "CON": 50, "SIZ": 50, "DEX": 50,
      "APP": 50, "INT": 50, "POW": 50, "EDU": 50
    },
    "luck": 50,
    "skills": {"侦查": 60, "聆听": 45},
    "background": {
      "description": "", "beliefs": "", "people": "",
      "locations": "", "possessions": "", "traits": ""
    }
  }
}
```

规则：

- `is_player: true` 是玩家角色；最多一个。
- 没有 `is_player` 时，`CharacterDB.active()` 回退到**第一个带 `sheet` 的角色**；再没有就回退到列表第一个。
- `skills` 只写与基础值不同的技能；读取时缺省回退到 `Text/CoCData.json` 的基础值。
- `闪避` 的基础值是 `DEX/2`，`母语` 是 `EDU`，`信用评级` 直接读 `credit_rating`。
- `sheet` 可选，老角色不加也能正常加载；用角色编辑器保存后会补上。

**推荐创建流程：**

1. Godot 编辑器 → **Project → Tools → 打开角色编辑器**
2. 选中角色，填写上方身份字段（PID / 名字 / 颜色 / 立绘）
3. 下方「调查员」面板 → **创建向导…** 或「生成空白角色卡」
4. 勾选「玩家角色」→ **保存角色表**

创建向导会：掷属性、应用年龄调整（EDU 增强检定、15–19 幸运双掷）、选职业/公式/信用评级、选职业选择组，并自动分配本职/兴趣点。创建后可在面板里直接改属性、技能总值和背景。

### 10.2 被动检定（节点级）

放在节点上，进入节点、**台词打完后自动掷骰**。适合聆听、灵感、侦查到异常之类的“守秘人主动要求”的检定。

```json
{
  "DialogueName": "Hall.003",
  "content": "你停下脚步，侧耳倾听。",
  "links": "Hall.004",
  "check": {
    "skill": "聆听",
    "difficulty": "regular",
    "bonus": 0,
    "penalty": 0,
    "success": "Hall.003a",
    "failure": "Hall.003b"
  }
}
```

流程：

1. 显示台词并打字
2. 打完（或玩家跳过打字）后自动掷 D100
3. 弹结果卡：技能、D100、目标、成功等级
4. 点“继续” → 按 `success` / `failure` 跳转
5. 两个目标留空 → 回退到节点的 `links`

限制：

- 被动检定节点不要再放 `choices`，运行时检定优先，选项不会显示（校验器会警告）。
- 结局节点上的检定不会执行（校验器会警告）。

### 10.3 主动检定（选项级）

放在选项上，**玩家点选后才掷骰**。适合“搜查书桌（侦查）”“说服守卫（说服）”这类玩家主动尝试。

```json
{
  "DialogueName": "Desk.001",
  "content": "房间中央有一张落满灰尘的书桌。",
  "links": null,
  "choices": [
    {
      "text": "搜查书桌（侦查）",
      "links": null,
      "check": {
        "skill": "侦查",
        "difficulty": "regular",
        "bonus": 0,
        "penalty": 0,
        "success": "Desk.001a",
        "failure": "Desk.001b"
      }
    },
    {"text": "离开房间", "links": "Desk.010"}
  ]
}
```

流程：

1. 选项被点选 → 先执行选项级 `set`
2. 掷 D100 → 结果卡
3. 点“继续” → 按 `success` / `failure` 跳转
4. 目标留空 → 回退到选项的 `links`

普通选项（没有 `check`）保持原行为，直接走 `links`。

### 10.4 运行时与结果卡

统一入口在 `GameState`：

```gdscript
var result := GameState.roll_check("侦查", "regular", 0, 0)
```

返回：

```gdscript
{
  "skill": "侦查",
  "roll": 42,
  "target": 60,
  "level": 2,              # 0 大失败 … 5 大成功
  "level_name": "常规成功",
  "success": true,
  "difficulty": "regular",
  "bonus": 0,
  "penalty": 0
}
```

同时发出：

```gdscript
GameState.check_resolved(result)
```

`Dode/mainpanle.gd` 监听它并弹 `Dode/CheckPopup.gd`；以后接 3D 骰子只需要换监听者，不改对话逻辑。

没有可用角色卡时 `roll_check` 返回 `{"error": "no_sheet"}`，对话直接走失败目标，不弹结果卡。

**兼容旧数据：** 节点/选项的 `set` 里仍可使用：

```json
["check", "侦查", "regular", "look_result"]
```

它会写入 `look_result`（等级）、`look_result_success`、`look_result_roll`，但不会自动分支；分支仍需在后续节点用 `if` 判断。新内容建议用上面的 `check` 对象。

### 10.5 编辑器操作

**角色编辑器：**

- 打开：Project → Tools → 打开角色编辑器
- 上方：PID / 名字 / 颜色 / 立绘 / 预览
- 下方调查员面板：玩家角色、年龄、职业、信用评级、属性/幸运、派生值、技能（搜索 + 按家族分组）、背景
- 保存前会校验：属性 1–99、年龄 15–89、技能 0–99、职业信用区间、最多一个玩家角色

**对话图编辑器：**

- 选中节点 → Inspector 里的「节点检定（进入自动掷，被动）」
- 选中选项 → Inspector 里的「选项检定（点选后掷，主动）」
- 勾选“启用检定”后填写：技能、难度、奖励/惩罚骰、成功目标、失败目标
- 节点/选项会显示 `✓ 成功→` 和 `✗ 失败→` 两个端口，可以直接拖线
- 校验器会检查：技能为空、难度非法、目标悬空、检定与 `choices`/`ending` 冲突

### 10.6 条件 / 效果速查

**条件 `if`：**

| 类型 | 示例 | 读取来源 |
|---|---|---|
| `flag` | `["flag", "has_chip", "==", true]` | `GameState.vars` |
| `num` | `["num", "trust", ">=", 2]` | `GameState.vars` |
| `str` | `["str", "route", "==", "left"]` | `GameState.vars` |
| `skill` | `["skill", "侦查", ">=", 50]` | 当前玩家角色卡 |
| `stat` | `["stat", "SAN", ">=", 30]` | 属性或派生值：STR/CON/…、HP/MP/SAN/MOV/BUILD/LUCK |

`skill` / `stat` 没有角色卡时返回 false。

**效果 `set`：**

| 类型 | 示例 |
|---|---|
| `flag` | `["flag", "met_moss", "set", true]` |
| `num` | `["num", "trust", "add", 1]` |
| `str` | `["str", "route", "set", "left"]` |
| `check`（兼容） | `["check", "侦查", "regular", "look_result"]` |

### 10.7 测试与演示

```bash
GODOT="/d/Software/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe"
"$GODOT" --headless --path . --editor --quit          # 新脚本后先扫描全局类
"$GODOT" --headless --path . --script res://tests/run_tests.gd
```

当前预期：`checks=206 failures=0`、`ALL TESTS PASSED`。

**检定演示：** `Text/DialogueChecksDemo.json`

1. 确认至少有一个角色带 `sheet`（当前数据里 Moss / 七夏 / 林岚 都有）
2. 打开 `Scene/mainpanle.tscn`，临时设置：
   - `dialogue_path = res://Text/DialogueChecksDemo.json`
   - `auto_start_entry = Demo.001`
3. F6 运行：
   - Demo.001 → 聆听被动检定 → 结果卡 → 成功/失败台词
   - Demo.002 → 选“搜查书桌（侦查）” → 主动检定 → 成功/失败台词
4. 验收后还原场景里的临时设置

### 10.8 已知限制

- 结果卡目前必须点“继续”；没有自动关闭或 3D 骰子动画。
- 主动检定的技能名写在选项文案里（如“搜查书桌（侦查）”），编辑器不会自动追加。
- 创建向导自动分配技能点；调查员面板不强制校验本职/兴趣预算，只校验数值范围。
- 运行时 HP/MP/SAN/LUCK 的当前值还没有独立存档；本期只做角色卡上限与检定。
- 对抗检定、孤注一掷、花费幸运值、理智/战斗/魔法尚未接入 UI。
- `check` 与 `choices` / `ending` 同时存在时，运行时优先级固定（检定优先 / 结局优先），校验器会给警告。
