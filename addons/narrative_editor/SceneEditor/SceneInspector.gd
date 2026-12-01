class_name NarrativeSceneInspector
extends VBoxContainer

## 第一层场景 Inspector：场景属性 + 出向转场。
## 只修改 SceneDatabase 里的 Dictionary，并发出信号；保存/刷新由 SceneEditor 负责。

signal changed(refresh_scene: bool)
signal open_scene_requested(scene_id: String)
signal transition_add_requested(from_id: String, to_id: String)
signal transition_remove_requested(from_id: String, to_id: String)

const CONDITION_EDITOR := preload("res://addons/narrative_editor/Shared/ConditionEditor.gd")

var _db
var scene_id := ""


func setup(db, id: String) -> void:
	_db = db
	scene_id = id
	_rebuild()


func _rebuild() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	if _db == null or scene_id.is_empty():
		_add_hint("在左侧或画布中选择一个场景")
		return
	var scene: Dictionary = _db.scene(scene_id)
	if scene.is_empty():
		if _db.has_graph_node(scene_id):
			_build_special(_db.graph_node(scene_id))
		else:
			_add_hint("场景不存在: " + scene_id)
		return

	var title := Label.new()
	title.text = "场景 · %s" % scene_id
	title.add_theme_font_size_override("font_size", 20)
	add_child(title)

	_line_field("场景 ID", scene_id, Callable(), false)
	var on_name := func(t: String) -> void:
		scene["name"] = t.strip_edges()
	var on_entry := func(t: String) -> void:
		scene["entry_dialogue_id"] = t.strip_edges()
	_line_field("名称", str(scene.get("name", "")), on_name, true, true)
	_line_field("场景路径", str(scene.get("path", "")), func(t: String) -> void:
		scene["path"] = t.strip_edges())
	_line_field("入口对话", str(scene.get("entry_dialogue_id", "")), on_entry, true, true)

	var files = scene.get("files", {})
	if not (files is Dictionary):
		files = {}
		scene["files"] = files
	_line_field("对话文件", str(files.get("dialogue", "")), func(t: String) -> void:
		files["dialogue"] = t.strip_edges())
	_line_field("交互文件", str(files.get("interactions", "")), func(t: String) -> void:
		files["interactions"] = t.strip_edges())
	_line_field("状态文件", str(files.get("states", "")), func(t: String) -> void:
		files["states"] = t.strip_edges())

	var notes_label := Label.new()
	notes_label.text = "备注"
	add_child(notes_label)
	var notes := TextEdit.new()
	notes.text = str(scene.get("notes", ""))
	notes.custom_minimum_size = Vector2(0, 72)
	notes.text_changed.connect(func() -> void:
		scene["notes"] = notes.text
		changed.emit(false))
	add_child(notes)

	var open_btn := Button.new()
	open_btn.text = "进入场景工作区 →"
	open_btn.pressed.connect(func() -> void: open_scene_requested.emit(scene_id))
	add_child(open_btn)

	_build_transitions()


func _build_special(node: Dictionary) -> void:
	var kind := str(node.get("kind", ""))
	var title := Label.new()
	title.text = "开始节点" if kind == "start" else "结束节点"
	title.add_theme_font_size_override("font_size", 20)
	add_child(title)

	_line_field("节点 ID", scene_id, Callable(), false)
	_line_field("类型", "开始" if kind == "start" else "结束", Callable(), false)

	if kind == "start":
		var text_label := Label.new()
		text_label.text = "主场景开始文本"
		add_child(text_label)
		var text_edit := TextEdit.new()
		text_edit.text = str(node.get("text", ""))
		text_edit.custom_minimum_size = Vector2(0, 110)
		text_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
		text_edit.text_changed.connect(func() -> void:
			node["text"] = text_edit.text
			changed.emit(true))
		add_child(text_edit)
		_build_transitions()
		return

	_add_hint("流程终点：没有出口转场。")
	_add_hint("入向转场：")
	var incoming: Array = _db.transitions_to(scene_id)
	if incoming.is_empty():
		_add_hint("（暂无）")
	else:
		for tr in incoming:
			_add_hint("%s → 结束" % str(tr.get("from", "")))


