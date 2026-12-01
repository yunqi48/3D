extends AcceptDialog

## 场景交互内容编辑器：读写 Text/tutorial_home_scene.json。
## 布局仍在 Scene/tutorial_home.tscn；这里只改热点文字、技能要求、对话入口。

signal open_dialogue(path: String, entry: String)

const DEFAULT_PATH := "res://Text/tutorial_home_scene.json"

var data: Dictionary = {}
var current_id := ""

var _path_edit: LineEdit
var _list: ItemList
var _hotspot_form: VBoxContainer
var _global_form: VBoxContainer
var _status: Label

var _label_edit: LineEdit
var _description_edit: TextEdit
var _unlocked_edit: TextEdit
var _requires_opt: OptionButton
var _hidden_check: CheckBox
var _unlocked_text_edit: LineEdit
var _dialogue_entry_edit: LineEdit
var _tip_edit: TextEdit

var _story_path_edit: LineEdit
var _home_dialogue_edit: LineEdit
var _door_text_edit: TextEdit
var _bonus_spin: SpinBox
var _objective_initial_edit: LineEdit
var _objective_message_edit: LineEdit
var _objective_keys_edit: LineEdit
var _tip_initial_edit: TextEdit
var _tip_spot_edit: TextEdit
var _tip_listen_edit: TextEdit


func _ready() -> void:
	title = "场景交互"
	min_size = Vector2i(900, 700)
	_build()
	_load_from(DEFAULT_PATH)


func _build() -> void:
	var root := VBoxContainer.new()
	add_child(root)

	var top := HBoxContainer.new()
	root.add_child(top)
	_path_edit = LineEdit.new()
	_path_edit.text = DEFAULT_PATH
	_path_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_path_edit)
	var load_btn := Button.new()
	load_btn.text = "读取"
	load_btn.pressed.connect(func() -> void: _load_from(_path_edit.text.strip_edges()))
	top.add_child(load_btn)
	var save_btn := Button.new()
	save_btn.text = "保存"
	save_btn.pressed.connect(_save)
	top.add_child(save_btn)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(split)

	_list = ItemList.new()
	_list.custom_minimum_size = Vector2(220, 0)
	_list.item_selected.connect(_on_selected)
	split.add_child(_list)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(scroll)

	var forms := VBoxContainer.new()
	forms.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(forms)

	_hotspot_form = VBoxContainer.new()
	forms.add_child(_hotspot_form)
	_label_edit = _line_field(_hotspot_form, "名称")
	_description_edit = _text_field(_hotspot_form, "未解锁描述", 70)
	_unlocked_edit = _text_field(_hotspot_form, "解锁后描述", 70)
	_requires_opt = _option_field(_hotspot_form, "需要技能", ["", "侦查", "聆听"])
	_hidden_check = CheckBox.new()
	_hidden_check.text = "技能成功前隐藏"
	_hotspot_form.add_child(_hidden_check)
	_unlocked_text_edit = _line_field(_hotspot_form, "解锁后按钮文字")
	_dialogue_entry_edit = _line_field(_hotspot_form, "对话入口 DialogueName")

	var open_row := HBoxContainer.new()
	_hotspot_form.add_child(open_row)
	var open_btn := Button.new()
	open_btn.text = "打开对话入口"
	open_btn.pressed.connect(_open_linked_dialogue)
	open_row.add_child(open_btn)

	_tip_edit = _text_field(_hotspot_form, "一次性提示", 60)

	_global_form = VBoxContainer.new()
	forms.add_child(_global_form)
	_story_path_edit = _line_field(_global_form, "剧情 JSON")
	_home_dialogue_edit = _line_field(_global_form, "室内对话 JSON")
	_door_text_edit = _text_field(_global_form, "开门过渡文字", 70)
	_bonus_spin = SpinBox.new()
	_bonus_spin.min_value = -2
	_bonus_spin.max_value = 2
	_add_row(_global_form, "教程奖励骰", _bonus_spin)
	_objective_initial_edit = _line_field(_global_form, "初始目标")
	_objective_message_edit = _line_field(_global_form, "听完留言目标")
	_objective_keys_edit = _line_field(_global_form, "拿到钥匙目标")
	_tip_initial_edit = _text_field(_global_form, "初始提示", 50)
	_tip_spot_edit = _text_field(_global_form, "侦查成功提示", 50)
	_tip_listen_edit = _text_field(_global_form, "聆听成功提示", 50)

	_status = Label.new()
	root.add_child(_status)


func _line_field(parent: VBoxContainer, text: String) -> LineEdit:
	var edit := LineEdit.new()
	_add_row(parent, text, edit)
	return edit


func _text_field(parent: VBoxContainer, text: String, height: int) -> TextEdit:
	var label := Label.new()
	label.text = text
	parent.add_child(label)
	var edit := TextEdit.new()
	edit.custom_minimum_size = Vector2(0, height)
	edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	parent.add_child(edit)
	return edit


func _option_field(parent: VBoxContainer, text: String, items: Array) -> OptionButton:
	var opt := OptionButton.new()
	for item in items:
		opt.add_item(str(item))
	_add_row(parent, text, opt)
	return opt


