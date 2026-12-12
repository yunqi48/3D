extends Control

const SheetPanel = preload("res://addons/character_editor/sheet_panel.gd")
const CreationWizard = preload("res://addons/character_editor/creation_wizard.gd")
const SheetScript = preload("res://Sctipt/CoC/CharacterSheet.gd")

## 独立角色编辑器：读写 Text/Characters.json。
## - 保留未知字段（以后加人物属性不会丢）
## - 保存前校验 pid 唯一；名字允许为空（空名字 = 旁白）
## - 对话编辑器通过 CharacterDB 读取同一份数据

var characters: Array = []
var current := -1
var dirty := false
var _updating := false

var _list: ItemList
var _pid: SpinBox
var _name: LineEdit
var _color: ColorPickerButton
var _avatar: LineEdit
var _preview: TextureRect
var _status: Label
var _avatar_dialog: FileDialog
var _reload_confirm: ConfirmationDialog
var _sheet_panel


func _ready() -> void:
	get_tree().auto_accept_quit = false
	# 工具场景不需要 FPS 的指针捕获
	var input_manager := get_node_or_null("/root/InputManager")
	if input_manager != null:
		input_manager.set_process(false)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	CharacterDB.reload_from_disk()
	characters = CharacterDB.all().duplicate(true)
	_build_ui()
	_refresh_list(0)


func _build_ui() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	add_child(margin)

	var root := VBoxContainer.new()
	margin.add_child(root)

	var toolbar := HBoxContainer.new()
	root.add_child(toolbar)
	var save_btn := Button.new()
	save_btn.text = "保存角色表"
	save_btn.pressed.connect(_on_save)
	toolbar.add_child(save_btn)
	var reload_btn := Button.new()
	reload_btn.text = "重新加载"
	reload_btn.pressed.connect(_on_reload)
	toolbar.add_child(reload_btn)
	_status = Label.new()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.text = "就绪"
	toolbar.add_child(_status)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.split_offset = 300
	root.add_child(split)

	# 左：角色列表
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(280, 0)
	split.add_child(left)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_on_selected)
	left.add_child(_list)

	var list_btns := HBoxContainer.new()
	var add_btn := Button.new()
	add_btn.text = "＋ 新角色"
	add_btn.pressed.connect(_on_add)
	var del_btn := Button.new()
	del_btn.text = "删除"
	del_btn.pressed.connect(_on_delete)
	var up_btn := Button.new()
	up_btn.text = "上移"
	up_btn.pressed.connect(func() -> void: _move_current(-1))
	var down_btn := Button.new()
	down_btn.text = "下移"
	down_btn.pressed.connect(func() -> void: _move_current(1))
	for b in [add_btn, del_btn, up_btn, down_btn]:
		list_btns.add_child(b)
	left.add_child(list_btns)

	# 右：身份字段 + 调查员面板
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(right)

	_pid = SpinBox.new()
	_pid.min_value = 1
	_pid.max_value = 999
	_pid.step = 1
	_pid.value_changed.connect(func(_v: float) -> void: _write())
	_add_row(right, "PID", _pid)

	_name = LineEdit.new()
	_name.text_changed.connect(func(_t: String) -> void: _write())
	_add_row(right, "名字", _name)

	_color = ColorPickerButton.new()
	_color.custom_minimum_size = Vector2(0, 32)
	_color.color_changed.connect(func(_c: Color) -> void: _write())
	_add_row(right, "颜色", _color)

	var avatar_row := HBoxContainer.new()
	var avatar_label := Label.new()
	avatar_label.text = "立绘"
	avatar_label.custom_minimum_size = Vector2(64, 0)
	_avatar = LineEdit.new()
	_avatar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_avatar.placeholder_text = "res://resources/...png（可留空）"
	_avatar.text_changed.connect(func(_t: String) -> void:
		_write()
		_update_preview())
	var pick_btn := Button.new()
	pick_btn.text = "选择…"
	pick_btn.pressed.connect(func() -> void: _avatar_dialog.popup_centered(Vector2i(900, 600)))
	avatar_row.add_child(avatar_label)
	avatar_row.add_child(_avatar)
	avatar_row.add_child(pick_btn)
	right.add_child(avatar_row)

	_preview = TextureRect.new()
	_preview.custom_minimum_size = Vector2(0, 240)
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	right.add_child(_preview)

	_avatar_dialog = FileDialog.new()
	_avatar_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_avatar_dialog.access = FileDialog.ACCESS_RESOURCES
	_avatar_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; 图片"])
	_avatar_dialog.file_selected.connect(func(path: String) -> void:
		_avatar.text = path
		_write()
		_update_preview())
	add_child(_avatar_dialog)

	var sheet_title := Label.new()
	sheet_title.text = "— 调查员 —"
	right.add_child(sheet_title)

	_sheet_panel = SheetPanel.new()
	_sheet_panel.name = "调查员"
	_sheet_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sheet_panel.changed.connect(func() -> void:
		dirty = true
		_status.text = "未保存")
	_sheet_panel.create_requested.connect(_open_creation_wizard)
	right.add_child(_sheet_panel)

	_reload_confirm = ConfirmationDialog.new()
	_reload_confirm.title = "未保存的修改"
	_reload_confirm.dialog_text = "有未保存的修改，确定重新加载角色表吗？"
	_reload_confirm.confirmed.connect(_do_reload)
	add_child(_reload_confirm)


