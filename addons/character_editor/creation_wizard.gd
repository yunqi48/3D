extends AcceptDialog

## 创建调查员向导：掷属性/年龄调整、选职业、选专精、自动分配技能点。
## 创建出的 sheet 交给角色编辑器；之后可以在“调查员”页继续微调。

signal created(sheet: Dictionary)

const Data = preload("res://Sctipt/CoC/CoCData.gd")
const Rules = preload("res://Sctipt/CoC/CoCRules.gd")
const Creation = preload("res://Sctipt/CoC/CharacterCreation.gd")

const ATTRS := ["STR", "CON", "SIZ", "DEX", "APP", "INT", "POW", "EDU"]

var _age: SpinBox
var _occ: OptionButton
var _formula: OptionButton
var _credit: SpinBox
var _credit_range: Label
var _attr_spins: Dictionary = {}
var _luck: SpinBox
var _choices_box: VBoxContainer
var _choice_selectors: Dictionary = {}
var _summary: Label
var _status: Label


func _ready() -> void:
	title = "创建调查员"
	min_size = Vector2i(900, 700)
	dialog_hide_on_ok = false
	get_ok_button().text = "创建"
	confirmed.connect(_on_create)
	_build()


func _build() -> void:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(860, 620)
	add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)

	_age = SpinBox.new()
	_age.min_value = 15
	_age.max_value = 89
	_age.step = 1
	_age.value = 30
	_age.value_changed.connect(func(_v: float) -> void: _refresh_summary())
	_add_row(box, "年龄", _age)

	_occ = OptionButton.new()
	for i in Data.occupations().size():
		var occ: Dictionary = Data.occupations()[i]
		_occ.add_item(str(occ.get("name", "")), i)
	_occ.item_selected.connect(func(_i: int) -> void: _rebuild_occupation_ui())
	_add_row(box, "职业", _occ)

	_formula = OptionButton.new()
	_add_row(box, "技能点公式", _formula)

	var credit_row := HBoxContainer.new()
	var credit_label := Label.new()
	credit_label.text = "信用评级"
	credit_label.custom_minimum_size = Vector2(96, 0)
	credit_row.add_child(credit_label)
	_credit = SpinBox.new()
	_credit.min_value = 0
	_credit.max_value = 99
	_credit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_credit.value_changed.connect(func(_v: float) -> void: _refresh_summary())
	credit_row.add_child(_credit)
	_credit_range = Label.new()
	_credit_range.add_theme_color_override("font_color", Color("9aa0a6"))
	credit_row.add_child(_credit_range)
	box.add_child(credit_row)

	var attr_title := Label.new()
	attr_title.text = "— 属性 —"
	box.add_child(attr_title)
	var grid := GridContainer.new()
	grid.columns = 4
	box.add_child(grid)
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
		spin.custom_minimum_size = Vector2(90, 0)
		spin.value = 50
		spin.value_changed.connect(func(_v: float) -> void: _refresh_summary())
		row.add_child(spin)
		_attr_spins[name] = spin

	var luck_row := HBoxContainer.new()
	box.add_child(luck_row)
	var luck_label := Label.new()
	luck_label.text = "LUCK"
	luck_label.custom_minimum_size = Vector2(44, 0)
	luck_row.add_child(luck_label)
	_luck = SpinBox.new()
	_luck.min_value = 0
	_luck.max_value = 99
	_luck.value = 50
	luck_row.add_child(_luck)
	var roll := Button.new()
	roll.text = "掷骰（含年龄调整）"
	roll.pressed.connect(_on_roll)
	luck_row.add_child(roll)

	var choice_title := Label.new()
	choice_title.text = "— 职业选择组 —"
	box.add_child(choice_title)
	_choices_box = VBoxContainer.new()
	box.add_child(_choices_box)

	_summary = Label.new()
	box.add_child(_summary)
	_status = Label.new()
	_status.add_theme_color_override("font_color", Color("ff6b6b"))
	box.add_child(_status)

	_rebuild_occupation_ui()


func _add_row(parent: Container, label_text: String, control: Control) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size = Vector2(96, 0)
	row.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	parent.add_child(row)


func _occupation() -> Dictionary:
	return Data.occupation_by_name(_occ.get_item_text(_occ.selected))


func _rebuild_occupation_ui() -> void:
	var occ := _occupation()
	var formulas: Array = occ.get("point_formulas", [])
	_formula.clear()
	for f in formulas:
		_formula.add_item(str(f.get("label", "公式")))
	if _formula.item_count > 0:
		_formula.select(0)

	var range_arr: Array = occ.get("credit", [0, 99])
	var lo := int(range_arr[0])
	var hi := int(range_arr[1])
	_credit.min_value = lo
	_credit.max_value = hi
	_credit_range.text = "%d–%d" % [lo, hi]
	if int(_credit.value) < lo:
		_credit.value = lo

	for child in _choices_box.get_children():
		_choices_box.remove_child(child)
		child.queue_free()
	_choice_selectors.clear()

	var groups: Array = occ.get("choices", [])
	for group_index in groups.size():
		var group: Dictionary = groups[group_index]
		var pool := _choice_pool(group)
		var title := Label.new()
		title.text = "  %s（选 %d 项）" % [str(group.get("label", "")), int(group.get("count", 1))]
		_choices_box.add_child(title)
		var buttons: Array = []
		var row := HBoxContainer.new()
		_choices_box.add_child(row)
		for i in int(group.get("count", 1)):
			var opt := OptionButton.new()
			for skill in pool:
				opt.add_item(str(skill))
			if opt.item_count == 0:
				opt.add_item("（无可用技能）")
			elif opt.item_count > i:
				opt.select(i)
			opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(opt)
			buttons.append(opt)
		_choice_selectors[group_index] = buttons

	_refresh_summary()


