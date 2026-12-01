class_name NarrativeJsonService
extends RefCounted

## 统一 JSON 读写入口。
## M2 先复用旧插件的无损 JSON 实现：保留 int/float 词法、未知字段和现有排版，
## 避免新系统一开始就退化成 JSON.stringify。阶段五再把它迁进 Core。

const LOSSLESS_JSON := preload("res://addons/dialogue_graph/json_io.gd")


static func read_file(path: String):
	return LOSSLESS_JSON.read_file(path)


static func save_file(path: String, value) -> bool:
	return LOSSLESS_JSON.save(path, value)


static func parse(text: String):
	return LOSSLESS_JSON.parse(text)


static func stringify(value) -> String:
	return LOSSLESS_JSON.stringify_pretty(value)
