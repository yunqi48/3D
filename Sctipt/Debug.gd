extends Node

## 全局调试单例（autoload）。
## 用途：
##   1) 数据变动自动打印：任何地方调 Debug.log_change(name, old, new, source)；
##      GameState 已在每次写入时自动调用，无需手写。
##   2) 显示所有属性：按 F3，或代码里调 Debug.dump_all()。
##   3) 开关：按 F4 切换 enabled（关掉后不再打印变动，dump 仍可用）。
##   4) 叙事诊断日志：Debug.narrative(category, message, data)。
##      同时打印到 Output 并追加到 user://narrative_debug.log，方便对照
##      “场景编辑器里的配置”和“游戏里实际走了哪条路径”。
##      F5 切换叙事日志开关。

## 总开关
var enabled: bool = true

## 只监视这些变量名（空 = 监视全部）。例：watch_filter = ["hp", "score"]
var watch_filter: Array[String] = []

## 叙事诊断日志开关（与 enabled 独立）
var narrative_enabled: bool = true

## 每次运行覆盖写入；路径见 narrative_path()。
const NARRATIVE_LOG_PATH := "user://narrative_debug.log"

const KEY_DUMP := KEY_F3
const KEY_TOGGLE := KEY_F4
const KEY_NARRATIVE_TOGGLE := KEY_F5

var _narrative_file: FileAccess


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	print("[Debug] 调试就绪：F3=显示所有属性，F4=开关变动打印，F5=开关叙事日志")
	_open_narrative_file()


func _exit_tree() -> void:
	if _narrative_file != null:
		_narrative_file.flush()
		_narrative_file.close()
		_narrative_file = null


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if event.keycode == KEY_DUMP:
		dump_all()
	elif event.keycode == KEY_TOGGLE:
		enabled = not enabled
		print("[Debug] 变动打印已%s" % ("开启" if enabled else "关闭"))
	elif event.keycode == KEY_NARRATIVE_TOGGLE:
		narrative_enabled = not narrative_enabled
		print("[Debug] 叙事日志已%s（%s）" % [
			"开启" if narrative_enabled else "关闭",
			narrative_path()])


## 数据变动时打印。source 标识来源（如 "GameState"）。
func log_change(var_name: String, old_value, new_value, source: String = "") -> void:
	if not enabled:
		return
	if not watch_filter.is_empty() and not watch_filter.has(var_name):
		return
	print("[Debug][%s] %s: %s -> %s" % [source, var_name, old_value, new_value])
	# 状态变化也写进叙事日志，便于和对话/等待节点按时间顺序对照。
	_write_narrative_line("state", "%s.%s: %s -> %s" % [source, var_name, old_value, new_value])


## 直接打印一个值（类似 print，但受 enabled 开关控制）。
func log(value, label: String = "") -> void:
	if not enabled:
		return
	if label.is_empty():
		print("[Debug] ", value)
	else:
		print("[Debug][%s] %s" % [label, value])


## 叙事诊断日志：打印 + 写入文件。
## category 建议：dialogue / wait / state / hotspot / interaction / transition / scene。
func narrative(category: String, message: String, data = null) -> void:
	if not narrative_enabled:
		return
	var line := _narrative_line(category, message, data)
	print(line)
	_write_narrative_line_raw(line)


## 日志文件的绝对路径（运行时会打印在 Output，方便直接打开）。
func narrative_path() -> String:
	return ProjectSettings.globalize_path(NARRATIVE_LOG_PATH)


## 显示所有属性（当前 = GameState 的全部剧情变量）
func dump_all() -> void:
	print("================ [Debug] 全部剧情变量 ================")
	var vars: Dictionary = GameState.vars
	if vars.is_empty():
		print("  （空，还没有任何变量）")
	else:
		for key in vars.keys():
			var v = vars[key]
			print("  %s = %s   [%s]" % [key, v, type_string(typeof(v))])
	print("================ 共 %d 个变量 ================" % vars.size())


# ---------- 叙事日志内部实现 ----------

func _open_narrative_file() -> void:
	# 已经被懒加载打开过就不要再次以 WRITE 截断（headless 测试里日志可能早于 _ready）。
	if not narrative_enabled or _narrative_file != null:
		return
	_narrative_file = FileAccess.open(NARRATIVE_LOG_PATH, FileAccess.WRITE)
	if _narrative_file == null:
		push_warning("[Debug] 无法打开叙事日志: %s" % narrative_path())
		return
	print("[Debug] 叙事诊断日志: %s" % narrative_path())
	_narrative_file.store_line("=== narrative log start %s ===" % _timestamp())
	_narrative_file.flush()


func _narrative_line(category: String, message: String, data = null) -> String:
	var line := "[%s][%s] %s" % [_timestamp(), category, message]
	if data != null:
		line += " " + JSON.stringify(data)
	return line


func _write_narrative_line(category: String, message: String, data = null) -> void:
	if not narrative_enabled:
		return
	_write_narrative_line_raw(_narrative_line(category, message, data))


func _write_narrative_line_raw(line: String) -> void:
	if _narrative_file == null:
		_open_narrative_file()
	if _narrative_file == null:
		return
	_narrative_file.store_line(line)
	_narrative_file.flush()


func _timestamp() -> String:
	var ms := Time.get_ticks_msec() % 1000
	return "%s.%03d" % [Time.get_datetime_string_from_system(false, true), ms]