func _choice_pool(group: Dictionary) -> Array:
	var from = group.get("from", "any")
	if from is Array:
		return from.duplicate()
	if str(from) == "any":
		var all: Array = []
		for name in Data.skills():
			if name != "克苏鲁神话":
				all.append(name)
		return all
	if str(from).begins_with("family:"):
		return Data.skills_in_family(str(from).substr(7))
	return []


func _attributes() -> Dictionary:
	var c := {}
	for name in ATTRS:
		c[name] = int(_attr_spins[name].value)
	return c


func _refresh_summary() -> void:
	if _summary == null or _formula == null or _formula.item_count == 0:
		return
	var occ := _occupation()
	var formulas: Array = occ.get("point_formulas", [])
	var index := clampi(_formula.selected, 0, formulas.size() - 1)
	var terms: Array = formulas[index].get("terms", [])
	var occ_points := Creation.occupation_points(_attributes(), terms)
	var interest := Creation.personal_points(_attributes())
	_summary.text = "本职技能点：%d    兴趣技能点：%d" % [occ_points, interest]


func _on_roll() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var base := {}
	for name in ATTRS:
		if name in ["SIZ", "INT", "EDU"]:
			base[name] = (rng.randi_range(1, 6) + rng.randi_range(1, 6) + 6) * 5
		else:
			base[name] = rng.randi_range(1, 6) * 3 * 5

	var age := int(_age.value)
	var rule := Rules.age_rule(age)
	var keys: Array = rule.get("physical_keys", [])
	var total := int(rule.get("physical", 0))
	var dist := {}
	var remaining := total
	for i in keys.size():
		var key := str(keys[i])
		var share := int(total / keys.size())
		if i < total % keys.size():
			share += 1
		dist[key] = share
		remaining -= share
	if remaining > 0:
		dist[str(keys[0])] = int(dist.get(str(keys[0]), 0)) + remaining

	var aged: Dictionary = Rules.apply_age(base, age, rng, dist)
	var c: Dictionary = aged.get("characteristics", base)
	for name in ATTRS:
		_attr_spins[name].value = int(c.get(name, 50))
	_luck.value = rng.randi_range(1, 6) * 3 * 5
	if age <= 19:
		var second := rng.randi_range(1, 6) * 3 * 5
		_luck.value = maxi(int(_luck.value), second)
	_status.text = ""
	_refresh_summary()


func _on_create() -> void:
	_status.text = ""
	var occ := _occupation()
	var formulas: Array = occ.get("point_formulas", [])
	if formulas.is_empty():
		_status.text = "职业没有技能点公式"
		return
	var formula_index := clampi(_formula.selected, 0, formulas.size() - 1)
	var draft = Creation.new()
	draft.setup(_occ.get_item_text(_occ.selected), _attributes(), int(_age.value), int(_credit.value), int(_luck.value), formula_index)

	for group_index in _choice_selectors:
		var selected: Array = []
		for opt in _choice_selectors[group_index]:
			selected.append(opt.get_item_text(opt.selected))
		if not draft.choose_option(group_index, selected):
			_status.text = "选择组不合法：%s" % str(selected)
			return

	var credit_target := int(_credit.value)
	if credit_target > 0 and not draft.add_occupation("信用评级", credit_target):
		_status.text = "本职点不足以把信用评级加到 %d" % credit_target
		return

	var names: Array = draft.occupation_skill_names()
	names.erase("信用评级")
	_spread(draft, names, draft.occupation_remaining(), true)

	var preferred := ["侦查", "聆听", "闪避", "格斗（斗殴）", "潜行", "图书馆使用", "心理学", "急救"]
	_spread(draft, preferred, draft.personal_remaining(), false)

	var errors: Array = draft.validate()
	if not errors.is_empty():
		_status.text = str(errors[0])
		return
	created.emit(draft.to_sheet())
	hide()


func _spread(draft, names: Array, points: int, occupational: bool) -> int:
	if names.is_empty():
		return points
	var i := 0
	var guard := 0
	while points > 0 and guard < 4000:
		var name := str(names[i % names.size()])
		var ok: bool = draft.add_occupation(name, 1) if occupational else draft.add_personal(name, 1)
		if ok:
			points -= 1
		i += 1
		guard += 1
	return points
