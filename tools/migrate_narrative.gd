extends SceneTree

## 剧情数据迁移工具。
## 用法：
##   演练：godot --headless --path . --script res://tools/migrate_narrative.gd
##   执行：godot --headless --path . --script res://tools/migrate_narrative.gd -- --apply
## 执行前会自动备份到 Text/Backups/<时间戳>/，并在备份目录写 report.md。

const DB := preload("res://addons/narrative_editor/Core/SceneDatabase.gd")
const MIGRATION := preload("res://addons/narrative_editor/Core/MigrationService.gd")


func _initialize() -> void:
	var apply := OS.get_cmdline_user_args().has("--apply")
	var db = DB.new()
	db.load_from(DB.DEFAULT_PATH)
	var backup_root := MIGRATION.default_backup_root() if apply else ""
	var report: Dictionary = MIGRATION.migrate(db, DB.DIALOGUE_SOURCES, backup_root, apply)
	print("=== narrative migration ===")
	print("mode=", "apply" if apply else "dry-run")
	print(JSON.stringify(report, "  "))
	print("=== done ===")
	quit(0 if str(report.get("error", "")).is_empty() else 1)
