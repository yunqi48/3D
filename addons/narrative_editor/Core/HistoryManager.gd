class_name NarrativeHistoryManager
extends RefCounted

## 轻量快照历史。用于物品/状态这类“整份数据快照”编辑器。
## 对话编辑器仍用 Godot UndoRedo；工作区统一分发撤销/重做。

signal changed

var limit := 50

var _undo: Array = []
var _redo: Array = []
var _current = null
var _has_current := false


func reset(snapshot) -> void:
	_undo.clear()
	_redo.clear()
	_current = snapshot
	_has_current = true
	changed.emit()


func record(snapshot) -> void:
	if not _has_current:
		reset(snapshot)
		return
	if snapshot == _current:
		return
	_undo.append(_current)
	if _undo.size() > limit:
		_undo.pop_front()
	_redo.clear()
	_current = snapshot
	changed.emit()


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


func undo():
	if _undo.is_empty():
		return null
	_redo.append(_current)
	_current = _undo.pop_back()
	changed.emit()
	return _current


func redo():
	if _redo.is_empty():
		return null
	_undo.append(_current)
	_current = _redo.pop_back()
	changed.emit()
	return _current


func current():
	return _current
