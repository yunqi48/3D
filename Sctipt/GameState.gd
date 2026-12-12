extends Node

## 全局剧情状态（autoload 单例，project.godot 里注册）
## 扁平 name->value 存储；kind（bool/num/str）由条件/效果里的访问点携带，无需嵌套。
## 旧数据里的 "flag" 仍按 bool 处理。
## 存档：user://save_data.json（JsonHelper 读写，复用现有工具）

const SAVE_PATH := "user://save_data.json"
const GLOBAL_STATES_PATH := "res://Text/GlobalStates.json"
const STATES_DIR := "res://Text/States"

const SheetScript = preload("res://Sctipt/CoC/CharacterSheet.gd")
const DiceScript = preload("res://Sctipt/CoC/CoCDice.gd")
const RulesScript = preload("res://Sctipt/CoC/CoCRules.gd")

## 检定结束时发出，表现层（结果卡/3D 骰子）只监听这个信号。
signal check_resolved(result: Dictionary)

## 任一剧情变量发生变化时发出，供场景表现刷新。
signal state_changed(var_name: String, old_value, new_value)

## 角色卡技能/属性等非 GameState.vars 的数据发生变化时发出。
## 目前 CharacterSheet 是只读的；未来加入 SAN/技能成长后由修改点调用 notify_sheet_changed()。
signal sheet_changed

## 由 CharacterDB 注入；测试可替换成固定角色卡。
var sheet_provider: Callable

## 所有剧情变量：name -> bool / float / String
var vars: Dictionary = {}


func _ready() -> void:
	if not sheet_provider.is_valid():
		sheet_provider = func(): return CharacterDB.active_sheet()
	# 不自动 load_save()：当前没有主菜单，直接读旧档会让分支变量污染新局。
	# 状态目前只做单向记录（结局），record_ending() 自己会存档。
	print("[GameState] 存档路径: %s" % ProjectSettings.globalize_path(SAVE_PATH))


# ===== 变量默认值 =====

## 用状态定义文件（全局 + 场景）里的 default 补齐 vars。
## 已经存在的运行值不会被覆盖，所以重复进入场景不会重置剧情进度。
func apply_state_defaults(scene_id: String, states_path := "") -> void:
	_merge_state_defaults(GLOBAL_STATES_PATH)
	var target := states_path.strip_edges()
	if target.is_empty() and not scene_id.strip_edges().is_empty():
		target = "%s/%s.json" % [STATES_DIR, _state_file_safe(scene_id)]
	_merge_state_defaults(target)


func _merge_state_defaults(path: String) -> void:
	if path.is_empty() or not FileAccess.file_exists(path):
		return
	var raw = JsonHelper.read_json_file(path)
	if not (raw is Dictionary):
		return
	var variables = raw.get("variables", [])
	if not (variables is Array):
		return
	for item in variables:
		if not (item is Dictionary):
			continue
		var var_name := str(item.get("name", "")).strip_edges()
		if var_name.is_empty() or vars.has(var_name):
			continue
		vars[var_name] = item.get("default", false)


func _state_file_safe(id: String) -> String:
	var out := id.strip_edges()
	for bad in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|", " "]:
		out = out.replace(bad, "_")
	return out if not out.is_empty() else "scene"


# ===== 条件求值 =====

# 多条条件全部 AND；空数组 / 无 if = true（旧选项永远显示）
# context 可选：{"unlocked": {"spot": true, ...}}，用于支持 unlocked 条件。
func evaluate_conditions(conds: Array, context: Dictionary = {}) -> bool:
	for cond in conds:
		if not evaluate_condition(cond, context):
			return false
	return true


# 单条条件 [kind, name, op, value]。
# bool/num/str 读 GameState.vars；skill/stat 读当前角色卡（变量缺失 -> false）。
# unlocked 读 context["unlocked"]；默认空 context 时行为与旧版一致。
# 旧数据里的 "flag" 仍按 bool 处理。
func evaluate_condition(cond, context: Dictionary = {}) -> bool:
	if not (cond is Array) or cond.size() < 4:
		return false
	var kind := str(cond[0])
	var var_name := str(cond[1])
	var op := str(cond[2])
	var expected = cond[3]
	match kind:
		"bool", "flag":
			if not vars.has(var_name):
				return false
			return _compare_flag(bool(vars[var_name]), bool(expected), op)
		"num":
			if not vars.has(var_name):
				return false
			return _compare_num(float(vars[var_name]), float(expected), op)
		"str":
			if not vars.has(var_name):
				return false
			return _compare_str(str(vars[var_name]), str(expected), op)
		"unlocked":
			var unlocked: Dictionary = context.get("unlocked", {})
			return _compare_flag(bool(unlocked.get(var_name, false)), bool(expected), op)
		"skill":
			var s = _active_sheet()
			if s == null:
				return false
			return _compare_num(float(s.skill_value(var_name)), float(expected), op)
		"stat":
			var s = _active_sheet()
			if s == null:
				return false
			return _compare_num(float(_stat_value(s, var_name)), float(expected), op)
	return false


