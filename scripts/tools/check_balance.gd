extends RefCounted
## 核对建议关卡、7 张强化、专精结算和权重。
## godot --headless --path . -- --check-balance

const Rules = preload("res://scripts/core/upgrade_rules.gd")
const GameScript = preload("res://scripts/game_world.gd")

var failures: int = 0

func run(game) -> int:
	ConfigDB.reload()
	_check_config()
	_check_rules()
	_check_game(game)
	if failures > 0:
		print("BALANCE CHECK FAILED count=%d" % failures)
		return 1
	print("BALANCE CHECK OK")
	return 0

func _check_config() -> void:
	var expected_floors: Array = [
		{"grunt": 8, "runner": 0, "tank": 0, "boss": false, "spawn": 0.8, "hp": 1.0, "dmg": 1.1},
		{"grunt": 8, "runner": 5, "tank": 0, "boss": false, "spawn": 0.7, "hp": 1.0, "dmg": 1.1},
		{"grunt": 6, "runner": 0, "tank": 0, "boss": true, "spawn": 1.2, "hp": 1.0, "dmg": 1.0},
		{"grunt": 9, "runner": 5, "tank": 3, "boss": false, "spawn": 0.65, "hp": 1.25, "dmg": 1.15},
		{"grunt": 11, "runner": 6, "tank": 4, "boss": false, "spawn": 0.55, "hp": 1.5, "dmg": 1.3},
		{"grunt": 12, "runner": 7, "tank": 4, "boss": false, "spawn": 0.5, "hp": 1.5, "dmg": 1.3},
	]
	_expect(ConfigDB.floors.size() == expected_floors.size(), "楼层数量应为 6")
	for i in expected_floors.size():
		var f: Dictionary = ConfigDB.floors[i]
		var exp: Dictionary = expected_floors[i]
		_expect(_near(float(f.spawnInterval), float(exp.spawn)), "第 %d 层刷怪间隔" % (i + 1))
		_expect(_near(float(f.hpMultiplier), float(exp.hp)), "第 %d 层生命倍率" % (i + 1))
		_expect(_near(float(f.damageMultiplier), float(exp.dmg)), "第 %d 层伤害倍率" % (i + 1))
		_expect(bool(f.get("isBoss", false)) == bool(exp.boss), "第 %d 层 Boss 标记" % (i + 1))
		_expect(_spawn_count(f, "grunt") == int(exp.grunt), "第 %d 层普通怪" % (i + 1))
		_expect(_spawn_count(f, "runner") == int(exp.runner), "第 %d 层快速怪" % (i + 1))
		_expect(_spawn_count(f, "tank") == int(exp.tank), "第 %d 层重甲怪" % (i + 1))

	var p: Dictionary = ConfigDB.player
	_expect(_near(float(p.maxHp), 100.0) and _near(float(p.attackDamage), 12.0), "角色生命和攻击沿用原型")
	_expect(_near(float(p.attackInterval), 0.45) and _near(float(p.moveSpeed), 230.0), "角色攻速和移速沿用原型")
	_expect(_near(float(p.attackRange), 300.0) and _near(float(p.invincibleTime), 0.6), "角色射程和无敌沿用原型")

	var grunt: Dictionary = ConfigDB.enemies.grunt
	var runner: Dictionary = ConfigDB.enemies.runner
	var tank: Dictionary = ConfigDB.enemies.tank
	_expect(_near(float(grunt.hp), 40.0) and _near(float(grunt.moveSpeed), 85.0) and _near(float(grunt.contactDamage), 20.0) and _near(float(grunt.contactInterval), 0.8), "普通怪基础值")
	_expect(_near(float(runner.hp), 28.0) and _near(float(runner.moveSpeed), 180.0) and _near(float(runner.contactDamage), 12.0) and _near(float(runner.contactInterval), 0.7), "快速怪基础值")
	_expect(_near(float(tank.hp), 90.0) and _near(float(tank.moveSpeed), 55.0) and _near(float(tank.contactDamage), 32.0) and _near(float(tank.contactInterval), 1.0), "重甲怪基础值")
	var boss: Dictionary = ConfigDB.boss
	_expect(_near(float(boss.hp), 420.0) and _near(float(boss.moveSpeed), 60.0) and _near(float(boss.contactDamage), 36.0) and _near(float(boss.contactInterval), 1.0), "塔守卫基础值")
	_expect(_near(float(boss.slam.damage), 50.0) and _near(float(boss.slam.cooldown), 3.5) and _near(float(boss.slam.telegraphTime), 0.7), "塔守卫震击")

	var want_ids: Array = ["atk_boost", "aspd_boost", "hp_boost", "move_boost", "atk_spec", "aspd_spec", "hp_spec"]
	var got_ids: Array = []
	for u in ConfigDB.upgrades:
		got_ids.append(str(u.id))
	_expect(got_ids == want_ids, "强化表应为这 7 张，实际 %s" % str(got_ids))
	var banned_ids: Array = ["atk_up", "atk_pct", "atk_speed", "range_up", "speed_up", "hp_up", "heal", "atk_up_small", "hp_up_small", "atk_speed_small"]
	for old_id in banned_ids:
		_expect(not got_ids.has(old_id), "旧卡 %s 不应还在强化表" % old_id)
	var by_id := {}
	for u in ConfigDB.upgrades:
		by_id[str(u.id)] = u
		var name := str(u.name)
		for old_name in ["锋利", "连射", "强健", "休整", "蓄力", "鹰眼", "轻身", "磨刃", "坚韧", "快手"]:
			_expect(name != old_name, "旧卡名 %s 不应作为局内选项" % old_name)
	_expect(_near(float(by_id.atk_boost.value), 4.0) and int(by_id.atk_boost.weight) == 10, "输出强化 +4 权重 10")
	_expect(_near(float(by_id.aspd_boost.value), -0.12) and int(by_id.aspd_boost.weight) == 10, "攻速强化 -0.12 权重 10")
	_expect(str(by_id.aspd_boost.desc) == "攻击间隔缩短 12%", "攻速卡面应写攻击间隔缩短 12%")
	_expect(_near(float(by_id.hp_boost.value), 20.0) and int(by_id.hp_boost.weight) == 10, "血量强化 +20 权重 10")
	_expect(_near(float(by_id.move_boost.value), 15.0) and int(by_id.move_boost.weight) == 5, "移速强化 +15 权重 5")
	_expect(_near(float(by_id.move_boost.softCap), 270.0) and _near(float(by_id.move_boost.softCapKeep), 0.3), "移速软上限 270 / 0.3")
	for spec_id in ["atk_spec", "aspd_spec", "hp_spec"]:
		_expect(_near(float(by_id[spec_id].value), 0.8) and int(by_id[spec_id].weight) == 3, "%s 增幅 80%% 权重 3" % spec_id)
	_expect(ConfigDB.deck.baseUpgradeIds == want_ids, "本局固定牌应为这 7 张")
	_expect(ConfigDB.deck.optionalPoolIds.is_empty() and int(ConfigDB.deck.optionalSlotCount) == 0, "可选池应为空，避免旧卡混入")
	var font: Font = load("res://assets/fonts/NotoSansSC-Game.otf")
	for ch in ["输", "出", "专", "精", "软"]:
		_expect(font.has_char(ch.unicode_at(0)), "字体缺字 %s" % ch)

