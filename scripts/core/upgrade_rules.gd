class_name UpgradeRules
extends RefCounted
## V0.2.0 卡牌结算。
## 属性卡每张占一个槽。专精不占槽，只强化拿到它之前已经在槽里、并且强化次数还没到上限的同属性卡。
## 每张属性卡最多被专精强化 spec_max_times 次（表里是 2）。每次把这张卡当前加成再乘 (1 + value)。
## 之后才拿到的属性卡不会吃到已经结算过的专精。
## 效果卡第一次占一个槽，再次选择只加层数。攻速仍从基础间隔按每张卡当前缩短比例连乘。

const MIN_ATTACK_INTERVAL := 0.08
const SPEC_MAX_TIMES := 2

static func apply(player: Dictionary, card: Dictionary) -> void:
	_ensure_state(player)
	if str(card.get("effect", "")) == "specialize" or str(card.get("cardType", "")) == "spec":
		_apply_spec(player, card)
		return
	if str(card.get("cardType", "")) == "effect":
		_apply_effect(player, card)
		return
	_apply_base(player, card)

static func can_take(player: Dictionary, card: Dictionary, slot_cap: int) -> String:
	_ensure_state(player)
	if at_hold_limit(player, card):
		return "capped"
	if exclusive_blocked(player, card):
		return "exclusive"
	if needs_slot(player, card) and player.slots.size() >= slot_cap:
		return "full"
	return ""

static func needs_slot(player: Dictionary, card: Dictionary) -> bool:
	_ensure_state(player)
	if str(card.get("cardType", "")) == "spec" or str(card.get("effect", "")) == "specialize":
		return false
	if str(card.get("cardType", "")) == "effect":
		return _find_slot(player, str(card.get("id", ""))) < 0
	return true

static func at_hold_limit(player: Dictionary, card: Dictionary) -> bool:
	_ensure_state(player)
	var cap := int(card.get("maxStacks", 0))
	if cap <= 0:
		return false
	var idx := _find_slot(player, str(card.get("id", "")))
	if idx < 0:
		return false
	var slot: Dictionary = player.slots[idx]
	if str(slot.get("card_type", "")) == "effect":
		return int(slot.get("stacks", 1)) >= cap
	return _count_id(player, str(card.get("id", ""))) >= cap

static func exclusive_blocked(player: Dictionary, card: Dictionary) -> bool:
	return exclusive_conflict_id(player, card) != ""

static func exclusive_conflict_id(player: Dictionary, card: Dictionary) -> String:
	_ensure_state(player)
	for raw in card.get("exclusive", []):
		var other := str(raw)
		if _find_slot(player, other) >= 0:
			return other
	return ""

static func discard_slot(player: Dictionary, index: int) -> void:
	_ensure_state(player)
	if index < 0 or index >= player.slots.size():
		return
	var slot: Dictionary = player.slots[index]
	if str(slot.get("card_type", "")) != "effect":
		_apply_stat_delta(player, str(slot.get("effect", "")), -float(slot.get("applied", 0.0)))
	player.slots.remove_at(index)
	if str(slot.get("effect", "")) == "attackIntervalMul" or str(slot.get("stat", "")) == "attackSpeed":
		_replay_attack_interval(player)

static func slot_label(slot: Dictionary) -> String:
	var plus := 0
	if str(slot.get("card_type", "")) == "effect":
		plus = maxi(0, int(slot.get("stacks", 1)) - 1)
	else:
		plus = maxi(0, int(slot.get("spec_times", 0)))
	var marks := ""
	for _i in plus:
		marks += "+"
	return str(slot.get("name", "")) + marks

static func adjusted_cards(cards: Array, player: Dictionary, boss_mul: float) -> Array:
	_ensure_state(player)
	var out: Array = []
	for c in cards:
		var copy: Dictionary = (c as Dictionary).duplicate(true)
		var w := float(copy.get("weight", 1.0))
		if at_hold_limit(player, copy):
			w = 0.0
		if boss_mul != 1.0 and str(copy.get("cardType", "")) == "effect":
			w *= boss_mul
		copy["weight"] = w
		out.append(copy)
	return out

