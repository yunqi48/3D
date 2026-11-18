extends Node3D

## 主线入口：根据剧情状态决定从哪一段对话开始。
## 需要别的触发点时，直接调用 $Mainpanle.start_dialogue("Bunker.xxx")。

@onready var panel: Node = $Mainpanle


func _ready() -> void:
	panel.call("start_dialogue", _pick_entry())


func _pick_entry() -> String:
	if bool(GameState.vars.get("has_chip", false)):
		return "Bunker.030"
	if bool(GameState.vars.get("accepted_chip", false)):
		return "Bunker.010"
	return "Bunker.001"
