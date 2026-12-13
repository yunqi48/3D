extends RefCounted

## M3：场景工作区三标签页 + SceneContext 接入。

const WORKSPACE := preload("res://addons/narrative_editor/SceneWorkspace/SceneWorkspace.gd")
const DB := preload("res://addons/narrative_editor/Core/SceneDatabase.gd")
const CTX := preload("res://addons/narrative_editor/Core/SceneContext.gd")


func run(t) -> void:
	var db = DB.empty()
	var scene = db.add_scene("Bunker", "Bunker", "res://Text/Text.json", "Bunker.001")
	scene["files"]["interactions"] = ""

	var workspace = WORKSPACE.new()
	workspace._ready()
	var tabs: TabContainer = workspace.get("_tabs")
	t.expect_true(tabs != null and tabs.get_tab_count() == 3, "工作区有三个标签页")
	t.expect(tabs.get_tab_title(0), "对话", "第一个标签是对话")
	t.expect(tabs.get_tab_title(1), "物品", "第二个标签是物品")
	t.expect(tabs.get_tab_title(2), "状态", "第三个标签是状态")

	var ctx = CTX.new()
	ctx.set_scene(db, "Bunker")
	workspace.set_context(ctx)
	t.expect(workspace.current_scene_id, "Bunker", "工作区记录当前场景")

	var dialogue = workspace.get("_dialogue_editor")
	t.expect(dialogue.get("current_path"), "res://Text/Text.json", "对话标签加载场景文件")
	var interaction = workspace.get("_interaction_editor")
	t.expect(interaction.current_file_path(), "", "无交互文件时为空")

	t.expect_false(workspace.has_unsaved_changes(), "刚进入场景不脏")
	workspace.mark_dirty()
	t.expect_true(workspace.has_unsaved_changes(), "工作区可标记未保存")
	workspace.discard_changes()
	t.expect_false(workspace.has_unsaved_changes(), "放弃修改后恢复干净")

	# 切换到一个同时配置了对话和交互文件的场景
	var home = db.add_scene("accidental_home", "accidental_home",
		"res://Text/Accidental home.json", "accidental_home.001")
	home["files"]["interactions"] = "res://Text/tutorial_home_interactions.json"
	var home_ctx = CTX.new()
	home_ctx.set_scene(db, "accidental_home")
	workspace.set_context(home_ctx)
	t.expect(workspace.current_scene_id, "accidental_home", "切换到第二个场景")
	t.expect(dialogue.get("current_path"), "res://Text/Accidental home.json", "第二个场景的对话文件")
	t.expect(interaction.current_file_path(), "res://Text/tutorial_home_interactions.json", "第二个场景的交互文件")
	t.expect_true(interaction.get("data").has("hotspots"), "交互文件已加载")
	t.expect_false(workspace.has_unsaved_changes(), "切换场景后不脏")

	# M5：工作区按当前标签页分发撤销/重做
	var state = workspace.get("_state_editor")
	state.call("_on_add_variable")
	t.expect_true(state.has_unsaved_changes(), "状态新增后未保存")
	workspace.call("_switch_tab", 2)
	workspace.call("_on_undo")
	t.expect_false(state.has_unsaved_changes(), "工作区撤销状态标签")
	workspace.call("_on_redo")
	t.expect_true(state.has_unsaved_changes(), "工作区重做状态标签")
	workspace.discard_changes()

	# M5：统一校验入口
	var all: Array = workspace.validate_all()
	t.expect_true(all is Array, "工作区校验返回数组")
	for item in all:
		t.expect_true(item.has("domain"), "校验问题带 domain")

	workspace.free()
