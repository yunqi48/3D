extends RefCounted

## 简单技能编辑器：列表、字段修改、增删、保存、资源编辑。

const SkillEditorScript := preload("res://addons/narrative_editor/SkillEditor/SkillEditor.gd")
const SkillEditorScene := preload("res://addons/narrative_editor/SkillEditor/SkillEditor.tscn")
const TEMP_SKILLS := "user://skill_editor_skills_test.json"
const TEMP_CHARS := "user://skill_editor_chars_test.json"


func run(t) -> void:
	var old_path := CharacterDB.path
	CharacterDB.path = TEMP_CHARS
	JsonHelper.save_json_file(TEMP_CHARS, [
		{
			"pid": 2, "name": "测试", "is_player": true,
			"sheet": {
				"age": 30,
				"characteristics": {"STR": 60, "CON": 60, "SIZ": 55, "DEX": 75, "APP": 50, "INT": 50, "POW": 60, "EDU": 55},
				"luck": 45, "skills": {}, "credit_rating": 15,
				"resources": {"MP": 5},
			},
		},
	])
	CharacterDB.reload_from_disk()

	JsonHelper.save_json_file(TEMP_SKILLS, {
		"version": 1,
		"skills": {
			"侦查": {
				"display_name": "侦查",
				"mode": "drag",
				"target_kinds": ["hotspot"],
				"cost": {"resource": "MP", "amount": 1},
				"interaction": {"default_graph": ""},
			},
			"聆听": {
				"display_name": "聆听",
				"mode": "instant",
				"target_kinds": [],
				"cost": {"resource": "MP", "amount": 1},
				"interaction": {"default_graph": "skill_listen_default"},
			},
		},
	})

	var editor = SkillEditorScript.new()
	editor.skills_path = TEMP_SKILLS
	editor._ready()
	t.expect(editor.call("skill_ids").size(), 2, "读取两个技能")
	t.expect_false(str(editor.get("_selected_id")).is_empty(), "默认选中第一个技能")
	t.expect_true((editor.get("_form") as VBoxContainer).get_child_count() > 0, "默认构建技能表单")
	editor.call("select_skill", "侦查")
	t.expect(editor.get("_selected_id"), "侦查", "选中技能")
	t.expect_true(_collect_labels(editor.get("_form")).contains("user://"),
		"资源提示说明运行时写入 user://")

	# 修改模式/消耗并保存。
	var data: Dictionary = editor.get("_data")
	data["skills"]["侦查"]["mode"] = "instant"
	data["skills"]["侦查"]["cost"]["amount"] = 2
	editor.call("_on_save")
	var saved = JsonHelper.read_json_file(TEMP_SKILLS)
	t.expect(saved["skills"]["侦查"]["mode"], "instant", "保存模式")
	t.expect(int(saved["skills"]["侦查"]["cost"]["amount"]), 2, "保存消耗")

	# 新增/删除。
	editor.call("_on_add_skill")
	t.expect(editor.call("skill_ids").size(), 3, "新增技能")
	var new_id := str(editor.get("_selected_id"))
	editor.call("_on_save")
	saved = JsonHelper.read_json_file(TEMP_SKILLS)
	t.expect_true(saved["skills"].has(new_id), "新技能写入文件")
	editor.call("_on_delete_skill")
	t.expect(editor.call("skill_ids").size(), 2, "删除技能")
	editor.call("_on_save")
	saved = JsonHelper.read_json_file(TEMP_SKILLS)
	t.expect_false(saved["skills"].has(new_id), "删除技能写入文件")

	# 资源编辑走角色卡。
	var sheet = CharacterDB.active_sheet()
	sheet.set_resource("MP", 9)
	CharacterDB.save_active()
	CharacterDB.reload_from_disk()
	t.expect(CharacterDB.active_sheet().resource_value("MP"), 9, "资源写入角色卡")

	editor.free()

	# 独立运行场景（项目 → 工具 → 打开技能配置）也能构建。
	var standalone = SkillEditorScene.instantiate()
	standalone._ready()
	t.expect_true(standalone.call("skill_ids").size() >= 2, "独立技能配置场景可加载")
	standalone.free()

	CharacterDB.path = old_path
	CharacterDB.reload_from_disk()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_SKILLS))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_CHARS))


func _collect_labels(node: Node) -> String:
	var text := ""
	for child in node.get_children():
		if child is Label:
			text += (child as Label).text + "\n"
		text += _collect_labels(child)
	return text
