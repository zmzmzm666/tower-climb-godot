class_name FloorRules
extends RefCounted
## 每层小怪按基准生命合计随机，Boss 种类和数量保持不变。

const SMALL_KINDS := ["grunt", "runner", "tank", "ranged"]
const BOSS_KINDS := ["boss", "boss_ranged"]

static func baseline_counts(floor: Dictionary) -> Dictionary:
	var counts := {"grunt": 0, "runner": 0, "tank": 0, "ranged": 0, "boss": 0, "boss_ranged": 0}
	for raw in floor.get("spawns", []):
		var kind := str(raw.get("type", ""))
		if counts.has(kind):
			counts[kind] = int(counts[kind]) + int(raw.get("count", 0))
	return counts

static func small_total(counts: Dictionary) -> int:
	var n := 0
	for kind in SMALL_KINDS:
		n += int(counts.get(kind, 0))
	return n

static func small_base_hp(counts: Dictionary, enemies: Dictionary) -> float:
	var hp := 0.0
	for kind in SMALL_KINDS:
		var base: Dictionary = enemies.get(kind, {})
		hp += float(counts.get(kind, 0)) * float(base.get("hp", 0.0))
	return hp

static func rounded_delta(value: float) -> int:
	return maxi(1, roundi(value))

static func existing_range(base_count: int, float_ratio: float) -> Vector2i:
	var delta := rounded_delta(float(base_count) * float_ratio)
	var lo := maxi(1, base_count - delta)
	var hi := base_count + delta
	return Vector2i(lo, hi)

static func new_type_max(baseline_total: int, cap_ratio: float) -> int:
	return rounded_delta(float(baseline_total) * cap_ratio)

static func total_delta(baseline_total: int, count_tol: float) -> int:
	return rounded_delta(float(baseline_total) * count_tol)

static func valid_combos(floor: Dictionary, enemies: Dictionary, settings: Dictionary) -> Array:
	var base := baseline_counts(floor)
	var base_total := small_total(base)
	var base_hp := small_base_hp(base, enemies)
	var float_ratio := float(settings.get("monsterFloatRatio", 0.35))
	var new_cap := float(settings.get("monsterNewTypeCapRatio", 0.35))
	var count_tol := float(settings.get("monsterCountTolerance", 0.12))
	var hp_tol := float(settings.get("monsterHpTolerance", 0.08))
	var ranges: Array = []
	for kind in SMALL_KINDS:
		var n := int(base.get(kind, 0))
		if n > 0:
			ranges.append(existing_range(n, float_ratio))
		else:
			ranges.append(Vector2i(0, new_type_max(base_total, new_cap)))
	var combos: Array = []
	for grunt in range(ranges[0].x, ranges[0].y + 1):
		if grunt < 1:
			continue
		for runner in range(ranges[1].x, ranges[1].y + 1):
			for tank in range(ranges[2].x, ranges[2].y + 1):
				for ranged in range(ranges[3].x, ranges[3].y + 1):
					var counts := {"grunt": grunt, "runner": runner, "tank": tank, "ranged": ranged}
					var total := small_total(counts)
					if absi(total - base_total) > total_delta(base_total, count_tol):
						continue
					var hp := small_base_hp(counts, enemies)
					if absf(hp - base_hp) > base_hp * hp_tol + 0.0001:
						continue
					combos.append(counts)
	if combos.is_empty():
		combos.append({
			"grunt": int(base.grunt),
			"runner": int(base.runner),
			"tank": int(base.tank),
			"ranged": int(base.ranged),
		})
	return combos

static func roll_counts(floor: Dictionary, enemies: Dictionary, settings: Dictionary, pick: int = -1) -> Dictionary:
	var combos := valid_combos(floor, enemies, settings)
	var idx := pick
	if idx < 0:
		idx = randi() % combos.size()
	idx = clampi(idx, 0, combos.size() - 1)
	return (combos[idx] as Dictionary).duplicate(true)

static func roll_spawns(floor: Dictionary, enemies: Dictionary, settings: Dictionary, pick: int = -1) -> Array:
	var counts := roll_counts(floor, enemies, settings, pick)
	var base := baseline_counts(floor)
	var out: Array = []
	for kind in SMALL_KINDS:
		var n := int(counts.get(kind, 0))
		if n > 0:
			out.append({"type": kind, "count": n})
	for kind in BOSS_KINDS:
		var n := int(base.get(kind, 0))
		if n > 0:
			out.append({"type": kind, "count": n})
	return out

static func within_tolerance(floor: Dictionary, counts: Dictionary, enemies: Dictionary, settings: Dictionary) -> bool:
	var base := baseline_counts(floor)
	var base_total := small_total(base)
	var base_hp := small_base_hp(base, enemies)
	var float_ratio := float(settings.get("monsterFloatRatio", 0.35))
	var new_cap := float(settings.get("monsterNewTypeCapRatio", 0.35))
	var count_tol := float(settings.get("monsterCountTolerance", 0.12))
	var hp_tol := float(settings.get("monsterHpTolerance", 0.08))
	if int(counts.get("grunt", 0)) < 1:
		return false
	for kind in SMALL_KINDS:
		var n := int(counts.get(kind, 0))
		var b := int(base.get(kind, 0))
		if b > 0:
			var span := existing_range(b, float_ratio)
			if n < span.x or n > span.y:
				return false
		elif n < 0 or n > new_type_max(base_total, new_cap):
			return false
	var total := small_total(counts)
	if absi(total - base_total) > total_delta(base_total, count_tol):
		return false
	var hp := small_base_hp(counts, enemies)
	if absf(hp - base_hp) > base_hp * hp_tol + 0.0001:
		return false
	if int(counts.get("boss", 0)) != int(base.boss) or int(counts.get("boss_ranged", 0)) != int(base.boss_ranged):
		return false
	return true
