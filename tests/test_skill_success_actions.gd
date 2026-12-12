extends RefCounted

## 主动检定成功动作（hotspot.skill_success_actions）：
## - 点击热点本身不再自动触发检定/成功动作；
## - 玩家主动检定成功后才执行；
## - 如果成功时热点还没被点击过，先缓存，首次点击显示描述后再执行。

const FIXTURE := "res://tests/fixtures/tutorial_home_interactions.json"
const TEMP := "user://skill_success_actions_test.json"
const SCENE := "res://Scene/tutorial_home.tscn"
const VAR := "test_skill_cola"


func run(t) -> void:
	var data: Dictionary = JsonHelper.read_json_file(FIXTURE)
	t.expect_true(not data.is_empty(), "读取交互夹具")
	if data.is_empty():
		return
	data["hotspots"]["desk"] = {
		"label": "书桌",
		"mode": "object",
		"description": "",
		"content": "桌子上比较乱",
		"requires_skill": "侦查",
		"skill_success_actions": [
			{"type": "show_text", "text": "找到了可乐"},
			{"type": "set_flag", "kind": "bool", "name": VAR, "op": "set", "value": true},
		],
		"states": [
			{"if": [["bool", VAR, "==", false]], "text": "桌子上比较乱"},
		],
	}
	JsonHelper.save_json_file(TEMP, data)

	var packed = load(SCENE)
	t.expect_true(packed != null, "教程场景可加载")
	if packed == null:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP))
		return

	# 情况 1：先点书桌看描述，再主动侦查成功 -> 执行成功动作。
	GameState.vars[VAR] = false
	var home = packed.instantiate()
	home.set("interaction_path", TEMP)
	home._ready()
	home.call("_on_hotspot", "desk")
	t.expect_false(bool(GameState.vars.get(VAR, true)), "点击书桌不会自动检定/自动拿到可乐")
	home.call("_unlock_skill", "侦查")
	t.expect_true(bool(GameState.vars.get(VAR, false)), "主动侦查成功后执行成功动作")
	var home_panel = home.get("_panel")
	var home_speak: RichTextLabel = home_panel.get_node("DialogueBox/Margin/VBox/Line/SpeakText")
	t.expect(home_speak.text, "找到了可乐", "成功动作先显示状态文本")
	home.free()

	# 情况 2：先主动侦查成功（还没点过书桌）-> 缓存，首次点击后再执行。
	GameState.vars[VAR] = false
	var home2 = packed.instantiate()
	home2.set("interaction_path", TEMP)
	home2._ready()
	home2.call("_unlock_skill", "侦查")
	t.expect_false(bool(GameState.vars.get(VAR, true)), "未点击物件时先缓存成功动作")
	var pending: Dictionary = home2.get("_pending_skill_actions")
	t.expect_true(pending.has("desk"), "成功动作缓存到书桌")
	home2.call("_on_hotspot", "desk")
	t.expect_true(bool(GameState.vars.get(VAR, false)), "首次点击显示描述后补执行成功动作")
	t.expect_false((home2.get("_pending_skill_actions") as Dictionary).has("desk"), "缓存已消费")
	var home2_panel = home2.get("_panel")
	var home2_speak: RichTextLabel = home2_panel.get_node("DialogueBox/Margin/VBox/Line/SpeakText")
	t.expect(home2_speak.text, "找到了可乐", "缓存动作也先显示状态文本")
	home2.free()

	GameState.vars.erase(VAR)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP))
