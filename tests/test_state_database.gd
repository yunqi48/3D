extends RefCounted

## M4：状态定义数据层测试。

const DB := preload("res://addons/narrative_editor/Core/StateDatabase.gd")
const TEMP_PATH := "user://narrative_state_test.json"


func run(t) -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_PATH))

	var db = DB.new()
	db.load_for_scene("TestScene", TEMP_PATH)
	t.expect(db.scene_id, "TestScene", "场景 ID")
	t.expect(db.scene_vars.size(), 0, "初始场景变量为空")

	var added: int = db.import_missing_from_sources("res://Text/Text.json", "")
	t.expect_true(added >= 5, "从对话导入缺失变量")
	t.expect_true(db.has_variable("trust", "scene"), "导入 trust")
	t.expect(db.variable("trust", "scene").get("type"), "num", "trust 推断为 num")
	t.expect_true(db.has_variable("has_chip", "scene"), "导入 has_chip")

	t.expect_true(db.save(), "保存状态文件")
	t.expect_false(db.dirty_scene, "保存后场景不脏")

	var reloaded = DB.new()
	reloaded.load_for_scene("TestScene", TEMP_PATH)
	t.expect_true(reloaded.has_variable("trust", "scene"), "重新加载 trust")
	t.expect(reloaded.scene_vars.size(), db.scene_vars.size(), "变量数量一致")

	var refs: Dictionary = reloaded.scan_references("res://Text/Text.json", "")
	t.expect_true(refs.has("trust"), "引用扫描包含 trust")
	t.expect_true(refs["trust"]["types"].has("num"), "引用类型 num")

	var global_var = reloaded.add_variable("global", "global_flag", "flag", true, "")
	t.expect_true(not global_var.is_empty(), "新增全局变量")
	t.expect_true(reloaded.dirty_global, "全局变量标记未保存")
	t.expect_true(reloaded.remove_variable("global_flag", "global"), "删除全局变量")

	# 变量重命名
	t.expect_true(db.rename_variable("trust", "scene", "trust_level"), "重命名变量")
	t.expect_false(db.has_variable("trust", "scene"), "旧名已移除")
	t.expect_true(db.has_variable("trust_level", "scene"), "新名可查")
	t.expect_false(db.rename_variable("trust_level", "scene", "has_chip"), "不能与已有变量重名")
	t.expect_false(db.rename_variable("trust_level", "scene", "  "), "不能改为空名")

	# 统一变量选项：供物品/对话编辑器读取
	var options: Array = db.variable_options()
	t.expect_true(options.size() > 0, "变量选项列表")
	var trust_option: Dictionary = {}
	for opt in options:
		if str(opt.get("name", "")) == "trust_level":
			trust_option = opt
			break
	t.expect(trust_option.get("type"), "num", "变量选项包含类型")
	t.expect(trust_option.get("scope"), "scene", "变量选项包含作用域")
	t.expect(db.type_of("trust_level"), "num", "type_of")
	t.expect(db.scope_of("trust_level"), "scene", "scope_of")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_PATH))
