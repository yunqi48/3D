class_name CoCDice
extends RefCounted

## CoC 7e 百分骰。rng 只需实现 randi_range(0, 9)，便于测试注入。

static func d10(rng) -> int:
	return int(rng.randi_range(0, 9))


## bonus / penalty 是净奖励骰数；两者同时存在时先抵消。
## 返回 { value, ones, tens_dice, kept_tens }，value 范围 1-100。
static func d100(rng, bonus := 0, penalty := 0) -> Dictionary:
	var net := bonus - penalty
	var ones := d10(rng)
	var count := 1 + absi(net)
	var values: Array[int] = []
	var tens_dice: Array[int] = []
	for i in count:
		var tens := d10(rng)
		tens_dice.append(tens)
		var v := tens * 10 + ones
		if v == 0:
			v = 100
		values.append(v)
	var kept: int = values[0]
	if net > 0:
		for v in values:
			kept = mini(kept, v)
	elif net < 0:
		for v in values:
			kept = maxi(kept, v)
	return {
		"value": kept,
		"ones": ones,
		"tens_dice": tens_dice,
		"kept_tens": int(kept / 10) if kept < 100 else 0,
	}