func _check_rules() -> void:
	var atk: Dictionary = _card("atk_boost")
	var aspd: Dictionary = _card("aspd_boost")
	var hp: Dictionary = _card("hp_boost")
	var move: Dictionary = _card("move_boost")
	var atk_spec: Dictionary = _card("atk_spec")
	var aspd_spec: Dictionary = _card("aspd_spec")
	var hp_spec: Dictionary = _card("hp_spec")
	var amp := 1.0 + float(atk_spec.value)
	var atk_add := float(atk.value)
	var hp_add := float(hp.value)
	var shorten := -float(aspd.value)
	var boosted := shorten * amp

	var none := _fresh()
	var none_before := float(none.attack_damage)
	Rules.apply(none, atk_spec)
	_expect(_near(float(none.attack_damage), none_before), "没有输出基础卡时，专精不放大基础攻击")
	_expect(_near(float(none.attack_interval), 0.45), "攻速专精之外的结算不动基础间隔")

	var one := _fresh()
	Rules.apply(one, atk)
	_expect(_near(float(one.attack_damage), 12.0 + atk_add), "1 张输出强化是原幅度")
	Rules.apply(one, atk_spec)
	_expect(_near(float(one.attack_damage), 12.0 + atk_add * amp), "1 张输出基础卡后专精 = 原幅度 × 1.8")
	_expect(bool(one.upgrade_grants[0].amplified), "被专精结算过的卡要标成已放大")
	var after_one := float(one.attack_damage)
	Rules.apply(one, atk)
	_expect(_near(float(one.attack_damage), after_one + atk_add), "专精之后新拿到的输出强化仍是 +4")
	_expect(not bool(one.upgrade_grants[1].amplified), "新卡保持未放大")
	Rules.apply(one, atk_spec)
	_expect(_near(float(one.attack_damage), after_one + atk_add * amp), "第二次输出专精只放大专精之后那张原幅度卡")
	_expect(_near(float(one.upgrade_grants[0].applied), atk_add * amp), "已经被放大的卡不再乘一次 1.8")

	var two := _fresh()
	Rules.apply(two, atk)
	Rules.apply(two, atk)
	Rules.apply(two, atk_spec)
	_expect(_near(float(two.attack_damage), 12.0 + atk_add * 2.0 * amp), "2 张输出基础卡后专精 = 两张都 × 1.8")
	var preview_before := float(two.attack_damage)
	var preview := str(Rules.preview_text(two, atk))
	_expect(_near(float(two.attack_damage), preview_before), "预览不能改实际属性")
	_expect(preview.contains("→"), "预览应给出变化，实际「%s」" % preview)

	var speed := _fresh()
	Rules.apply(speed, aspd)
	_expect(_near(float(speed.attack_interval), 0.45 * (1.0 - shorten)), "1 张攻速是当前间隔 × 0.88")
	speed.attack_interval = 0.01
	Rules.apply(speed, aspd_spec)
	var one_resettle := 0.45 * (1.0 - boosted)
	_expect(_near(float(speed.attack_interval), one_resettle), "1 张攻速专精按放大后的比例从基础间隔重算")
	_expect(_near(float(speed.upgrade_grants[0].applied), boosted), "攻速缩短比例变成 12% × 1.8")

	var speed2 := _fresh()
	Rules.apply(speed2, aspd)
	Rules.apply(speed2, aspd)
	Rules.apply(speed2, aspd_spec)
	var two_resettle := 0.45 * (1.0 - boosted) * (1.0 - boosted)
	var shortened := 0.45 - 0.45 * (1.0 - shorten) * (1.0 - shorten)
	var wrong_seconds := 0.45 - shortened * amp
	_expect(_near(float(speed2.attack_interval), two_resettle), "2 张攻速专精 = 两张都按 21.6% 重算")
	_expect(absf(float(speed2.attack_interval) - wrong_seconds) > 0.005, "不能把已缩短秒数再乘 1.8")
	print("CHECK aspd two-card resettle=%.6f wrong_seconds=%.6f" % [float(speed2.attack_interval), wrong_seconds])
	var after_speed := float(speed2.attack_interval)
	Rules.apply(speed2, aspd)
	_expect(_near(float(speed2.attack_interval), after_speed * (1.0 - shorten)), "专精之后新攻速卡仍按 12% 乘当前间隔")
	_expect(_near(float(speed2.upgrade_grants[2].applied), shorten), "新攻速卡的缩短比例仍是 12%")
	Rules.apply(speed2, aspd_spec)
	var second_spec := 0.45 * (1.0 - boosted) * (1.0 - boosted) * (1.0 - boosted)
	_expect(_near(float(speed2.attack_interval), second_spec), "第二次攻速专精只重算尚未放大的那一张")
	_expect(_near(float(speed2.upgrade_grants[0].applied), boosted), "第一张攻速卡不会因为第二次专精再乘 1.8")

	var life := _fresh()
	Rules.apply(life, hp)
	life.hp = 50.0
	Rules.apply(life, hp_spec)
	_expect(_near(float(life.max_hp), 100.0 + hp_add * amp), "1 张血量基础卡后专精 = 原幅度 × 1.8")
	_expect(_near(float(life.hp), 50.0 + hp_add * (amp - 1.0)), "血量专精把多出来的生命也回复上")
	var life2 := _fresh()
	Rules.apply(life2, hp)
	Rules.apply(life2, hp)
	Rules.apply(life2, hp_spec)
	_expect(_near(float(life2.max_hp), 100.0 + hp_add * 2.0 * amp) and _near(float(life2.hp), float(life2.max_hp)), "2 张血量基础卡后专精，满血时补到新上限")
	Rules.apply(life2, hp)
	_expect(_near(float(life2.max_hp), 100.0 + hp_add * 2.0 * amp + hp_add), "专精之后新血量卡仍是 +20")

	var mv := _fresh()
	Rules.apply(mv, move)
	Rules.apply(mv, move)
	Rules.apply(mv, move)
	_expect(_near(float(mv.move_speed), 275.0), "低于 270 的移速强化给完整 +15，260 时仍给满")
	Rules.apply(mv, move)
	_expect(_near(float(mv.move_speed), 279.5), "达到 270 后新拿到的移速强化只保留 30%")
	mv.move_speed = 270.0
	Rules.apply(mv, move)
	_expect(_near(float(mv.move_speed), 274.5), "刚好 270 也只保留 30%")

	var capped := _fresh()
	for _i in 30:
		Rules.apply(capped, aspd)
	_expect(_near(float(capped.attack_interval), Rules.MIN_ATTACK_INTERVAL), "连续缩短仍停在 0.08 秒")
	var aggressive := 0.45
	for _j in 5:
		aggressive = maxf(Rules.MIN_ATTACK_INTERVAL, aggressive * (1.0 - boosted))
	_expect(aggressive > Rules.MIN_ATTACK_INTERVAL + 0.01, "一局里最多 5 次选择，放大后的攻速也碰不到 0.08")
	print("CHECK min-interval floor=%.2f five_boosted=%.4f no_conflict" % [Rules.MIN_ATTACK_INTERVAL, aggressive])

	var rolls_first: Array = Rules.weighted_sample(ConfigDB.upgrades, 1, [0.0])
	_expect(str(rolls_first[0].id) == "atk_boost", "权重抽样 roll=0 应抽到第一张权重卡")
	var rolls_second: Array = Rules.weighted_sample(ConfigDB.upgrades, 1, [10.0 / 44.0])
	_expect(str(rolls_second[0].id) == "aspd_boost", "权重落在第二张的边界上应抽到攻速强化")
	var three: Array = Rules.weighted_sample(ConfigDB.upgrades, 3, [0.0, 0.0, 0.0])
	var three_ids: Array = []
	for c in three:
		three_ids.append(str(c.id))
	_expect(three_ids.size() == 3 and three_ids[0] != three_ids[1] and three_ids[0] != three_ids[2] and three_ids[1] != three_ids[2], "一次三选一不放回")