static func preview_text(player: Dictionary, card: Dictionary) -> String:
	if player.is_empty() or not player.has("attack_damage"):
		return ""
	var after: Dictionary = player.duplicate(true)
	apply(after, card)
	var effect := str(card.get("effect", ""))
	var stat := str(card.get("stat", ""))
	if effect == "attackDamageAdd" or (effect == "specialize" and stat == "attack"):
		return _arrow("攻击力", float(player.attack_damage), float(after.attack_damage))
	if effect == "attackIntervalMul" or (effect == "specialize" and stat == "attackSpeed"):
		return _arrow("攻击间隔", float(player.attack_interval), float(after.attack_interval), true) + " 秒"
	if effect == "maxHpAdd" or (effect == "specialize" and stat == "hp"):
		if is_equal_approx(float(player.max_hp), float(after.max_hp)) and is_equal_approx(float(player.hp), float(after.hp)):
			return "最大生命 %s 不变" % _fmt(float(player.max_hp))
		return "最大生命 %s → %s，生命 %s → %s" % [
			_fmt(float(player.max_hp)), _fmt(float(after.max_hp)),
			_fmt(float(player.hp)), _fmt(float(after.hp)),
		]
	if effect == "moveSpeedAdd":
		return _arrow("移动速度", float(player.move_speed), float(after.move_speed))
	if str(card.get("cardType", "")) == "effect":
		return slot_label(_preview_effect_slot(after, str(card.get("id", ""))))
	return ""

## rolls 里的每个数要在 [0, 1)。缺省时用 randf。权重为 0 的卡不参与。按权重不放回抽 count 张。
static func weighted_sample(cards: Array, count: int, rolls: Array = []) -> Array:
	var pool: Array = []
	for c in cards:
		if float(c.get("weight", 1.0)) > 0.0:
			pool.append(c)
	var out: Array = []
	var n := mini(count, pool.size())
	for i in n:
		var idx := _pick_index(pool, rolls, i)
		out.append(pool[idx])
		pool.remove_at(idx)
	return out

## 五选一：前三张按普通权重，后两张只从效果卡抽取。
static func reward_sample(cards: Array, normal_count: int, effect_count: int, rolls: Array = []) -> Array:
	var normal_pool: Array = []
	for c in cards:
		if float(c.get("weight", 1.0)) > 0.0:
			normal_pool.append(c)
	var picked: Array = weighted_sample(normal_pool, normal_count, rolls)
	var banned := {}
	for c in picked:
		banned[str(c.get("id", ""))] = true
	var effect_pool: Array = []
	for c in cards:
		if str(c.get("cardType", "")) != "effect":
			continue
		if float(c.get("weight", 1.0)) <= 0.0:
			continue
		if banned.has(str(c.get("id", ""))):
			continue
		effect_pool.append(c)
	var effect_rolls: Array = []
	if rolls.size() > normal_count:
		effect_rolls = rolls.slice(normal_count)
	picked.append_array(weighted_sample(effect_pool, effect_count, effect_rolls))
	return picked

static func move_gain(_current_speed: float, card: Dictionary) -> float:
	return float(card.get("value", 0.0))

static func shot_damage(attack: float, bullet_count: int, floor_ratio: float) -> float:
	var n := maxi(bullet_count, 1)
	var raw := attack * (1.0 - float(n - 1) / 10.0)
	return floor_damage(raw, attack, floor_ratio)

static func floor_damage(raw: float, attack: float, floor_ratio: float) -> float:
	return maxf(raw, attack * floor_ratio)

static func bounce_damage(current: float, retain: float, attack: float, floor_ratio: float) -> float:
	return floor_damage(current * retain, attack, floor_ratio)

static func pierce_next(current: float, falloff: float, attack: float, floor_ratio: float) -> float:
	return floor_damage(current * (1.0 - falloff), attack, floor_ratio)

static func split_child_damage(basis: float, attack: float, floor_ratio: float) -> float:
	return floor_damage(basis * 0.5, attack, floor_ratio)

static func charge_start_speed(move_speed: float, speed_sub: float, minimum: float) -> float:
	return maxf(minimum, move_speed - speed_sub)

static func _ensure_state(player: Dictionary) -> void:
	if not player.has("slots") or not (player.slots is Array):
		player.slots = []
	if not player.has("base_attack_interval"):
		player.base_attack_interval = float(player.get("attack_interval", 0.45))
	if not player.has("spec_max_times"):
		player.spec_max_times = SPEC_MAX_TIMES

static func _apply_base(player: Dictionary, card: Dictionary) -> void:
	var effect := str(card.get("effect", ""))
	var value := float(card.get("value", 0.0))
	var applied := value
	if effect == "moveSpeedAdd":
		applied = move_gain(float(player.move_speed), card)
	elif effect == "attackIntervalMul":
		applied = -value if value < 0.0 else value
	var slot := {
		"id": str(card.get("id", "")),
		"name": str(card.get("name", "")),
		"card_type": "base",
		"stat": str(card.get("stat", "")),
		"effect": effect,
		"stacks": 1,
		"spec_times": 0,
		"original": applied,
		"applied": applied,
	}
	player.slots.append(slot)
	if effect == "attackIntervalMul":
		_replay_attack_interval(player)
		return
	_apply_stat_delta(player, effect, applied)

