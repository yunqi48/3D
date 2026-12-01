class_name NarrativeSceneNode
extends GraphNode

## 第一层节点：普通场景 / 开始 / 结束。
## 普通场景：左进右出；开始：只有出口；结束：只有入口。

signal activated(scene_id: String)

const IN_COLOR := Color("7fb3ff")
const OUT_COLOR := Color("ffb84d")

var scene_id := ""
var node_kind := "scene"
var _entry_label: Label


func setup(scene: Dictionary) -> void:
	scene_id = str(scene.get("scene_id", ""))
	node_kind = str(scene.get("kind", "scene"))
	custom_minimum_size = Vector2(260, 0)
	_refresh(scene)


func _refresh(scene: Dictionary) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	clear_all_slots()

	if node_kind == "start":
		title = "开始"
		add_theme_color_override("title_color", Color("7fd88f"))
		_entry_label = _make_label(_start_text(scene), Color("9aa0a6"))
		# 只有出口，没有入口。
		set_slot(0, false, 0, Color(), true, 0, OUT_COLOR)
		return

	if node_kind == "end":
		title = "结束"
		add_theme_color_override("title_color", Color("c05050"))
		_make_label("流程终点", Color("9aa0a6"))
		# 只有入口，没有出口。
		set_slot(0, true, 0, IN_COLOR, false, 0, Color())
		return

	title = "%s  ·  %s" % [scene_id, str(scene.get("name", scene_id))]
	add_theme_color_override("title_color", Color("e8e6e3"))
	var entry := str(scene.get("entry_dialogue_id", "")).strip_edges()
	_entry_label = _make_label("入口：%s" % (entry if not entry.is_empty() else "未设置"), Color("e8e6e3"))
	# 同一行左右各一个引脚：左进右出。
	set_slot(0, true, 0, IN_COLOR, true, 0, OUT_COLOR)

	var exit_label := _make_label("转场出口", OUT_COLOR)
	exit_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_slot(1, false, 0, Color(), false, 0, Color())


func _make_label(text: String, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", color)
	add_child(label)
	return label


func _start_text(scene: Dictionary) -> String:
	var text := str(scene.get("text", "")).strip_edges()
	if text.is_empty():
		return "主场景开始文本（空）"
	text = text.replace("\n", " ")
	if text.length() > 48:
		return text.substr(0, 48) + "…"
	return text


## Inspector 修改后只刷新显示，不重建端口。
func update_title(scene: Dictionary) -> void:
	if node_kind == "start":
		if _entry_label != null:
			_entry_label.text = _start_text(scene)
		return
	if node_kind == "end":
		return
	title = "%s  ·  %s" % [scene_id, str(scene.get("name", scene_id))]
	var entry := str(scene.get("entry_dialogue_id", "")).strip_edges()
	if _entry_label != null:
		_entry_label.text = "入口：%s" % (entry if not entry.is_empty() else "未设置")


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.double_click and mb.pressed:
			activated.emit(scene_id)
			accept_event()