func _check_game(game) -> void:
	game.saved_optional_ids = ["atk_up", "heal", "atk_speed", "speed_up"]
	game.run_deck = game._build_run_deck()
	var ids: Array = []
	for u in game.run_deck:
		ids.append(str(u.id))
	_expect(ids == ["atk_boost", "aspd_boost", "hp_boost", "move_boost", "atk_spec", "aspd_spec", "hp_spec"], "旧存档 id 不能混进本局牌组，实际 %s" % str(ids))

	var floor1_before: int = game.enemies.size()
	game.floor_index = 0
	game._spawn_enemy("grunt", Vector2(80, 80))
	var grunt: Dictionary = game.enemies[game.enemies.size() - 1]
	_expect(game.enemies.size() == floor1_before + 1, "第 1 层能刷出普通怪")
	_expect(_near(float(grunt.hp), 40.0) and _near(float(grunt.contact_damage), 22.0), "第 1 层生命倍率 1、伤害倍率 1.1 要进到怪物身上")
	game.floor_index = 3
	game._spawn_enemy("tank", Vector2(90, 90))
	var tank: Dictionary = game.enemies[game.enemies.size() - 1]
	_expect(_near(float(tank.hp), 112.5) and _near(float(tank.contact_damage), 36.8), "第 4 层生命 1.25、伤害 1.15")
	game.floor_index = 2
	game._spawn_enemy("boss", Vector2(200, 200))
	var boss: Dictionary = game.enemies[game.enemies.size() - 1]
	_expect(_near(float(boss.hp), 420.0) and _near(float(boss.contact_damage), 36.0), "第 3 层 Boss 基础值不被这版倍率改掉")

	game.start_run()
	var deck_size: int = game.run_deck.size()
	game.apply_upgrade(_card("atk_boost"))
	game.apply_upgrade(_card("atk_boost"))
	game.apply_upgrade(_card("atk_spec"))
	_expect(_near(float(game.player.attack_damage), 12.0 + 8.0 * 1.8), "游戏内 2 张输出卡后专精")
	game.apply_upgrade(_card("atk_boost"))
	_expect(_near(float(game.player.attack_damage), 12.0 + 8.0 * 1.8 + 4.0), "游戏内专精后的新输出卡仍是 +4")
	game.apply_upgrade(_card("aspd_boost"))
	game.apply_upgrade(_card("aspd_boost"))
	game.apply_upgrade(_card("aspd_spec"))
	var boosted := 0.12 * 1.8
	var resettle := 0.45 * (1.0 - boosted) * (1.0 - boosted)
	var wrong := 0.45 - (0.45 - 0.45 * 0.88 * 0.88) * 1.8
	_expect(_near(float(game.player.attack_interval), resettle), "游戏内攻速专精走重算比例")
	_expect(absf(float(game.player.attack_interval) - wrong) > 0.005, "游戏内攻速专精不是按已缩短秒数 × 1.8")
	_expect(game.run_deck.size() == deck_size, "选牌不会往本局牌组加卡")
	print("CHECK game atk=%.4f interval=%.6f" % [float(game.player.attack_damage), float(game.player.attack_interval)])

	seed(12345)
	var first_counts := {"atk_boost": 0, "hp_spec": 0}
	var include_counts := {"atk_boost": 0, "hp_spec": 0}
	var trials := 4000
	for _n in trials:
		var picked: Array = game.pick_choices()
		_expect(picked.size() == 3, "三选一应给出 3 张")
		var seen := {}
		for c in picked:
			var cid := str(c.id)
			_expect(not seen.has(cid), "同一次三选一不应重复")
			seen[cid] = true
			_expect(ids.has(cid), "三选一只能来自这 7 张")
			if include_counts.has(cid):
				include_counts[cid] = int(include_counts[cid]) + 1
		var first_id := str(picked[0].id)
		if first_counts.has(first_id):
			first_counts[first_id] = int(first_counts[first_id]) + 1
	print("CHECK weights first atk_boost=%d hp_spec=%d include atk_boost=%d hp_spec=%d" % [int(first_counts.atk_boost), int(first_counts.hp_spec), int(include_counts.atk_boost), int(include_counts.hp_spec)])
	_expect(int(first_counts.atk_boost) > 620, "权重 10 的首抽次数应明显高于均分")
	_expect(int(first_counts.hp_spec) < 480, "权重 3 的首抽次数应明显更低")
	_expect(int(first_counts.atk_boost) > int(first_counts.hp_spec) * 1.5, "权重应拉开首抽概率")
	_expect(int(include_counts.atk_boost) > int(include_counts.hp_spec), "权重应影响三张里的出现次数")

	game.floor_index = 0
	game.state = GameScript.State.PLAYING
	game._on_floor_cleared()
	_expect(game.state == GameScript.State.UPGRADE, "清完非最后一层应进入三选一")
	_expect(game.current_choices.size() == 3, "层间三选一仍是 3 张")
	game.floor_index = ConfigDB.floors.size() - 1
	game._on_floor_cleared()
	_expect(game.state == GameScript.State.VICTORY, "清完最后一层不再给三选一")

func _fresh() -> Dictionary:
	return {
		"max_hp": 100.0,
		"hp": 100.0,
		"move_speed": 230.0,
		"attack_damage": 12.0,
		"attack_interval": 0.45,
		"base_attack_interval": 0.45,
		"upgrade_grants": [],
	}

func _card(id: String) -> Dictionary:
	for u in ConfigDB.upgrades:
		if str(u.get("id", "")) == id:
			return u
	_expect(false, "找不到卡 %s" % id)
	return {}

func _spawn_count(floor: Dictionary, kind: String) -> int:
	var n := 0
	for s in floor.spawns:
		if str(s.type) == kind:
			n += int(s.count)
	return n

func _near(a: float, b: float) -> bool:
	return is_equal_approx(a, b)

func _expect(ok: bool, message: String) -> void:
	if ok:
		return
	failures += 1
	print("FAIL ", message)
