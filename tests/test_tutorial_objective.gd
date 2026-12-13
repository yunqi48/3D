extends RefCounted

## 真实教程数据：物件模式写入 home_key / message 后，目标提示要跟着更新。
## 回归用例：script 曾读取旧图模式的 home_found_keys / home_heard_message。

const SCENE := "res://Scene/tutorial_home.tscn"
const FLAGS := ["home_key", "message", "cola", "gun"]


func run(t) -> void:
	SkillManager.reset_for_test()
	for key in FLAGS:
		GameState.vars.erase(key)

	var home = load(SCENE).instantiate()
	home.set("interaction_path", "res://Text/tutorial_home_interactions.json")
	home._ready()
	var objective: Label = home.get("_objective")
	t.expect_true(objective.text.contains("检查房间"), "初始目标是找车钥匙")

	home.call("_on_hotspot", "coat")
	t.expect_true(bool(GameState.vars.get("home_key", false)), "外套写入 home_key")
	t.expect_true(objective.text.contains("点击门"), "拿到钥匙后目标更新为离开家")

	home.free()
	SkillManager.reset_for_test()
	for key in FLAGS:
		GameState.vars.erase(key)
