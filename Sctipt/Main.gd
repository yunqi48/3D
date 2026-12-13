extends Node3D

## 主线入口：始终由 Text/Scenes.json 驱动。
## 场景流启动失败时直接报错，不再回退旧 Bunker 剧情。

const DIRECTOR_SCRIPT := preload("res://Sctipt/SceneDirector.gd")

@onready var panel: Node = $Mainpanle

@export_file("*.json") var scenes_path := "res://Text/Scenes.json"

var director
var _active_panel


func _ready() -> void:
	director = DIRECTOR_SCRIPT.new()
	director.name = "SceneDirector"
	director.scenes_path = scenes_path
	add_child(director)
	director.scene_entered.connect(func(scene_id: String) -> void:
		print("[SceneFlow] 进入场景: ", scene_id))
	director.flow_finished.connect(func() -> void:
		print("[SceneFlow] 流程结束"))
	if not _boot(panel):
		push_error("[SceneFlow] 启动失败：请检查 Text/Scenes.json 的开始节点、对话文件与入口")


## 可测试的启动逻辑：只加载场景流。
func _boot(target_panel) -> bool:
	if director == null or target_panel == null:
		return false
	if not target_panel.has_signal("dialogue_finished"):
		return false
	if not director.load_scenes():
		Debug.narrative("scene", "boot failed: 无法读取场景索引 %s" % scenes_path)
		return false
	_active_panel = target_panel
	if not target_panel.dialogue_finished.is_connected(_on_dialogue_finished):
		target_panel.dialogue_finished.connect(_on_dialogue_finished)
	if not director.start(target_panel):
		Debug.narrative("scene", "boot failed: 场景流无法启动")
		return false
	return true


func _on_dialogue_finished(_entry_name: String) -> void:
	if director != null and _active_panel != null:
		director.on_dialogue_finished(_active_panel)
