extends Node3D

## 主线入口：根据剧情状态决定从哪一段对话开始。
## use_scene_flow=true 时改由 Text/Scenes.json 的开始节点和转场驱动。
## 需要别的触发点时，直接调用 $Mainpanle.start_dialogue("Bunker.xxx")。

const DIRECTOR_SCRIPT := preload("res://Sctipt/SceneDirector.gd")

@onready var panel: Node = $Mainpanle

## 默认关闭：保持现有 Bunker 入口。整理好场景图后再打开。
@export var use_scene_flow := false
@export_file("*.json") var scenes_path := "res://Text/Scenes.json"

var director


func _ready() -> void:
	director = DIRECTOR_SCRIPT.new()
	director.name = "SceneDirector"
	director.scenes_path = scenes_path
	add_child(director)
	director.scene_entered.connect(func(scene_id: String) -> void:
		print("[SceneFlow] 进入场景: ", scene_id))
	director.flow_finished.connect(func() -> void:
		print("[SceneFlow] 流程结束"))

	var loaded: bool = director.load_scenes()
	panel.connect("dialogue_finished", Callable(self, "_on_dialogue_finished"))

	if use_scene_flow and loaded and director.start(panel):
		return
	if use_scene_flow:
		print("[SceneFlow] 场景流启动失败，回退到 Main._pick_entry()")
	# 非场景流入口固定从 Bunker 开始，先补齐 Bunker 的状态默认值。
	GameState.apply_state_defaults("Bunker")
	panel.call("start_dialogue", _pick_entry())


func _on_dialogue_finished(_entry_name: String) -> void:
	if use_scene_flow and director != null:
		director.on_dialogue_finished(panel)


func _pick_entry() -> String:
	if bool(GameState.vars.get("has_chip", false)):
		return "Bunker.030"
	if bool(GameState.vars.get("accepted_chip", false)):
		return "Bunker.010"
	return "Bunker.001"
