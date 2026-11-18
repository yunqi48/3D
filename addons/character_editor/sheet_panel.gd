extends ScrollContainer

## 角色编辑器里的“调查员”页：编辑 Characters.json 条目里的 sheet 字典。
## 直接改 character 字典，changed 信号让主编辑器标脏；保存仍由主编辑器负责。

signal changed
signal create_requested

const Data = preload("res://Sctipt/CoC/CoCData.gd")
const Rules = preload("res://Sctipt/CoC/CoCRules.gd")

const ATTRS := ["STR", "CON", "SIZ", "DEX", "APP", "INT", "POW", "EDU"]
const BG_FIELDS := [
	["description", "个人描述"],
	["beliefs", "思想与信念"],
	["people", "重要之人"],
	["locations", "意义非凡之地"],
	["possessions", "宝贵之物"],
	["traits", "特质"],
]

var character: Dictionary = {}

var _updating := false
var _content: VBoxContainer
var _empty_box: VBoxContainer
var _form_box: VBoxContainer
var _player: CheckBox
var _age: SpinBox
var _occupation: OptionButton
var _credit: SpinBox
var _credit_range: Label
var _attr_spins: Dictionary = {}
var _luck: SpinBox
var _derived_labels: Dictionary = {}
var _search: LineEdit
var _skill_groups: VBoxContainer
var _skill_rows: Dictionary = {}
var _group_headers: Dictionary = {}
var _bg_edits: Dictionary = {}


func _ready() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_content)
	_build_empty()
	_build_form()


func setup(ch: Dictionary) -> void:
	character = ch
	_refresh()


# ---------- 没有 sheet 时的入口 ----------

func _build_empty() -> void:
	_empty_box = VBoxContainer.new()
	_content.add_child(_empty_box)

	var hint := Label.new()
	hint.text = "该角色还没有调查员角色卡。"
	_empty_box.add_child(hint)

	var row := HBoxContainer.new()
	_empty_box.add_child(row)

	var blank := Button.new()
	blank.text = "生成空白角色卡"
	blank.pressed.connect(_create_blank)
	row.add_child(blank)

	var wizard := Button.new()
	wizard.text = "打开创建向导…"
	wizard.pressed.connect(func() -> void: create_requested.emit())
	row.add_child(wizard)


func _create_blank() -> void:
	character["sheet"] = _default_sheet()
	_refresh()
	changed.emit()


func _default_sheet() -> Dictionary:
	return {
		"system": "coc7e",
		"age": 30,
		"occupation": "记者",
		"point_formula": 0,
		"credit_rating": 15,
		"characteristics": {"STR": 50, "CON": 50, "SIZ": 50, "DEX": 50, "APP": 50, "INT": 50, "POW": 50, "EDU": 50},
		"luck": 50,
		"skills": {},
		"background": {"description": "", "beliefs": "", "people": "", "locations": "", "possessions": "", "traits": ""},
	}


# ---------- 表单 ----------

