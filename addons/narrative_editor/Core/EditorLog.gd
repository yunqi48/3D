class_name NarrativeEditorLog
extends RefCounted

## 工具窗口调试日志：同时输出到 Godot Output 和 user://narrative_editor.log。
## 用于确认当前运行的是哪一版脚本，以及双击/路由是否真的触发。

const PATH := "user://narrative_editor.log"


static func write(message: String) -> void:
	var line := "[%s] %s" % [Time.get_datetime_string_from_system(), message]
	print("[NarrativeEditor] ", message)
	var file := FileAccess.open(PATH, FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open(PATH, FileAccess.WRITE)
	else:
		file.seek_end()
	if file != null:
		file.store_line(line)
		file.close()