func _add_row(parent: Container, label_text: String, control: Control) -> void:
	var row := HBoxContainer.new()
	var lb := Label.new()
	lb.text = label_text
	lb.custom_minimum_size = Vector2(64, 0)
	row.add_child(lb)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	parent.add_child(row)


## 空名字在列表里显示为「旁白」，但保存时仍写空字符串。
func _display_name(raw: String) -> String:
	var text := raw.strip_edges()
	return "（旁白）" if text.is_empty() else text


func _refresh_list(select_idx := 0) -> void:
	_list.clear()
	for c in characters:
		_list.add_item("%d · %s" % [int(c.get("pid", 0)), _display_name(str(c.get("name", "")))])
	if characters.is_empty():
		current = -1
		_clear_form()
		return
	current = clampi(select_idx, 0, characters.size() - 1)
	_list.select(current)
	_fill_form()


func _clear_form() -> void:
	_updating = true
	_pid.value = 1
	_name.text = ""
	_color.color = Color.WHITE
	_avatar.text = ""
	_preview.texture = null
	if _sheet_panel != null:
		_sheet_panel.setup({})
	_updating = false


func _fill_form() -> void:
	if current < 0 or current >= characters.size():
		return
	_updating = true
	var c: Dictionary = characters[current]
	_pid.value = int(c.get("pid", 1))
	_name.text = str(c.get("name", ""))
	_color.color = Color(str(c.get("color", "#ffffff")))
	_avatar.text = str(c.get("avatar", ""))
	_updating = false
	_update_preview()
	if _sheet_panel != null:
		_sheet_panel.setup(c)


func _write() -> void:
	if _updating or current < 0 or current >= characters.size():
		return
	var c: Dictionary = characters[current]
	c["pid"] = int(_pid.value)
	c["name"] = _name.text
	c["color"] = "#" + _color.color.to_html(false)
	c["avatar"] = _avatar.text
	if current < _list.item_count:
		_list.set_item_text(current, "%d · %s" % [int(c["pid"]), _display_name(str(c["name"]))])
	dirty = true
	_status.text = "未保存"


func _update_preview() -> void:
	_preview.texture = null
	var path := _avatar.text.strip_edges()
	if path.is_empty() or not ResourceLoader.exists(path):
		return
	var res = load(path)
	if res is Texture2D:
		_preview.texture = res


func _on_selected(idx: int) -> void:
	current = idx
	_fill_form()


func _on_add() -> void:
	var pid := CharacterDB.next_pid(characters)
	characters.append({"pid": pid, "name": "新角色%d" % pid, "color": "#ffffff", "avatar": ""})
	dirty = true
	_refresh_list(characters.size() - 1)


func _on_delete() -> void:
	if current < 0 or current >= characters.size():
		return
	characters.remove_at(current)
	dirty = true
	_refresh_list(mini(current, characters.size() - 1))


func _move_current(dir: int) -> void:
	if current < 0:
		return
	var to := current + dir
	if to < 0 or to >= characters.size():
		return
	var tmp = characters[current]
	characters[current] = characters[to]
	characters[to] = tmp
	dirty = true
	_refresh_list(to)


func _open_creation_wizard() -> void:
	if current < 0 or current >= characters.size():
		return
	var idx := current
	var wizard = CreationWizard.new()
	add_child(wizard)
	wizard.created.connect(func(sheet: Dictionary) -> void:
		characters[idx]["sheet"] = sheet
		if idx == current:
			_sheet_panel.setup(characters[idx])
		dirty = true
		_status.text = "角色卡已生成（未保存）")
	wizard.popup_centered(Vector2i(900, 700))


func _on_save() -> void:
	var seen := {}
	for c in characters:
		var pid := int(c.get("pid", 0))
		if pid <= 0:
			_status.text = "保存失败：PID 必须大于 0"
			return
		if seen.has(pid):
			_status.text = "保存失败：PID %d 重复" % pid
			return
		seen[pid] = true
	var player_count := 0
	for c in characters:
		if c is Dictionary and bool(c.get("is_player", false)):
			player_count += 1
		if c is Dictionary and c.get("sheet") is Dictionary:
			var sheet = SheetScript.from_dict(c)
			var errors: Array = sheet.validate() if sheet != null else ["角色卡无效"]
			if not errors.is_empty():
				_status.text = "保存失败：" + str(errors[0])
				return
	if player_count > 1:
		_status.text = "保存失败：只能有一个玩家角色"
		return
	if CharacterDB.save_all(characters):
		dirty = false
		_status.text = "已保存 %d 个角色 → %s" % [characters.size(), CharacterDB.PATH]
	else:
		_status.text = "保存失败"


func _on_reload() -> void:
	if dirty:
		_reload_confirm.popup_centered()
	else:
		_do_reload()


func _do_reload() -> void:
	CharacterDB.reload_from_disk()
	characters = CharacterDB.all().duplicate(true)
	dirty = false
	_refresh_list(0)
	_status.text = "已重新加载 %d 个角色" % characters.size()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		get_tree().quit()