func _build_form() -> void:
	_form_box = VBoxContainer.new()
	_content.add_child(_form_box)

	var head := HBoxContainer.new()
	_form_box.add_child(head)
	_player = CheckBox.new()
	_player.text = "玩家角色"
	_player.toggled.connect(_on_player_toggled)
	head.add_child(_player)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var wizard := Button.new()
	wizard.text = "创建向导…"
	wizard.pressed.connect(func() -> void: create_requested.emit())
	head.add_child(wizard)

	_age = SpinBox.new()
	_age.min_value = 15
	_age.max_value = 89
	_age.step = 1
	_age.value_changed.connect(func(v: float) -> void: _write_field("age", int(v)))
	_add_row("年龄", _age)

	_occupation = OptionButton.new()
	for i in Data.occupations().size():
		var occ: Dictionary = Data.occupations()[i]
		_occupation.add_item(str(occ.get("name", "")), i)
	_occupation.item_selected.connect(_on_occupation_selected)
	_add_row("职业", _occupation)

	var credit_row := HBoxContainer.new()
	var credit_label := Label.new()
	credit_label.text = "信用评级"
	credit_label.custom_minimum_size = Vector2(72, 0)
	credit_row.add_child(credit_label)
	_credit = SpinBox.new()
	_credit.min_value = 0
	_credit.max_value = 99
	_credit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_credit.value_changed.connect(func(v: float) -> void: _write_field("credit_rating", int(v)))
	credit_row.add_child(_credit)
	_credit_range = Label.new()
	_credit_range.add_theme_color_override("font_color", Color("9aa0a6"))
	credit_row.add_child(_credit_range)
	_form_box.add_child(credit_row)

	var attr_title := Label.new()
	attr_title.text = "— 属性 —"
	_form_box.add_child(attr_title)
	var grid := GridContainer.new()
	grid.columns = 3
	_form_box.add_child(grid)
	for name in ATTRS:
		var row := HBoxContainer.new()
		grid.add_child(row)
		var label := Label.new()
		label.text = name
		label.custom_minimum_size = Vector2(44, 0)
		row.add_child(label)
		var spin := SpinBox.new()
		spin.min_value = 1
		spin.max_value = 99
		spin.step = 1
		spin.custom_minimum_size = Vector2(90, 0)
		spin.value_changed.connect(_on_attr_changed.bind(name))
		row.add_child(spin)
		_attr_spins[name] = spin

	var luck_row := HBoxContainer.new()
	_form_box.add_child(luck_row)
	var luck_label := Label.new()
	luck_label.text = "LUCK"
	luck_label.custom_minimum_size = Vector2(44, 0)
	luck_row.add_child(luck_label)
	_luck = SpinBox.new()
	_luck.min_value = 0
	_luck.max_value = 99
	_luck.value_changed.connect(func(v: float) -> void: _write_field("luck", int(v)))
	luck_row.add_child(_luck)
	var roll := Button.new()
	roll.text = "掷骰"
	roll.pressed.connect(_roll_attributes)
	luck_row.add_child(roll)

	var derived_row := HBoxContainer.new()
	_form_box.add_child(derived_row)
	for key in ["HP", "MP", "SAN", "MOV", "DB", "BUILD"]:
		var label := Label.new()
		label.text = "%s --" % key
		derived_row.add_child(label)
		_derived_labels[key] = label

	var skill_title := Label.new()
	skill_title.text = "— 技能 —"
	_form_box.add_child(skill_title)
	_search = LineEdit.new()
	_search.placeholder_text = "搜索技能（如 侦查、射击）"
	_search.text_changed.connect(_filter_skills)
	_form_box.add_child(_search)

	var skill_scroll := ScrollContainer.new()
	skill_scroll.custom_minimum_size = Vector2(0, 360)
	skill_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_form_box.add_child(skill_scroll)
	_skill_groups = VBoxContainer.new()
	_skill_groups.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skill_scroll.add_child(_skill_groups)
	_build_skill_rows()

	var bg_title := Label.new()
	bg_title.text = "— 背景 —"
	_form_box.add_child(bg_title)
	for pair in BG_FIELDS:
		var label := Label.new()
		label.text = str(pair[1])
		_form_box.add_child(label)
		var edit := TextEdit.new()
		edit.custom_minimum_size = Vector2(0, 48)
		edit.text_changed.connect(_on_background_changed.bind(str(pair[0]), edit))
		_form_box.add_child(edit)
		_bg_edits[str(pair[0])] = edit


func _add_row(label_text: String, control: Control) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size = Vector2(72, 0)
	row.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	_form_box.add_child(row)


func _build_skill_rows() -> void:
	var groups := {}
	for name in Data.skills():
		var family := Data.family_of(name)
		if family.is_empty():
			family = "核心"
		if not groups.has(family):
			groups[family] = []
		groups[family].append(name)

	var order := ["核心", "格斗", "射击", "科学", "艺术与手艺", "其他语言", "生存", "驾驶"]
	for family in groups:
		if not order.has(family):
			order.append(family)

	for family in order:
		if not groups.has(family):
			continue
		var header := Label.new()
		header.text = "— %s —" % family
		header.add_theme_color_override("font_color", Color("9aa0a6"))
		_skill_groups.add_child(header)
		_group_headers[family] = header
		for name in groups[family]:
			var row := HBoxContainer.new()
			_skill_groups.add_child(row)
			var name_label := Label.new()
			name_label.text = name
			name_label.custom_minimum_size = Vector2(150, 0)
			row.add_child(name_label)
			var base_label := Label.new()
			base_label.custom_minimum_size = Vector2(44, 0)
			base_label.text = "?"
			row.add_child(base_label)
			var spin := SpinBox.new()
			spin.min_value = 0
			spin.max_value = 99
			spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			spin.value_changed.connect(_on_skill_changed.bind(name))
			row.add_child(spin)
			_skill_rows[name] = {"row": row, "base": base_label, "spin": spin, "family": family}


# ---------- 数据刷新 ----------