func _add_row(parent: VBoxContainer, text: String, control: Control) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(140, 0)
	row.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	parent.add_child(row)


func _load_from(path: String) -> void:
	var raw = JsonHelper.read_json_file(path)
	if not (raw is Dictionary):
		_status.text = "读取失败: " + path
		return
	data = raw
	_path_edit.text = path
	_refresh_list()
	_status.text = "已读取: " + path


func _refresh_list() -> void:
	_list.clear()
	_list.add_item("全局设置")
	var hotspots: Dictionary = data.get("hotspots", {})
	var keys: Array = hotspots.keys()
	keys.sort()
	for key in keys:
		_list.add_item(str(key))
	if _list.item_count > 0:
		_list.select(0)
		current_id = ""
		_load_current()


func _on_selected(index: int) -> void:
	_commit_current()
	current_id = "" if index == 0 else _list.get_item_text(index)
	_load_current()


func _load_current() -> void:
	_hotspot_form.visible = not current_id.is_empty()
	_global_form.visible = current_id.is_empty()
	if current_id.is_empty():
		_load_global()
	else:
		_load_hotspot(current_id)


func _load_global() -> void:
	_story_path_edit.text = str(data.get("story_path", ""))
	_home_dialogue_edit.text = str(data.get("home_dialogue_path", ""))
	_door_text_edit.text = str(data.get("door_transition_text", ""))
	_bonus_spin.value = int(data.get("check_bonus", 1))
	var objectives: Dictionary = data.get("objectives", {})
	_objective_initial_edit.text = str(objectives.get("initial", ""))
	_objective_message_edit.text = str(objectives.get("after_message", ""))
	_objective_keys_edit.text = str(objectives.get("after_keys", ""))
	var tips: Dictionary = data.get("tips", {})
	_tip_initial_edit.text = str(tips.get("initial", ""))
	_tip_spot_edit.text = str(tips.get("spot_success", ""))
	_tip_listen_edit.text = str(tips.get("listen_success", ""))


func _load_hotspot(id: String) -> void:
	var hs: Dictionary = data.get("hotspots", {}).get(id, {})
	_label_edit.text = str(hs.get("label", id))
	_description_edit.text = str(hs.get("description", ""))
	_unlocked_edit.text = str(hs.get("unlocked_description", ""))
	var requires := str(hs.get("requires_skill", ""))
	var index := -1
	for i in _requires_opt.item_count:
		if _requires_opt.get_item_text(i) == requires:
			index = i
			break
	if index < 0:
		_requires_opt.add_item(requires)
		index = _requires_opt.item_count - 1
	_requires_opt.select(index)
	_hidden_check.button_pressed = bool(hs.get("initially_hidden", false))
	_unlocked_text_edit.text = str(hs.get("unlocked_text", ""))
	_dialogue_entry_edit.text = str(hs.get("dialogue_entry", ""))
	_tip_edit.text = str(hs.get("tip", ""))


func _commit_current() -> void:
	if data.is_empty():
		return
	if current_id.is_empty():
		data["story_path"] = _story_path_edit.text.strip_edges()
		data["home_dialogue_path"] = _home_dialogue_edit.text.strip_edges()
		data["door_transition_text"] = _door_text_edit.text
		data["check_bonus"] = int(_bonus_spin.value)
		var objectives: Dictionary = data.get("objectives", {})
		objectives["initial"] = _objective_initial_edit.text
		objectives["after_message"] = _objective_message_edit.text
		objectives["after_keys"] = _objective_keys_edit.text
		data["objectives"] = objectives
		var tips: Dictionary = data.get("tips", {})
		tips["initial"] = _tip_initial_edit.text
		tips["spot_success"] = _tip_spot_edit.text
		tips["listen_success"] = _tip_listen_edit.text
		data["tips"] = tips
		return
	var hotspots: Dictionary = data.get("hotspots", {})
	var hs: Dictionary = hotspots.get(current_id, {})
	hs["label"] = _label_edit.text
	hs["description"] = _description_edit.text
	hs["unlocked_description"] = _unlocked_edit.text
	hs["requires_skill"] = _requires_opt.get_item_text(_requires_opt.selected)
	hs["initially_hidden"] = _hidden_check.button_pressed
	hs["unlocked_text"] = _unlocked_text_edit.text
	hs["dialogue_entry"] = _dialogue_entry_edit.text.strip_edges()
	hs["tip"] = _tip_edit.text
	hotspots[current_id] = hs
	data["hotspots"] = hotspots


func _save() -> void:
	_commit_current()
	if JsonHelper.save_json_file(_path_edit.text.strip_edges(), data):
		_status.text = "已保存: " + _path_edit.text
	else:
		_status.text = "保存失败"


func _open_linked_dialogue() -> void:
	if current_id.is_empty():
		return
	var hs: Dictionary = data.get("hotspots", {}).get(current_id, {})
	var entry := str(hs.get("dialogue_entry", ""))
	if entry.is_empty():
		_status.text = "该热点没有对话入口"
		return
	var path := str(data.get("home_dialogue_path", ""))
	if path.is_empty():
		_status.text = "没有设置室内对话 JSON"
		return
	open_dialogue.emit(path, entry)
	hide()
