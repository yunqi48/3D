extends RefCounted

## M5：快照历史。

const HISTORY := preload("res://addons/narrative_editor/Core/HistoryManager.gd")


func run(t) -> void:
	var history = HISTORY.new()
	history.reset("a")
	t.expect_false(history.can_undo(), "初始不能撤销")
	t.expect_false(history.can_redo(), "初始不能重做")

	history.record("b")
	t.expect_true(history.can_undo(), "记录后可撤销")
	t.expect(history.undo(), "a", "撤销到上一份快照")
	t.expect_true(history.can_redo(), "撤销后可重做")
	t.expect(history.redo(), "b", "重做回到新快照")

	# 相同快照不产生历史
	var undo_before := history.can_undo()
	history.record("b")
	t.expect(history.can_undo(), undo_before, "相同快照不新增历史")

	# 新记录清空 redo
	history.undo()
	history.record("c")
	t.expect_false(history.can_redo(), "新记录后 redo 清空")

	# 上限
	history.limit = 2
	history.reset("0")
	history.record("1")
	history.record("2")
	history.record("3")
	history.undo()
	history.undo()
	t.expect_false(history.can_undo(), "超过上限后最旧历史被丢弃")