func _refresh() -> void:
	if _content == null:
		return
	var has_sheet := character.get("sheet") is Dictionary
	_empty_box.visible = not has_sheet
	_form_box.visible = has_sheet
	if not has_sheet:
		return

	var s: Dictionary = character["sheet"]
	_updating = true
	_player.button_pressed = bool(character.get("is_player", false))
	_age.value = int(s.get("age", 30))
	_select_occupation(str(s.get("occupation", "")))
	_credit.value = int(s.get("credit_rating", 0))
	var c: Dictionary = s.get("characteristics", {})
	for name in ATTRS:
		_attr_spins[name].value = int(c.get(name, 50))
	_luck.value = int(s.get("luck", 50))
	_refresh_skill_values()
	_refresh_derived()
	var bg: Dictionary = s.get("background", {})
	for pair in BG_FIELDS:
		_bg_edits[str(pair[0])].text = str(bg.get(str(pair[0]), ""))
	_updating = false


func _select_occupation(occ_name: String) -> void:
	var index := 0
	for i in _occupation.item_count:
		if _occupation.get_item_text(i) == occ_name:
			index = i
			break
	_occupation.select(index)
	_update_credit_range()


func _update_credit_range() -> void:
	var occ := Data.occupation_by_name(_occupation.get_item_text(_occupation.selected))
	var range_arr: Array = occ.get("credit", [0, 99])
	var lo := int(range_arr[0])
	var hi := int(range_arr[1])
	_credit.min_value = lo
	_credit.max_value = hi
	_credit_range.text = "%d–%d" % [lo, hi]


func _refresh_skill_values() -> void:
	var previous := _updating
	_updating = true
	var s: Dictionary = character.get("sheet", {})
	var skills: Dictionary = s.get("skills", {})
	var chars: Dictionary = s.get("characteristics", {})
	for name in _skill_rows:
		var base := Data.skill_base(name, chars)
		var widgets: Dictionary = _skill_rows[name]
		widgets["base"].text = str(base)
		widgets["spin"].value = int(skills.get(name, base))
	_updating = previous


func _refresh_derived() -> void:
	var s: Dictionary = character.get("sheet", {})
	var d: Dictionary = Rules.derived(s.get("characteristics", {}), int(s.get("age", 30)))
	for key in _derived_labels:
		_derived_labels[key].text = "%s %s" % [key, str(d.get(key, "-"))]


# ---------- 写入 ----------

func _sheet() -> Dictionary:
	return character.get("sheet", {})


func _write_field(key: String, value: int) -> void:
	if _updating or _sheet().is_empty():
		return
	_sheet()[key] = value
	_refresh_derived()
	changed.emit()


func _on_attr_changed(value: float, attr_name: String) -> void:
	if _updating or _sheet().is_empty():
		return
	if not (_sheet().get("characteristics") is Dictionary):
		_sheet()["characteristics"] = {}
	_sheet()["characteristics"][attr_name] = int(value)
	_refresh_skill_values()
	_refresh_derived()
	changed.emit()


func _on_skill_changed(value: float, skill_name: String) -> void:
	if _updating or _sheet().is_empty():
		return
	if not (_sheet().get("skills") is Dictionary):
		_sheet()["skills"] = {}
	var base := Data.skill_base(skill_name, _sheet().get("characteristics", {}))
	if int(value) == base:
		_sheet()["skills"].erase(skill_name)
	else:
		_sheet()["skills"][skill_name] = int(value)
	changed.emit()


func _on_occupation_selected(index: int) -> void:
	if _updating or _sheet().is_empty():
		return
	_sheet()["occupation"] = _occupation.get_item_text(index)
	_update_credit_range()
	changed.emit()


func _on_player_toggled(on: bool) -> void:
	if _updating:
		return
	character["is_player"] = on
	changed.emit()


func _on_background_changed(key: String, edit: TextEdit) -> void:
	if _updating or _sheet().is_empty():
		return
	if not (_sheet().get("background") is Dictionary):
		_sheet()["background"] = {}
	_sheet()["background"][key] = edit.text
	changed.emit()


func _roll_attributes() -> void:
	if _sheet().is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for name in ATTRS:
		var value := 0
		if name in ["SIZ", "INT", "EDU"]:
			value = (rng.randi_range(1, 6) + rng.randi_range(1, 6) + 6) * 5
		else:
			value = rng.randi_range(1, 6) * 3 * 5
		_attr_spins[name].value = value
	_luck.value = rng.randi_range(1, 6) * 3 * 5


func _filter_skills(text: String) -> void:
	var query := text.strip_edges()
	var visible_by_family := {}
	for name in _skill_rows:
		var widgets: Dictionary = _skill_rows[name]
		var skill_name := str(name)
		var visible: bool = query.is_empty() or skill_name.contains(query)
		widgets["row"].visible = visible
		var family := str(widgets["family"])
		visible_by_family[family] = bool(visible_by_family.get(family, false)) or visible
	for family in _group_headers:
		_group_headers[family].visible = bool(visible_by_family.get(family, false))
