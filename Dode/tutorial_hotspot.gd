@tool
extends Button

## 2D 教程热点：场景里只保留 id 和布局。
## 描述、状态、动作等都在 Text/tutorial_home_interactions.json 的 hotspots 里编辑。

@export var interaction_id: String = ""


func _ready() -> void:
	# 房间热点只用鼠标点击；Tab 只服务技能栏，空格只推进对话。
	focus_mode = Control.FOCUS_NONE
