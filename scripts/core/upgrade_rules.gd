class_name UpgradeRules
extends RefCounted
## 建议版强化结算。基础卡立刻生效。专精只把「选到它之前已经在包里、而且加成还是原幅度」的同属性基础卡乘上 (1 + value)。
## 不放大角色自己的基础属性，也不改之后才拿到的基础卡。选到时结算一次。
## 攻速按放大后的缩短比例，从基础攻击间隔重新连乘，不把已经缩短掉的秒数再乘 1.8。
## 同一张专精可以再次出现，这是沿用原型（牌留在池里）。再次出现时放大哪些尚未确认：暂定只处理仍是原幅度的基础卡，已经放大过的不再乘一次。
## 移速软上限也尚未在软上限 / 硬上限之间选定，先按卡面上的 softCap、softCapKeep 实现。

const MIN_ATTACK_INTERVAL := 0.08

static func apply(player: Dictionary, card: Dictionary) -> void:
	_ensure_state(player)
	if str(card.get("effect", "")) == "specialize":
		_apply_spec(player, card)
		return
	_apply_base(player, card)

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
	return ""

## rolls 里的每个数要在 [0, 1)。缺省时用 randf。按权重不放回抽 count 张。
static func weighted_sample(cards: Array, count: int, rolls: Array = []) -> Array:
	var pool: Array = []
	for c in cards:
		pool.append(c)
	var out: Array = []
	var n := mini(count, pool.size())
	for i in n:
		var idx := _pick_index(pool, rolls, i)
		out.append(pool[idx])
		pool.remove_at(idx)
	return out

static func move_gain(current_speed: float, card: Dictionary) -> float:
	var full := float(card.get("value", 0.0))
	var cap := float(card.get("softCap", 270.0))
	var keep := float(card.get("softCapKeep", 0.4))
	if current_speed >= cap:
		return full * keep
	return full

static func _ensure_state(player: Dictionary) -> void:
	if not player.has("upgrade_grants") or not (player.upgrade_grants is Array):
		player.upgrade_grants = []
	if not player.has("base_attack_interval"):
		player.base_attack_interval = float(player.get("attack_interval", 0.45))

static func _apply_base(player: Dictionary, card: Dictionary) -> void:
	var effect := str(card.get("effect", ""))
	var value := float(card.get("value", 0.0))
	var grant := {
		"id": str(card.get("id", "")),
		"stat": str(card.get("stat", "")),
		"effect": effect,
		"original": value,
		"applied": value,
		"amplified": false,
	}
	if effect == "moveSpeedAdd":
		var gain := move_gain(float(player.move_speed), card)
		grant.original = gain
		grant.applied = gain
		player.move_speed = float(player.move_speed) + gain
	elif effect == "attackDamageAdd":
		player.attack_damage = float(player.attack_damage) + value
	elif effect == "maxHpAdd":
		player.max_hp = float(player.max_hp) + value
		player.hp = minf(float(player.max_hp), float(player.hp) + value)
	elif effect == "attackIntervalMul":
		# value 为负：-0.12 表示当前间隔乘 0.88。存缩短比例的正数，专精只乘这个比例。
		var shorten := -value if value < 0.0 else value
		grant.original = shorten
		grant.applied = shorten
		player.upgrade_grants.append(grant)
		_replay_attack_interval(player)
		return
	else:
		push_warning("未知强化: %s" % effect)
		return
	player.upgrade_grants.append(grant)

static func _apply_spec(player: Dictionary, card: Dictionary) -> void:
	var stat := str(card.get("stat", ""))
	var scale := 1.0 + float(card.get("value", 0.0))
	var touched_interval := false
	for i in player.upgrade_grants.size():
		var g: Dictionary = player.upgrade_grants[i]
		if bool(g.get("amplified", false)):
			continue
		if str(g.get("stat", "")) != stat:
			continue
		if str(g.get("effect", "")) == "specialize":
			continue
		var new_mag := float(g.original) * scale
		var delta := new_mag - float(g.applied)
		g.applied = new_mag
		g.amplified = true
		player.upgrade_grants[i] = g
		var effect := str(g.effect)
		if effect == "attackDamageAdd":
			player.attack_damage = float(player.attack_damage) + delta
		elif effect == "maxHpAdd":
			player.max_hp = float(player.max_hp) + delta
			player.hp = minf(float(player.max_hp), float(player.hp) + delta)
		elif effect == "moveSpeedAdd":
			player.move_speed = float(player.move_speed) + delta
		elif effect == "attackIntervalMul":
			touched_interval = true
	if touched_interval or stat == "attackSpeed":
		_replay_attack_interval(player)

static func _replay_attack_interval(player: Dictionary) -> void:
	var interval := float(player.base_attack_interval)
	for g in player.upgrade_grants:
		if str(g.get("effect", "")) != "attackIntervalMul":
			continue
		interval = maxf(MIN_ATTACK_INTERVAL, interval * (1.0 - float(g.applied)))
	player.attack_interval = interval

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
