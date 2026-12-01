extends RefCounted

## M6：迁移检查与运行时兼容。

const SCENES := preload("res://addons/narrative_editor/Core/SceneDatabase.gd")
const MIGRATION := preload("res://addons/narrative_editor/Core/MigrationService.gd")


func run(t) -> void:
	# 空 SceneDatabase 演练迁移：应补齐场景、状态路径，但不写文件
	var db = SCENES.empty()
	var report: Dictionary = MIGRATION.migrate(db, [], "", false)
	t.expect(report.get("applied"), false, "演练模式不落盘")
	t.expect_true(int(report.get("added_scenes", 0)) >= 1, "补齐缺失场景")
	t.expect_true(int(report.get("assigned_state_paths", 0)) >= 1, "补齐状态文件路径")
	t.expect_true(db.has_scene("Bunker"), "演练数据库包含 Bunker")
	t.expect_true(db.scene("Bunker")["files"]["states"].ends_with(".json"), "Bunker 有状态路径")
	t.expect((report.get("state_files_created", []) as Array).size(), 0, "演练模式不创建状态文件")
	t.expect_true(report.get("runtime_issues", []) is Array, "包含运行时检查结果")

	# 真实 Scenes.json：运行时解析器应能读所有对话和交互文件
	var real_db = SCENES.new()
	real_db.load_from("res://Text/Scenes.json")
	var runtime_issues: Array = MIGRATION.runtime_check(real_db)
	t.expect(runtime_issues.size(), 0, "现有场景通过运行时兼容检查")
