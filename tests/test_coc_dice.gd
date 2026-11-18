extends RefCounted

const CoCDice = preload("res://Sctipt/CoC/CoCDice.gd")

class StubRng:
	var queue: Array = []
	func _init(values: Array) -> void:
		queue = values.duplicate()
	func randi_range(_lo: int, _hi: int) -> int:
		return int(queue.pop_front())

func run(t) -> void:
	# 基础：个位 2，十位 3 → 32
	var r1 = CoCDice.d100(StubRng.new([2, 3]))
	t.expect(r1["value"], 32, "普通 d100")
	# 奖励骰：92 与 32 取小 → 32
	var r2 = CoCDice.d100(StubRng.new([2, 9, 3]), 1, 0)
	t.expect(r2["value"], 32, "奖励骰取小")
	# 惩罚骰：取大 → 92
	var r3 = CoCDice.d100(StubRng.new([2, 9, 3]), 0, 1)
	t.expect(r3["value"], 92, "惩罚骰取大")
	# 00 = 100，奖励骰应避开
	var r4 = CoCDice.d100(StubRng.new([0, 0, 5]), 1, 0)
	t.expect(r4["value"], 50, "00 视为 100")
	# 奖励与惩罚抵消
	var r5 = CoCDice.d100(StubRng.new([2, 3]), 1, 1)
	t.expect(r5["value"], 32, "奖励惩罚抵消")
	# 两个奖励骰：个位 5，十位 9/3/7 → 35
	var r6 = CoCDice.d100(StubRng.new([5, 9, 3, 7]), 2, 0)
	t.expect(r6["value"], 35, "两个奖励骰")
	# 两个惩罚骰：取最大 → 95
	var r7 = CoCDice.d100(StubRng.new([5, 9, 3, 7]), 0, 2)
	t.expect(r7["value"], 95, "两个惩罚骰")