func _build_transitions() -> void:
	var header := Label.new()
	header.text = "— 转场 —"
	add_child(header)

	var outgoing: Array = _db.transitions_from(scene_id)
	if outgoing.is_empty():
		_add_hint("暂无转场。可从画布右侧引脚拖线，或在下方添加。")
	for tr in outgoing:
		var transition: Dictionary = tr
		var target := str(transition.get("to", ""))
		var row := HBoxContainer.new()
		add_child(row)

		var target_label := Label.new()
		target_label.text = "→ %s" % target
		target_label.custom_minimum_size = Vector2(96, 0)
		row.add_child(target_label)

		var label_edit := LineEdit.new()
		label_edit.text = str(transition.get("label", ""))
		label_edit.placeholder_text = "转场标签"
		label_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label_edit.text_submitted.connect(func(t: String) -> void:
			transition["label"] = t
			changed.emit(false))
		label_edit.focus_exited.connect(func() -> void:
			transition["label"] = label_edit.text
			changed.emit(false))
		row.add_child(label_edit)

		var cond_btn := Button.new()
		cond_btn.text = _condition_summary(transition)
		cond_btn.tooltip_text = "编辑转场条件"
		var tr_ref := transition
		var btn_ref := cond_btn
		cond_btn.pressed.connect(func() -> void: _open_condition_editor(tr_ref, btn_ref))
		row.add_child(cond_btn)

		var del := Button.new()
		del.text = "×"
		del.tooltip_text = "删除这条转场"
		del.pressed.connect(func() -> void: transition_remove_requested.emit(scene_id, target))
		row.add_child(del)

	var node: Dictionary = _db.graph_node(scene_id)
	if str(node.get("kind", "scene")) == "end":
		return

	var others: Array[String] = []
	for item in _db.scenes:
		if not (item is Dictionary):
			continue
		var id := str(item.get("scene_id", ""))
		if not id.is_empty() and id != scene_id:
			others.append(id)
	if not others.has("__end__"):
		others.append("__end__")
	if others.is_empty():
		return

	var add_row := HBoxContainer.new()
	add_child(add_row)
	var target_opt := OptionButton.new()
	target_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for id in others:
		target_opt.add_item(id)
	add_row.add_child(target_opt)
	var add_btn := Button.new()
	add_btn.text = "＋ 添加转场"
	add_btn.pressed.connect(func() -> void:
		if target_opt.item_count > 0:
			transition_add_requested.emit(scene_id, target_opt.get_item_text(target_opt.selected)))
	add_row.add_child(add_btn)


func _line_field(label_text: String, value: String, on_commit: Callable, editable := true, refresh_scene := false) -> LineEdit:
	var row := HBoxContainer.new()
	add_child(row)
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size = Vector2(96, 0)
	row.add_child(label)
	var edit := LineEdit.new()
	edit.text = value
	edit.editable = editable
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if editable:
		var commit := func(t: String) -> void:
			on_commit.call(t)
			changed.emit(refresh_scene)
		edit.text_submitted.connect(commit)
		edit.focus_exited.connect(func() -> void: commit.call(edit.text))
	row.add_child(edit)
	return edit


func _add_hint(text: String) -> void:
	var hint := Label.new()
	hint.text = text
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", Color("9aa0a6"))
	add_child(hint)


func _condition_summary(tr: Dictionary) -> String:
	var conds = tr.get("if", [])
	if not (conds is Array) or conds.is_empty():
		return "无条件"
	var text := "条件 %d 条" % conds.size()
	var first = conds[0]
	if first is Array and first.size() >= 4:
		text = "%s %s %s %s" % [str(first[0]), str(first[1]), str(first[2]), str(first[3])]
		if conds.size() > 1:
			text += " +%d" % (conds.size() - 1)
	return text


func _open_condition_editor(tr: Dictionary, button: Button) -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "转场条件 · %s → %s" % [scene_id, str(tr.get("to", ""))]
	dialog.min_size = Vector2i(760, 360)
	add_child(dialog)
	var editor = CONDITION_EDITOR.new()
	editor.setup(tr.get("if", []))
	editor.changed.connect(func(conds: Array) -> void:
		tr["if"] = conds
		button.text = _condition_summary(tr)
		changed.emit(false))
	dialog.add_child(editor)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.popup_centered(Vector2i(760, 360))