static func _apply_effect(player: Dictionary, card: Dictionary) -> void:
	var id := str(card.get("id", ""))
	var idx := _find_slot(player, id)
	if idx >= 0:
		var slot: Dictionary = player.slots[idx]
		slot.stacks = int(slot.get("stacks", 1)) + 1
		player.slots[idx] = slot
		return
	player.slots.append({
		"id": id,
		"name": str(card.get("name", "")),
		"card_type": "effect",
		"stat": str(card.get("stat", "")),
		"effect": str(card.get("effect", "")),
		"stacks": 1,
		"spec_times": 0,
		"original": 0.0,
		"applied": 0.0,
	})

static func _apply_spec(player: Dictionary, card: Dictionary) -> void:
	var stat := str(card.get("stat", ""))
	var scale := 1.0 + float(card.get("value", 0.0))
	var cap := int(player.get("spec_max_times", SPEC_MAX_TIMES))
	var touched_interval := false
	for i in player.slots.size():
		var slot: Dictionary = player.slots[i]
		if str(slot.get("card_type", "")) == "effect":
			continue
		if str(slot.get("stat", "")) != stat:
			continue
		if int(slot.get("spec_times", 0)) >= cap:
			continue
		var new_mag := float(slot.applied) * scale
		var delta := new_mag - float(slot.applied)
		slot.applied = new_mag
		slot.spec_times = int(slot.spec_times) + 1
		player.slots[i] = slot
		var effect := str(slot.effect)
		if effect == "attackIntervalMul":
			touched_interval = true
		else:
			_apply_stat_delta(player, effect, delta)
	if touched_interval or stat == "attackSpeed":
		_replay_attack_interval(player)

static func _apply_stat_delta(player: Dictionary, effect: String, delta: float) -> void:
	if effect == "attackDamageAdd":
		player.attack_damage = float(player.attack_damage) + delta
	elif effect == "maxHpAdd":
		player.max_hp = float(player.max_hp) + delta
		player.hp = float(player.hp) + delta
		player.hp = clampf(float(player.hp), 1.0, float(player.max_hp))
	elif effect == "moveSpeedAdd":
		player.move_speed = float(player.move_speed) + delta

static func _replay_attack_interval(player: Dictionary) -> void:
	var interval := float(player.base_attack_interval)
	for slot in player.slots:
		if str(slot.get("effect", "")) != "attackIntervalMul":
			continue
		interval = maxf(MIN_ATTACK_INTERVAL, interval * (1.0 - float(slot.applied)))
	player.attack_interval = interval

static func _find_slot(player: Dictionary, id: String) -> int:
	for i in player.slots.size():
		if str(player.slots[i].get("id", "")) == id:
			return i
	return -1

static func _count_id(player: Dictionary, id: String) -> int:
	var n := 0
	for slot in player.slots:
		if str(slot.get("id", "")) == id:
			n += 1
	return n

static func _preview_effect_slot(player: Dictionary, id: String) -> Dictionary:
	var idx := _find_slot(player, id)
	if idx < 0:
		return {}
	return player.slots[idx]

static func _pick_index(pool: Array, rolls: Array, step: int) -> int:
	var total := 0.0
	var weights: Array = []
	for c in pool:
		var w := float(c.get("weight", 1.0))
		if w < 0.0:
			w = 0.0
		weights.append(w)
		total += w
	if total <= 0.0 or pool.is_empty():
		return 0
	var unit := randf()
	if step < rolls.size():
		unit = float(rolls[step])
	var r := unit * total
	var acc := 0.0
	for j in pool.size():
		acc += float(weights[j])
		if acc > r:
			return j
	return pool.size() - 1

static func _fmt(x: float) -> String:
	if absf(x - roundf(x)) < 0.05:
		return str(int(roundf(x)))
	return "%.1f" % x

static func _fmt_interval(x: float) -> String:
	return "%.2f" % x

static func _arrow(label: String, before: float, after: float, is_interval: bool = false) -> String:
	var a := _fmt_interval(before) if is_interval else _fmt(before)
	var b := _fmt_interval(after) if is_interval else _fmt(after)
	if is_equal_approx(before, after):
		return "%s %s 不变" % [label, a]
	return "%s %s → %s" % [label, a, b]
