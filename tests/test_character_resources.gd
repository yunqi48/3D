extends RefCounted

## 角色卡资源：读取派生值、写入覆盖值、扣除、保存路径可替换。

const SheetScript = preload("res://Sctipt/CoC/CharacterSheet.gd")
const TEMP_PATH := "user://characters_resources_test.json"


func run(t) -> void:
	var old_path := CharacterDB.path
	CharacterDB.path = TEMP_PATH
	JsonHelper.save_json_file(TEMP_PATH, [
		{
			"pid": 2,
			"name": "测试调查员",
			"is_player": true,
			"sheet": {
				"age": 30,
				"characteristics": {"STR": 60, "CON": 60, "SIZ": 55, "DEX": 75, "APP": 50, "INT": 50, "POW": 60, "EDU": 55},
				"luck": 45,
				"skills": {},
				"credit_rating": 15,
			},
		},
	])
	CharacterDB.reload_from_disk()
	var sheet = CharacterDB.active_sheet()
	t.expect_true(sheet != null, "读取玩家角色卡")
	t.expect(sheet.resource_value("MP"), 12, "MP 回退到派生值")
	t.expect(sheet.resource_value("HP"), 11, "HP 回退到派生值")
	t.expect(sheet.resource_value("LUCK"), 45, "LUCK 回退到 luck")
	t.expect_true(sheet.spend_resource("MP", 3), "MP 足够时扣除成功")
	t.expect(sheet.resource_value("MP"), 9, "MP 扣除正确")
	t.expect_false(sheet.spend_resource("MP", 100), "资源不足时不扣除")
	t.expect(sheet.resource_value("MP"), 9, "资源不足后数值不变")
	sheet.set_resource("MP", 7)
	t.expect(sheet.resource_value("MP"), 7, "set_resource 写入覆盖值")
	t.expect_true(CharacterDB.save_active(), "保存当前角色卡")
	CharacterDB.reload_from_disk()
	sheet = CharacterDB.active_sheet()
	t.expect(sheet.resource_value("MP"), 7, "保存后重新读取保留资源值")

	CharacterDB.path = old_path
	CharacterDB.reload_from_disk()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_PATH))
