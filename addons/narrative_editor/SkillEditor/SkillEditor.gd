extends Control

## 简单的技能配置编辑器：
## - 编辑 Text/Skills.json：技能列表、模式、目标类型、资源消耗、默认技能图；
## - 编辑当前玩家角色卡的资源（HP/MP/SAN/LUCK + 自定义键）；
## - 不编辑 skill_graphs 的内容；拖动型目标图仍在交互 JSON 里维护。
##
## 由场景管理器工具栏打开；也可直接实例化用于测试。

const JSON_SERVICE := preload("res://addons/narrative_editor/Core/JsonService.gd")
const SKILL_CONFIG := preload("res://Sctipt/Skills/SkillConfig.gd")

signal closed

@export_file("*.json") var skills_path := "res://Text/Skills.json"

var _data: Dictionary = {}
var _selected_id := ""
var _dirty := false
var _resources_changed := false

var _list: ItemList
var _form: VBoxContainer
var _status: Label
var _close_dialog: ConfirmationDialog
var _display_edit: LineEdit
var _built := false


func _ready() -> void:
	if _built:
		return
	_built = true
	# 独立运行 SkillEditor.tscn 时也要有鼠标指针。
	if is_inside_tree():
		NarrativeEditorInput.prepare(get_tree())
	_build_ui()
	load_from_disk()


func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 1000

	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.66)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.custom_minimum_size = Vector2(1040, 660)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.055, 0.058, 0.070, 0.98)
	style.set_border_width_all(2)
	style.border_color = Color(1, 1, 1, 0.16)
	style.set_corner_radius_all(10)
	style.content_margin_left = 18
	style.content_margin_top = 14
	style.content_margin_right = 18
	style.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	panel.add_child(root)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	root.add_child(header)
	var title := Label.new()
	title.text = "技能配置"
	title.add_theme_font_size_override("font_size", 22)
	header.add_child(title)
	var path_label := Label.new()
	path_label.text = skills_path
	path_label.add_theme_color_override("font_color", Color("9aa0a6"))
	header.add_child(path_label)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	_add_button(header, "保存", _on_save)
	_add_button(header, "重新加载", _on_reload)
	_add_button(header, "关闭", _on_close)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.split_offset = 260
	root.add_child(split)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(240, 0)
	left.add_theme_constant_override("separation", 6)
	split.add_child(left)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_on_skill_selected)
	left.add_child(_list)
	var list_bar := HBoxContainer.new()
	left.add_child(list_bar)
	_add_button(list_bar, "新增技能", _on_add_skill)
	_add_button(list_bar, "删除技能", _on_delete_skill)

	var right_scroll := ScrollContainer.new()
	right_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(right_scroll)
	_form = VBoxContainer.new()
	_form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_form.add_theme_constant_override("separation", 6)
	right_scroll.add_child(_form)

	_status = Label.new()
	_status.add_theme_color_override("font_color", Color("9aa0a6"))
	root.add_child(_status)

	_close_dialog = ConfirmationDialog.new()
	_close_dialog.title = "未保存的修改"
	_close_dialog.dialog_text = "技能配置有未保存的修改，确定关闭吗？"
	_close_dialog.confirmed.connect(_emit_closed)
	add_child(_close_dialog)