## 角色卡/派生数据变化时由修改方显式调用，通知探索/UI 重新评估。
func notify_sheet_changed() -> void:
	sheet_changed.emit()


func _active_sheet():
	if not sheet_provider.is_valid():
		# --script 测试模式下 autoload 的 _ready 可能不执行，这里兜底注入默认来源。
		sheet_provider = func(): return CharacterDB.active_sheet()
	return sheet_provider.call()


func _stat_value(s, stat_name: String) -> int:
	match stat_name:
		"HP", "MP", "SAN", "MOV", "BUILD":
			return int(s.derived().get(stat_name, 0))
		"LUCK":
			return int(s.luck())
		_:
			return int(s.characteristic(stat_name))


func _compare_flag(a: bool, b: bool, op: String) -> bool:
	match op:
		"==": return a == b
		"!=": return a != b
	return false


func _compare_num(a: float, b: float, op: String) -> bool:
	match op:
		"==": return is_equal_approx(a, b)
		"!=": return not is_equal_approx(a, b)
		">": return a > b
		"<": return a < b
		">=": return a >= b
		"<=": return a <= b
	return false


func _compare_str(a: String, b: String, op: String) -> bool:
	match op:
		"==": return a == b
		"!=": return a != b
		">": return a > b
		"<": return a < b
		">=": return a >= b
		"<=": return a <= b
	return false


# ===== 状态改写 =====

# 效果数组 [kind, name, op, value?]；空 = no-op
func apply_effects(effects: Array) -> void:
	for e in effects:
		if not (e is Array) or e.is_empty():
			continue
		var kind := str(e[0])
		var var_name := str(e[1])
		var op := str(e[2]) if e.size() > 2 else "set"
		var value = e[3] if e.size() > 3 else null
		match kind:
			"bool", "flag":
				if op == "set":
					_set_var(var_name, bool(value))
				elif op == "toggle":
					_set_var(var_name, not bool(vars.get(var_name, false)))
			"num":
				if op == "set":
					_set_var(var_name, float(value))
				elif op == "add":
					_set_var(var_name, float(vars.get(var_name, 0.0)) + float(value))
			"str":
				_set_var(var_name, str(value))
			"check":
				_run_check(var_name, op, str(value))


## 掷一次技能检定并发出 check_resolved。没有角色卡时返回 {"error": "no_sheet"}。
## 这是对话节点/选项检定的公共入口；旧的 set 效果 check 也走这里。
func roll_check(skill_name: String, difficulty: String, bonus := 0, penalty := 0) -> Dictionary:
	var s = _active_sheet()
	if s == null:
		push_warning("检定没有可用角色卡")
		return {"error": "no_sheet"}
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var dice: Dictionary = DiceScript.d100(rng, bonus, penalty)
	var result: Dictionary = RulesScript.level_for(int(dice["value"]), s.skill_value(skill_name), difficulty)
	result["skill"] = skill_name
	result["roll"] = int(dice["value"])
	result["difficulty"] = difficulty
	result["bonus"] = bonus
	result["penalty"] = penalty
	check_resolved.emit(result)
	return result


## 旧式效果：["check", 技能名, 难度, 结果变量名]，兼容已有数据。
func _run_check(skill_name: String, difficulty: String, store_var: String) -> void:
	var result := roll_check(skill_name, difficulty)
	if result.has("error"):
		return
	result["store_var"] = store_var
	_set_var(store_var, int(result["level"]))
	_set_var(store_var + "_success", bool(result["success"]))
	_set_var(store_var + "_roll", int(result["roll"]))


# 统一写入入口：所有变量改动都走这里，自动打印变动（供 Debug 全局监视）
func _set_var(var_name: String, value) -> void:
	var old = vars.get(var_name, null)
	vars[var_name] = value
	if old != value:
		state_changed.emit(var_name, old, value)
		var dbg := get_node_or_null("/root/Debug") if is_inside_tree() else null
		if dbg != null and dbg.has_method("log_change"):
			dbg.log_change(var_name, old, value, "GameState")


# ===== 结局 =====

# 记录已达成结局并立即存档
func record_ending(ending_id: String) -> void:
	if ending_id.is_empty():
		return
	var endings: Array = vars.get("endings", []).duplicate()
	if not endings.has(ending_id):
		endings.append(ending_id)
	_set_var("endings", endings)
	_set_var("last_ending", ending_id)
	save()


# ===== 存档 =====

func save() -> void:
	JsonHelper.save_json_file(SAVE_PATH, vars)


func load_save() -> void:
	var data = JsonHelper.read_json_file(SAVE_PATH)
	if data is Dictionary:
		vars = data
		Debug.log_change("(vars)", "读档前", "已加载 %d 项" % data.size(), "GameState")
