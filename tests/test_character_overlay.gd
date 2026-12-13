extends RefCounted

## 运行时资源覆盖层：默认数据 + user:// 覆盖；版本、坏档、写入失败。

const DEFAULT_PATH := "user://overlay_defaults.json"
const OVERLAY_PATH := "user://overlay_state.json"


func run(t) -> void:
	var old_path := CharacterDB.path
	var old_overlay := CharacterDB.override_path
	var old_enabled := CharacterDB.override_enabled

	CharacterDB.path = DEFAULT_PATH
	CharacterDB.override_path = OVERLAY_PATH
	CharacterDB.override_enabled = true
	_remove(OVERLAY_PATH)
	JsonHelper.save_json_file(DEFAULT_PATH, [_player()])
	CharacterDB.reload_from_disk()
	t.expect(CharacterDB.active_sheet().resource_value("MP"), 10, "读取默认资源")
	t.expect_true(CharacterDB.active_sheet().spend_resource("MP", 3), "扣除资源")
	t.expect_true(CharacterDB.save_runtime(), "写入覆盖层")
	t.expect_true(FileAccess.file_exists(OVERLAY_PATH), "覆盖层文件存在")

	CharacterDB.reload_from_disk()
	t.expect(CharacterDB.active_sheet().resource_value("MP"), 7, "重启后保留资源")

	var raw = JsonHelper.read_json_file(OVERLAY_PATH)
	raw["version"] = 999
	JsonHelper.save_json_file(OVERLAY_PATH, raw)
	CharacterDB.reload_from_disk()
	t.expect(CharacterDB.active_sheet().resource_value("MP"), 10, "版本不支持时回退默认")

	var file = FileAccess.open(OVERLAY_PATH, FileAccess.WRITE)
	file.store_string("{bad json")
	file.close()
	CharacterDB.reload_from_disk()
	t.expect(CharacterDB.active_sheet().resource_value("MP"), 10, "坏档回退默认")

	CharacterDB.override_path = "user://missing_dir/state.json"
	t.expect_false(CharacterDB.save_runtime(), "目录不存在时保存失败")

	CharacterDB.path = old_path
	CharacterDB.override_path = old_overlay
	CharacterDB.override_enabled = old_enabled
	CharacterDB.reload_from_disk()
	_remove(DEFAULT_PATH)
	_remove(OVERLAY_PATH)


func _player() -> Dictionary:
	return {
		"pid": 2, "name": "测试", "is_player": true,
		"sheet": {
			"age": 30,
			"characteristics": {"STR": 60, "CON": 60, "SIZ": 55, "DEX": 75, "APP": 50, "INT": 50, "POW": 60, "EDU": 55},
			"luck": 45, "skills": {}, "credit_rating": 15,
			"resources": {"MP": 10},
		},
	}


func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