func _add_button(parent: HBoxContainer, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


# ===== 数据 =====

func load_from_disk() -> bool:
	var raw = JSON_SERVICE.read_file(skills_path)
	if not (raw is Dictionary):
		_data = {"version": 1, "skills": {}}
	else:
		_data = raw
	if not (_data.get("skills") is Dictionary):
		_data["skills"] = {}
	_dirty = false
	_selected_id = ""
	_refresh_list()
	_rebuild_form()
	_status.text = "已读取 %s" % skills_path
	return true


func _skills() -> Dictionary:
	return _data.get("skills", {})


func skill_ids() -> Array:
	var ids: Array = _skills().keys()
	ids.sort()
	return ids


func select_skill(skill_id: String) -> void:
	if not _skills().has(skill_id):
		return
	_selected_id = skill_id
	_refresh_list()
	_rebuild_form()


func _refresh_list() -> void:
	if _list == null:
		return
	_list.clear()
	var ids := skill_ids()
	for id in ids:
		var info: Dictionary = _skills().get(id, {})
		var display := str(info.get("display_name", id))
		_list.add_item("%s  ·  %s" % [str(id), display])
		_list.set_item_metadata(_list.item_count - 1, str(id))
	if _selected_id.is_empty() and not ids.is_empty():
		_selected_id = str(ids[0])
	for i in _list.item_count:
		if str(_list.get_item_metadata(i)) == _selected_id:
			_list.select(i)
			break


func _on_skill_selected(index: int) -> void:
	var id := str(_list.get_item_metadata(index))
	if id == _selected_id:
		return
	_selected_id = id
	_rebuild_form()


func _rebuild_form() -> void:
	for child in _form.get_children():
		_form.remove_child(child)
		child.queue_free()
	if _selected_id.is_empty() or not _skills().has(_selected_id):
		_form.add_child(_hint("在左侧选择一个技能，或点「新增技能」。"))
		return
	var info: Dictionary = _skills()[_selected_id]
	info["display_name"] = str(info.get("display_name", _selected_id))
	info["mode"] = str(info.get("mode", "drag"))
	if not (info.get("target_kinds") is Array):
		info["target_kinds"] = ["hotspot"] if info["mode"] == "drag" else []
	if not (info.get("cost") is Dictionary):
		info["cost"] = {"resource": "MP", "amount": 1}
	if not (info.get("interaction") is Dictionary):
		info["interaction"] = {"default_graph": ""}

	var title := Label.new()
	title.text = "技能 · %s" % _selected_id
	title.add_theme_font_size_override("font_size", 18)
	_form.add_child(title)

	var id_edit := _line_field("技能 ID", _selected_id, func(text: String) -> void:
		_rename_skill(_selected_id, text))
	id_edit.editable = true

	_display_edit = _line_field("显示名", str(info.get("display_name", "")), func(text: String) -> void:
		info["display_name"] = text
		_mark_dirty()
		_refresh_list_text())

	var mode_row := HBoxContainer.new()
	_form.add_child(mode_row)
	var mode_label := Label.new()
	mode_label.text = "使用方式"
	mode_label.custom_minimum_size = Vector2(120, 0)
	mode_row.add_child(mode_label)
	var mode_opt := OptionButton.new()
	mode_opt.add_item("拖动型（drag）", 0)
	mode_opt.add_item("即时型（instant）", 1)
	mode_opt.select(0 if str(info.get("mode", "drag")) == "drag" else 1)
	mode_opt.item_selected.connect(func(index: int) -> void:
		info["mode"] = "drag" if index == 0 else "instant"
		if info["mode"] == "drag" and (info.get("target_kinds") as Array).is_empty():
			info["target_kinds"] = ["hotspot"]
		elif info["mode"] == "instant":
			info["target_kinds"] = []
		_mark_dirty()
		_rebuild_form())
	mode_row.add_child(mode_opt)

	var kinds_edit := _line_field("目标类型", _join_target_kinds(info.get("target_kinds", [])), func(text: String) -> void:
		info["target_kinds"] = _parse_target_kinds(text)
		_mark_dirty())
	kinds_edit.placeholder_text = "例如 hotspot, actor；即时型留空"

	var cost: Dictionary = info["cost"]
	_line_field("消耗资源", str(cost.get("resource", "")), func(text: String) -> void:
		cost["resource"] = text.strip_edges()
		_mark_dirty())
	var amount_row := HBoxContainer.new()
	_form.add_child(amount_row)
	var amount_label := Label.new()
	amount_label.text = "消耗数量"
	amount_label.custom_minimum_size = Vector2(120, 0)
	amount_row.add_child(amount_label)
	var amount_spin := SpinBox.new()
	amount_spin.min_value = 0
	amount_spin.max_value = 999
	amount_spin.value = int(cost.get("amount", 0))
	amount_spin.value_changed.connect(func(value: float) -> void:
		cost["amount"] = int(value)
		_mark_dirty())
	amount_row.add_child(amount_spin)

	var interaction: Dictionary = info["interaction"]
	var graph_edit := _line_field("默认技能图", str(interaction.get("default_graph", "")), func(text: String) -> void:
		interaction["default_graph"] = text.strip_edges()
		_mark_dirty())
	graph_edit.placeholder_text = "即时型必填，例如 skill_listen_default；拖动型可留空"

	var hint := ""
	if str(info.get("mode", "drag")) == "instant":
		hint = "即时型必须填写 default_graph；该图需在交互文件顶层 skill_graphs 中存在。"
	else:
		hint = "拖动型的目标图在交互文件 hotspots.<目标>.skill_graphs.<技能> 中维护；default_graph 可留空或作为兜底。"
	_form.add_child(_hint(hint))

	_form.add_child(HSeparator.new())
	_build_resources()


func _refresh_list_text() -> void:
	for i in _list.item_count:
		if str(_list.get_item_metadata(i)) == _selected_id:
			var info: Dictionary = _skills().get(_selected_id, {})
			_list.set_item_text(i, "%s  ·  %s" % [_selected_id, str(info.get("display_name", _selected_id))])
			break


func _line_field(label_text: String, value: String, on_commit: Callable) -> LineEdit:
	var row := HBoxContainer.new()
	_form.add_child(row)
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size = Vector2(120, 0)
	row.add_child(label)
	var edit := LineEdit.new()
	edit.text = value
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.text_submitted.connect(on_commit)
	edit.focus_exited.connect(func() -> void: on_commit.call(edit.text))
	row.add_child(edit)
	return edit


func _hint(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Color("9aa0a6"))
	return label


func _join_target_kinds(kinds: Array) -> String:
	var out: PackedStringArray = []
	for kind in kinds:
		out.append(str(kind))
	return ", ".join(out)


func _parse_target_kinds(text: String) -> Array:
	var out: Array = []
	for part in text.split(",", false):
		var clean := part.strip_edges()
		if not clean.is_empty() and not out.has(clean):
			out.append(clean)
	return out


func _build_resources() -> void:
	var header := Label.new()
	header.text = "玩家资源"
	header.add_theme_font_size_override("font_size", 18)
	_form.add_child(header)
	var sheet = CharacterDB.active_sheet()
	if sheet == null:
		_form.add_child(_hint("当前没有玩家角色卡，无法编辑资源。"))
		return
	_form.add_child(_hint("资源写入角色卡默认数据；编辑器保存调用 save_active()。运行时消耗写入 user://，由 save_runtime() 负责。"))
	var names: Array = ["HP", "MP", "SAN", "LUCK"]
	for name in sheet.resources().keys():
		if not names.has(str(name)):
			names.append(str(name))
	var derived: Dictionary = sheet.derived()
	for name in names:
		var row := HBoxContainer.new()
		_form.add_child(row)
		var label := Label.new()
		label.text = "%s（上限 %s）" % [str(name), str(derived.get(name, "-"))]
		label.custom_minimum_size = Vector2(180, 0)
		row.add_child(label)
		var spin := SpinBox.new()
		spin.min_value = 0
		spin.max_value = 999
		spin.value = sheet.resource_value(str(name))
		spin.value_changed.connect(func(value: float) -> void:
			sheet.set_resource(str(name), int(value))
			_resources_changed = true
			_status.text = "资源 %s = %d（待保存）" % [str(name), int(value)])
		row.add_child(spin)


# ===== 增删 / 保存 =====

func _on_add_skill() -> void:
	var base := "新技能"
	var id := base
	var index := 2
	while _skills().has(id):
		id = "%s%d" % [base, index]
		index += 1
	_skills()[id] = {
		"display_name": id,
		"mode": "drag",
		"target_kinds": ["hotspot"],
		"cost": {"resource": "MP", "amount": 1},
		"interaction": {"default_graph": ""},
	}
	_selected_id = id
	_mark_dirty()
	_refresh_list()
	_rebuild_form()


func _on_delete_skill() -> void:
	if _selected_id.is_empty() or not _skills().has(_selected_id):
		return
	_skills().erase(_selected_id)
	_selected_id = ""
	_mark_dirty()
	_refresh_list()
	_rebuild_form()


func _rename_skill(old_id: String, new_text: String) -> void:
	var new_id := new_text.strip_edges()
	if new_id.is_empty() or new_id == old_id:
		return
	if _skills().has(new_id):
		_status.text = "技能 ID 已存在: " + new_id
		return
	var info = _skills().get(old_id, {})
	_skills().erase(old_id)
	_skills()[new_id] = info
	_selected_id = new_id
	_mark_dirty()
	_refresh_list()
	_rebuild_form()


func _on_save() -> void:
	_data["version"] = int(_data.get("version", 1))
	if not (_data.get("skills") is Dictionary):
		_data["skills"] = {}
	var ok := JSON_SERVICE.save_file(skills_path, _data)
	if ok and skills_path == SKILL_CONFIG.PATH:
		SKILL_CONFIG.reload_from_disk()
	var had_resource_changes := _resources_changed
	var saved_resources := true
	if had_resource_changes:
		saved_resources = CharacterDB.save_active()
		_resources_changed = false
	_dirty = false
	var resource_note := ""
	if had_resource_changes:
		resource_note = "，资源已保存" if saved_resources else "，资源保存失败"
	_status.text = "已保存技能配置" + resource_note


func _on_reload() -> void:
	if _dirty:
		_status.text = "有未保存修改，重新加载会丢弃"
	load_from_disk()


func _on_close() -> void:
	if _dirty:
		_close_dialog.popup_centered()
	else:
		_emit_closed()


func _emit_closed() -> void:
	closed.emit()
	# 独立运行（项目 → 工具 → 打开技能配置）时关闭窗口即退出工具进程。
	if is_inside_tree() and get_tree().current_scene == self:
		get_tree().quit()
	else:
		queue_free()


func _mark_dirty() -> void:
	_dirty = true
	_status.text = "有未保存修改"
