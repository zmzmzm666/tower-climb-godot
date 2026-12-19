class_name RewardRules
extends RefCounted
## 奖励关只出现在非 Boss 层。连续未出现达到保底后，概率提高；Boss 层顺延保底。

static func current_chance(misses: int, pity_pending: bool, settings: Dictionary) -> float:
	var pity_n := int(settings.get("rewardPityMisses", 4))
	if pity_pending or misses >= pity_n:
		return float(settings.get("rewardPityChance", 0.5))
	return float(settings.get("rewardChance", 0.2))

static func roll_floor(is_boss: bool, misses: int, pity_pending: bool, settings: Dictionary, unit: float) -> Dictionary:
	var pity_n := int(settings.get("rewardPityMisses", 4))
	if is_boss:
		var next_misses := misses + 1
		var pending := pity_pending or next_misses >= pity_n
		return {"appeared": false, "misses": next_misses, "pity_pending": pending, "chance": 0.0}
	var chance := current_chance(misses, pity_pending, settings)
	var appeared := unit < chance
	if appeared:
		return {"appeared": true, "misses": 0, "pity_pending": false, "chance": chance}
	var failed_misses := misses + 1
	return {
		"appeared": false,
		"misses": failed_misses,
		"pity_pending": failed_misses >= pity_n,
		"chance": chance,
	}

static func reward_count(picked_time: bool, picked_hp: bool, time_ok: bool, hp_ok: bool) -> int:
	if not picked_time and not picked_hp:
		return 0
	if picked_time and picked_hp:
		return 2 if time_ok and hp_ok else 0
	if picked_time:
		return 1 if time_ok else 0
	return 1 if hp_ok else 0

static func extra_cores(reward_n: int, settings: Dictionary) -> int:
	return maxi(0, reward_n) * int(settings.get("rewardCores", 3))
