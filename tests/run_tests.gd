extends SceneTree

const MECHANISM_TESTS := [
	"res://tests/test_graph_model.gd",
	"res://tests/test_validator.gd",
	"res://tests/test_auto_layout.gd",
	"res://tests/test_json_io.gd",
	"res://tests/test_coc_dice.gd",
	"res://tests/test_coc_rules.gd",
	"res://tests/test_coc_sheet.gd",
	"res://tests/test_coc_creation.gd",
	"res://tests/test_coc_dialogue.gd",
	"res://tests/test_dialogue_wait.gd",
	"res://tests/test_dialogue_lifecycle.gd",
	"res://tests/test_room_exploration_session.gd",
	"res://tests/test_exploration_flow.gd",
	"res://tests/test_exploration_validator.gd",
	"res://tests/test_interaction_graph.gd",
	"res://tests/test_state_table.gd",
	"res://tests/test_interaction_runner.gd",
	"res://tests/test_skill_runner.gd",
	"res://tests/test_skill_target_detector.gd",
	"res://tests/test_skill_manager.gd",
	"res://tests/test_dialogue_global_check.gd",
	"res://tests/test_skill_toolbar.gd",
	"res://tests/test_check_popup.gd",
	"res://tests/test_skill_editor.gd",
	"res://tests/test_scene_database.gd",
	"res://tests/test_scene_validator.gd",
	"res://tests/test_scene_editor.gd",
	"res://tests/test_scene_context.gd",
	"res://tests/test_dialogue_editor_tab.gd",
	"res://tests/test_editor_router.gd",
	"res://tests/test_scene_workspace.gd",
	"res://tests/test_state_database.gd",
	"res://tests/test_state_validator.gd",
	"res://tests/test_state_editor.gd",
	"res://tests/test_history_manager.gd",
	"res://tests/test_interaction_validator.gd",
	"res://tests/test_action_registry.gd",
	"res://tests/test_state_selector.gd",
	"res://tests/test_condition_editor.gd",
	"res://tests/test_game_state.gd",
	"res://tests/test_input_ui_gate.gd",
	"res://tests/test_validation_service.gd",
	"res://tests/test_migration_service.gd",
	"res://tests/test_scene_director.gd",
	"res://tests/test_transition_controller.gd",
	"res://tests/test_dialogue_transition.gd",
	"res://tests/test_transition_trigger.gd",
	"res://tests/test_async_runner.gd",
]

const CONTRACT_TESTS := [
	"res://tests/test_characters.gd",
	"res://tests/test_coc_data.gd",
	"res://tests/test_character_resources.gd",
	"res://tests/test_text_data.gd",
	"res://tests/test_accidental_story.gd",
	"res://tests/test_skill_config.gd",
	"res://tests/test_transition_compat.gd",
	"res://tests/test_data_contracts.gd",
]

const INTEGRATION_TESTS := [
	"res://tests/test_room_exploration_flow.gd",
	"res://tests/test_tutorial_home.gd",
	"res://tests/test_tutorial_objective.gd",
	"res://tests/test_skill_success_actions.gd",
	"res://tests/test_skill_tutorial_integration.gd",
	"res://tests/test_scene_interaction_panel.gd",
	"res://tests/test_main_boot.gd",
	"res://tests/test_character_overlay.gd",
	"res://tests/test_scene_switch_real.gd",
]

var _checks := 0
var _failures := 0

func _initialize() -> void:
	# 用 load() 延迟到运行时：--script 主脚本会在 autoload 注册前编译，
	# 直接写 CharacterDB.override_enabled 会让 CharacterSheet 的 GameState 引用解析失败。
	var character_db = load("res://Sctipt/CharacterDB.gd")
	if character_db != null:
		character_db.override_enabled = false
	await _run_group("机制", MECHANISM_TESTS)
	await _run_group("数据契约", CONTRACT_TESTS)
	await _run_group("真实流程", INTEGRATION_TESTS)
	print("checks=%d failures=%d" % [_checks, _failures])
	if _failures == 0:
		print("ALL TESTS PASSED")
		quit(0)
	else:
		printerr("TESTS FAILED")
		quit(1)


func _run_group(label: String, paths: Array) -> void:
	print("===== %s =====" % label)
	for path in paths:
		var script: GDScript = load(path)
		if script == null or not script.can_instantiate():
			printerr("无法加载测试: ", path)
			_failures += 1
			continue
		print("== ", path)
		var test = script.new()
		if test.has_method("run_async"):
			await test.run_async(self)
		else:
			test.run(self)

func expect(actual, expected, msg: String) -> void:
	_checks += 1
	if typeof(actual) != typeof(expected) or actual != expected:
		_failures += 1
		printerr("FAIL: %s (expected=%s actual=%s)" % [msg, str(expected), str(actual)])

func expect_true(cond: bool, msg: String) -> void:
	expect(cond, true, msg)

func expect_false(cond: bool, msg: String) -> void:
	expect(cond, false, msg)

func expect_has_issue(issues: Array, code: String, msg: String) -> void:
	var found := false
	for it in issues:
		if it.get("code", "") == code:
			found = true
			break
	expect_true(found, msg)
