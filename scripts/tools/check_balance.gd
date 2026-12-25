extends RefCounted
## 核对 V0.2.0 关卡、卡牌、槽位、专精和子弹伤害下限。
## godot --headless --path . -- --check-balance

const Rules = preload("res://scripts/core/upgrade_rules.gd")
const FloorRulesLib = preload("res://scripts/core/floor_rules.gd")
const RewardRulesLib = preload("res://scripts/core/reward_rules.gd")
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
		{"grunt": 8, "runner": 0, "tank": 0, "ranged": 0, "boss": 0, "boss_ranged": 0, "is_boss": false, "spawn": 0.8, "hp": 1.0, "dmg": 1.1},
		{"grunt": 8, "runner": 5, "tank": 0, "ranged": 0, "boss": 0, "boss_ranged": 0, "is_boss": false, "spawn": 0.7, "hp": 1.0, "dmg": 1.1},
		{"grunt": 6, "runner": 0, "tank": 0, "ranged": 0, "boss": 1, "boss_ranged": 0, "is_boss": true, "spawn": 1.2, "hp": 1.0, "dmg": 1.0},
		{"grunt": 9, "runner": 5, "tank": 3, "ranged": 0, "boss": 0, "boss_ranged": 0, "is_boss": false, "spawn": 0.65, "hp": 1.25, "dmg": 1.15},
		{"grunt": 11, "runner": 6, "tank": 4, "ranged": 0, "boss": 0, "boss_ranged": 0, "is_boss": false, "spawn": 0.55, "hp": 1.5, "dmg": 1.3},
		{"grunt": 8, "runner": 5, "tank": 3, "ranged": 0, "boss": 1, "boss_ranged": 0, "is_boss": true, "spawn": 1.0, "hp": 1.5, "dmg": 1.3},
		{"grunt": 12, "runner": 7, "tank": 4, "ranged": 3, "boss": 0, "boss_ranged": 0, "is_boss": false, "spawn": 0.48, "hp": 1.6, "dmg": 1.35},
		{"grunt": 13, "runner": 8, "tank": 4, "ranged": 4, "boss": 0, "boss_ranged": 0, "is_boss": false, "spawn": 0.46, "hp": 1.7, "dmg": 1.4},
		{"grunt": 8, "runner": 4, "tank": 2, "ranged": 3, "boss": 0, "boss_ranged": 1, "is_boss": true, "spawn": 1.0, "hp": 1.7, "dmg": 1.4},
		{"grunt": 13, "runner": 8, "tank": 5, "ranged": 4, "boss": 0, "boss_ranged": 0, "is_boss": false, "spawn": 0.44, "hp": 1.85, "dmg": 1.45},
		{"grunt": 14, "runner": 9, "tank": 5, "ranged": 5, "boss": 0, "boss_ranged": 0, "is_boss": false, "spawn": 0.42, "hp": 2.0, "dmg": 1.5},
		{"grunt": 9, "runner": 5, "tank": 3, "ranged": 4, "boss": 1, "boss_ranged": 1, "is_boss": true, "spawn": 1.0, "hp": 2.0, "dmg": 1.5},
		{"grunt": 15, "runner": 9, "tank": 6, "ranged": 5, "boss": 0, "boss_ranged": 0, "is_boss": false, "spawn": 0.4, "hp": 2.15, "dmg": 1.55},
		{"grunt": 16, "runner": 10, "tank": 6, "ranged": 6, "boss": 0, "boss_ranged": 0, "is_boss": false, "spawn": 0.38, "hp": 2.3, "dmg": 1.6},
		{"grunt": 10, "runner": 6, "tank": 4, "ranged": 5, "boss": 1, "boss_ranged": 1, "is_boss": true, "spawn": 1.0, "hp": 2.3, "dmg": 1.6},
	]
	_expect(ConfigDB.floors.size() == 15, "楼层数量应为 15")
	for i in expected_floors.size():
		var f: Dictionary = ConfigDB.floors[i]
		var exp: Dictionary = expected_floors[i]
		_expect(_near(float(f.spawnInterval), float(exp.spawn)), "第 %d 层刷怪间隔" % (i + 1))
		_expect(_near(float(f.hpMultiplier), float(exp.hp)), "第 %d 层生命倍率" % (i + 1))
		_expect(_near(float(f.damageMultiplier), float(exp.dmg)), "第 %d 层伤害倍率" % (i + 1))
		_expect(bool(f.get("isBoss", false)) == bool(exp.is_boss), "第 %d 层 Boss 标记" % (i + 1))
		for kind in ["grunt", "runner", "tank", "ranged", "boss", "boss_ranged"]:
			_expect(_spawn_count(f, kind) == int(exp[kind]), "第 %d 层 %s" % [i + 1, kind])

	var p: Dictionary = ConfigDB.player
	_expect(_near(float(p.maxHp), 100.0) and _near(float(p.attackDamage), 12.0), "角色生命和攻击")
	_expect(_near(float(p.attackInterval), 0.45) and _near(float(p.moveSpeed), 230.0), "角色攻速和移速")
	_expect(_near(float(p.attackRange), 300.0) and _near(float(p.invincibleTime), 0.6), "角色射程和无敌")
	_expect(_near(float(ConfigDB.settings.arenaWidth), 1344.0) and _near(float(ConfigDB.settings.arenaHeight), 960.0), "地图扩大")
	_expect(int(ConfigDB.settings.slotCount) == 10, "十个卡槽")
	_expect(_near(float(ConfigDB.settings.bulletDamageFloor), 0.2), "子弹伤害下限 20%")
	_expect(_near(float(ConfigDB.settings.bossEffectWeightMul), 1.5), "Boss 关效果卡权重 1.5")

	var grunt: Dictionary = ConfigDB.enemies.grunt
	var runner: Dictionary = ConfigDB.enemies.runner
	var tank: Dictionary = ConfigDB.enemies.tank
	var ranged: Dictionary = ConfigDB.enemies.ranged
	_expect(_near(float(grunt.hp), 40.0) and _near(float(grunt.moveSpeed), 85.0) and _near(float(grunt.contactDamage), 20.0), "普通怪")
	_expect(_near(float(runner.hp), 28.0) and _near(float(runner.moveSpeed), 180.0) and _near(float(runner.contactDamage), 12.0), "快速怪")
	_expect(_near(float(tank.hp), 90.0) and _near(float(tank.moveSpeed), 55.0) and _near(float(tank.contactDamage), 32.0), "重甲怪")
	_expect(_near(float(ranged.hp), 25.0) and _near(float(ranged.moveSpeed), 100.0) and _near(float(ranged.contactDamage), 10.0), "远程怪生命和接触")
	_expect(_near(float(ranged.aggroRange), 310.0) and _near(float(ranged.projectileDamage), 22.0) and _near(float(ranged.projectileSpeed), 300.0) and _near(float(ranged.attackInterval), 1.0), "远程怪射击")
	var boss: Dictionary = ConfigDB.boss
	_expect(_near(float(boss.hp), 420.0) and _near(float(boss.moveSpeed), 60.0) and _near(float(boss.contactDamage), 36.0), "塔守卫")
	_expect(_near(float(boss.slam.damage), 50.0) and _near(float(boss.slam.cooldown), 3.5) and _near(float(boss.slam.telegraphTime), 0.7) and _near(float(boss.slam.radius), 150.0), "塔守卫震击")
	var rb: Dictionary = ConfigDB.boss_ranged
	_expect(_near(float(rb.hp), 420.0) and _near(float(rb.moveSpeed), 70.0) and _near(float(rb.contactDamage), 20.0), "远程守卫基础")
	_expect(_near(float(rb.aggroRange), 320.0) and _near(float(rb.projectileDamage), 28.0) and _near(float(rb.projectileSpeed), 320.0) and _near(float(rb.attackInterval), 1.4), "远程守卫射击")
	_expect(str(rb.name) == "魔眼", "远程首领改名为魔眼")
	_expect(_near(float(rb.slam.damage), 45.0) and _near(float(rb.slam.cooldown), 4.5) and _near(float(rb.slam.telegraphTime), 0.9) and _near(float(rb.slam.radius), 130.0), "魔眼震击")
	_expect(str(rb.slam.aim) == "player", "远程震击落在玩家位置")

	var want_ids: Array = ["atk_boost", "aspd_boost", "hp_boost", "move_boost", "atk_spec", "aspd_spec", "hp_spec", "split", "bounce", "multishot", "pierce", "charge", "blast", "cycle", "flow", "fate"]
	var got_ids: Array = []
	for u in ConfigDB.upgrades:
		got_ids.append(str(u.id))
	_expect(got_ids == want_ids, "卡表应为 16 张，实际 %s" % str(got_ids))
	var by_id := {}
	for u in ConfigDB.upgrades:
		by_id[str(u.id)] = u
	_expect(int(by_id.atk_boost.weight) == 20 and _near(float(by_id.atk_boost.value), 4.0), "输出强化权重 20")
	_expect(int(by_id.aspd_boost.weight) == 20 and _near(float(by_id.aspd_boost.value), -0.12), "攻速强化权重 20")
	_expect(int(by_id.hp_boost.weight) == 20 and _near(float(by_id.hp_boost.value), 20.0), "血量强化权重 20")
	_expect(int(by_id.move_boost.weight) == 15 and _near(float(by_id.move_boost.value), 15.0) and int(by_id.move_boost.maxStacks) == 4, "移速强化每张 +15，最多 4 张")
	_expect(not by_id.move_boost.has("softCap"), "移速不再有软上限")
	for spec_id in ["atk_spec", "aspd_spec", "hp_spec"]:
		_expect(int(by_id[spec_id].weight) == 4 and _near(float(by_id[spec_id].value), 0.8), "%s 权重 4" % spec_id)
	for effect_id in ["split", "bounce", "multishot", "pierce", "charge"]:
		_expect(int(by_id[effect_id].weight) == 3 and str(by_id[effect_id].cardType) == "effect", "%s 是权重 3 的效果卡" % effect_id)
	_expect(int(by_id.split.maxStacks) == 2 and int(by_id.bounce.maxStacks) == 2 and int(by_id.multishot.maxStacks) == 3 and int(by_id.pierce.maxStacks) == 1 and int(by_id.charge.maxStacks) == 3, "效果卡持有上限")
	_expect(_near(float(by_id.charge.turnRate), 90.0) and _near(float(by_id.charge.duration[0]), 3.0) and _near(float(by_id.charge.cooldown[0]), 12.0), "冲撞第一级时间和冷却")
	_expect(_near(float(by_id.charge.cooldown[1]), 10.0) and _near(float(by_id.charge.cooldown[2]), 8.0), "冲撞后两级冷却")
	_expect(_near(float(by_id.charge.endRadius[0]), 250.0) and _near(float(by_id.charge.endRadius[2]), 370.0), "冲撞弹开半径")
	_expect(_near(float(by_id.charge.speedSub), 100.0) and _near(float(by_id.charge.minSpeed), 100.0) and _near(float(by_id.charge.hitDamageRatio), 0.6), "冲撞击杀失败时的伤害和初速度")
	_expect(_near(float(by_id.charge.knockDistance), 150.0), "冲撞结束把敌人推开 150")
	_expect(int(by_id.blast.weight) == 3 and int(by_id.blast.maxStacks) == 1 and _near(float(by_id.blast.radius), 100.0) and _near(float(by_id.blast.ratio), 0.35), "子弹爆破")
	_expect(int(by_id.cycle.weight) == 3 and int(by_id.cycle.maxStacks) == 3 and _near(float(by_id.cycle.ratios[2]), 0.45), "循环三级缩短 45%")
	_expect(int(by_id.flow.weight) == 3 and _near(float(by_id.flow.cooldown), 20.0) and _near(float(by_id.flow.slow), 0.2) and _near(float(by_id.flow.baseDuration), 1.5) and _near(float(by_id.flow.perMove), 0.5), "心流时刻")
	_expect(_near(float(by_id.flow.damageMul), 1.3) and _near(float(by_id.flow.intervalDiv), 1.5), "心流时刻伤害和攻击间隔")
	_expect(_near(float(ConfigDB.settings.rewardChance), 0.2) and _near(float(ConfigDB.settings.rewardPityChance), 0.5) and int(ConfigDB.settings.rewardPityMisses) == 4, "奖励关概率和保底")
	_expect(_near(float(ConfigDB.settings.rewardTimeLimit), 30.0) and int(ConfigDB.settings.rewardCores) == 3 and int(ConfigDB.settings.rewardPickCount) == 5, "奖励关时限、核心和五选一")
	_expect(_near(float(ConfigDB.settings.monsterFloatRatio), 0.35) and _near(float(ConfigDB.settings.monsterCountTolerance), 0.12) and _near(float(ConfigDB.settings.monsterHpTolerance), 0.08), "怪物随机浮动和容差")
	_expect(int(by_id.fate.weight) == 3 and int(by_id.fate.coreNeed) == 10 and _near(float(by_id.fate.freeze), 3.0) and _near(float(by_id.fate.reviveHp), 10.0) and _near(float(by_id.fate.tempHp), 200.0), "逆转大局")
	_expect(_near(float(by_id.fate.damageBonus), 0.3) and _near(float(by_id.fate.speedBonus), 0.25) and _near(float(by_id.fate.knockRadius), 350.0) and _near(float(by_id.fate.knockDistance), 150.0), "逆转大局的增益和击退")
	_expect(bool(ConfigDB.deck.get("hideCustomDeck", false)), "局外自选卡隐藏")
	_expect(ConfigDB.deck.baseUpgradeIds == want_ids, "牌池包含这 16 张")
	var font: Font = load("res://assets/fonts/NotoSansSC-Game.otf")
	for ch in ["裂", "弹", "绝", "穿", "冲", "逆", "刷", "弃", "槽", "远", "活", "循", "爆", "破", "吧", "炸", "波", "慢", "濒", "耗", "奖", "励", "挑", "战", "限", "伤"]:
		_expect(font.has_char(ch.unicode_at(0)), "字体缺字 %s" % ch)

func _check_rules() -> void:
	var atk := _card("atk_boost")
	var aspd := _card("aspd_boost")
	var hp := _card("hp_boost")
	var move := _card("move_boost")
	var atk_spec := _card("atk_spec")
	var aspd_spec := _card("aspd_spec")
	var split := _card("split")
	var bounce := _card("bounce")
	var pierce := _card("pierce")
	var amp := 1.8
	var one := _fresh()
	Rules.apply(one, atk_spec)
	_expect(_near(float(one.attack_damage), 12.0), "没有输出卡时专精不改基础攻击")
	Rules.apply(one, atk)
	_expect(_near(float(one.attack_damage), 16.0) and one.slots.size() == 1 and int(one.slots[0].spec_times) == 0, "专精之后的新输出卡仍是 +4")
	Rules.apply(one, atk_spec)
	_expect(_near(float(one.slots[0].applied), 4.0 * amp) and int(one.slots[0].spec_times) == 1, "第一次专精把这张卡乘 1.8")
	Rules.apply(one, atk_spec)
	_expect(_near(float(one.slots[0].applied), 4.0 * amp * amp) and int(one.slots[0].spec_times) == 2, "第二次专精再乘 1.8")
	var locked := float(one.attack_damage)
	Rules.apply(one, atk_spec)
	_expect(_near(float(one.attack_damage), locked) and int(one.slots[0].spec_times) == 2, "第三次专精不再强化已经两次的卡")

	var two := _fresh()
	Rules.apply(two, atk)
	Rules.apply(two, atk)
	Rules.apply(two, atk_spec)
	_expect(_near(float(two.attack_damage), 12.0 + 4.0 * amp * 2.0), "两张输出卡都会被这一次专精强化")
	_expect(two.slots.size() == 2, "两张属性卡占两个槽")
	Rules.apply(two, split)
	_expect(two.slots.size() == 3 and int(two.slots[2].stacks) == 1, "效果卡第一次占一个槽")
	Rules.apply(two, split)
	_expect(two.slots.size() == 3 and int(two.slots[2].stacks) == 2, "再次选择效果卡只加层")
	_expect(Rules.slot_label(two.slots[2]) == "子弹分裂+", "两层效果卡显示一个加号")
	_expect(Rules.at_hold_limit(two, split), "分裂到达持有上限")
	_expect(Rules.can_take(two, split, 10) == "capped", "满层效果卡不能再拿")

	var speed := _fresh()
	Rules.apply(speed, aspd)
	Rules.apply(speed, aspd_spec)
	Rules.apply(speed, aspd_spec)
	var twice := 0.12 * amp * amp
	_expect(_near(float(speed.attack_interval), 0.45 * (1.0 - twice)), "攻速专精两次后按放大比例重算")
	Rules.apply(speed, aspd)
	_expect(_near(float(speed.slots[1].applied), 0.12), "后拿到的攻速卡不吃已经结算的专精")

	var life := _fresh()
	Rules.apply(life, hp)
	life.hp = 50.0
	Rules.apply(life, _card("hp_spec"))
	_expect(_near(float(life.max_hp), 100.0 + 20.0 * amp), "血量专精放大已有卡")
	_expect(_near(float(life.hp), 50.0 + 20.0 * (amp - 1.0)), "血量专精把多出来的生命补上")

	var mv := _fresh()
	Rules.apply(mv, move)
	Rules.apply(mv, move)
	Rules.apply(mv, move)
	Rules.apply(mv, move)
	_expect(_near(float(mv.move_speed), 290.0) and mv.slots.size() == 4, "四张移速强化各加 15，各占一槽")
	_expect(Rules.at_hold_limit(mv, move) and Rules.can_take(mv, move, 10) == "capped", "第四张之后不再提供移速强化")

	var full := _fresh()
	for _i in 10:
		Rules.apply(full, atk)
	_expect(full.slots.size() == 10, "十张属性卡占满十个槽")
	_expect(Rules.can_take(full, atk, 10) == "full", "槽满时新属性卡不能直接拿")
	_expect(Rules.can_take(full, atk_spec, 10) == "", "槽满时专精仍可以拿")
	_expect(Rules.can_take(full, split, 10) == "full", "槽满时新效果卡需要空槽")
	_expect(full.slots.size() == 10, "只询问能不能拿，不会占槽")
	var before_discard := float(full.attack_damage)
	Rules.discard_slot(full, 0)
	_expect(full.slots.size() == 9, "丢弃清空整个槽")
	_expect(float(full.attack_damage) < before_discard, "丢弃属性卡会收回加成")

	var clash := _fresh()
	Rules.apply(clash, bounce)
	_expect(Rules.can_take(clash, pierce, 10) == "exclusive", "弹射和穿射互斥")
	_expect(Rules.can_take(clash, _card("blast"), 10) == "exclusive", "弹射和爆破互斥")
	Rules.discard_slot(clash, 0)
	_expect(Rules.can_take(clash, pierce, 10) == "", "移除互斥卡后可以选另一张")
	Rules.apply(clash, _card("pierce"))
	_expect(Rules.can_take(clash, _card("blast"), 10) == "exclusive", "穿射和爆破互斥")

	var weights := Rules.adjusted_cards(ConfigDB.upgrades, _fresh(), 1.0)
	_expect(_near(float(weights[0].weight), 20.0), "普通关输出权重不变")
	var boss_w := Rules.adjusted_cards(ConfigDB.upgrades, _fresh(), 1.5)
	_expect(_near(float(boss_w[7].weight), 4.5) and _near(float(boss_w[0].weight), 20.0), "Boss 关只放大效果卡权重")
	var capped_player := _fresh()
	Rules.apply(capped_player, split)
	Rules.apply(capped_player, split)
	var hidden := Rules.adjusted_cards(ConfigDB.upgrades, capped_player, 1.0)
	_expect(_near(float(hidden[7].weight), 0.0), "到达上限的卡权重为 0")

	_expect(_near(Rules.shot_damage(12.0, 1, 0.2), 12.0), "单发是满额伤害")
	_expect(_near(Rules.shot_damage(12.0, 4, 0.2), 8.4), "四发时每发 70%")
	_expect(_near(Rules.split_child_damage(12.0, 12.0, 0.2), 6.0), "第一次分裂是 50%")
	_expect(_near(Rules.split_child_damage(6.0, 12.0, 0.2), 3.0), "第二次分裂是再乘 50%，也就是原来的 25%")
	_expect(_near(Rules.bounce_damage(12.0, 0.7, 12.0, 0.2), 8.4), "弹射保留 70%")
	_expect(_near(Rules.pierce_next(12.0, 0.3, 12.0, 0.2), 8.4), "穿射每多一个敌人降低 30%")
	_expect(_near(Rules.floor_damage(1.0, 12.0, 0.2), 2.4), "伤害低于攻击力 20% 时拉回下限")
	_expect(_near(Rules.charge_start_speed(230.0, 100.0, 100.0), 130.0), "冲撞初速度是移速减 100")
	_expect(_near(Rules.charge_start_speed(150.0, 100.0, 100.0), 100.0), "冲撞初速度最低 100")
	_check_v030_rules()

	var rolls: Array = Rules.weighted_sample(ConfigDB.upgrades, 1, [0.0])
	_expect(str(rolls[0].id) == "atk_boost", "权重抽样 roll=0 抽到输出强化")
	var second: Array = Rules.weighted_sample(ConfigDB.upgrades, 1, [20.0 / 97.0])
	_expect(str(second[0].id) == "aspd_boost", "权重边界抽到攻速强化")

func _check_v030_rules() -> void:
	var miss := RewardRulesLib.roll_floor(false, 0, false, ConfigDB.settings, 0.19)
	_expect(bool(miss.appeared) and int(miss.misses) == 0, "20% 内出现奖励关")
	var no := RewardRulesLib.roll_floor(false, 0, false, ConfigDB.settings, 0.2)
	_expect(not bool(no.appeared) and int(no.misses) == 1, "20% 外不出现")
	var after_four := RewardRulesLib.roll_floor(false, 4, true, ConfigDB.settings, 0.49)
	_expect(bool(after_four.appeared) and _near(float(after_four.chance), 0.5), "连续 4 关未出现后概率 50%")
	var boss_skip := RewardRulesLib.roll_floor(true, 4, true, ConfigDB.settings, 0.0)
	_expect(not bool(boss_skip.appeared) and bool(boss_skip.pity_pending), "保底遇到 Boss 层顺延")
	_expect(RewardRulesLib.reward_count(true, false, true, true) == 1, "只选一个且成功给一份")
	_expect(RewardRulesLib.reward_count(true, true, true, true) == 2, "两个都成功给两份")
	_expect(RewardRulesLib.reward_count(true, true, true, false) == 0, "两个都选时有一个失败就不给")
	_expect(RewardRulesLib.reward_count(false, false, true, true) == 0, "两个都不选没有挑战奖励")
	_expect(RewardRulesLib.extra_cores(1, ConfigDB.settings) == 3 and RewardRulesLib.extra_cores(2, ConfigDB.settings) == 6, "挑战核心 3 或 6")

	var five: Array = Rules.reward_sample(ConfigDB.upgrades, 3, 2, [0.0, 0.0, 0.0, 0.0, 0.0])
	_expect(five.size() == 5, "奖励五选一有 5 张")
	_expect(str(five[3].cardType) == "effect" and str(five[4].cardType) == "effect", "第 4、第 5 张只出效果卡")

	var expected_combos: Array = [20, 73, 9, 166, 313, 160, 177, 279, 65, 441, 761, 135, 825, 1225, 285]
	var saw_other := false
	var floor1_tank := false
	var floor3_tank := false
	for floor_i in ConfigDB.floors.size():
		var floor: Dictionary = ConfigDB.floors[floor_i]
		var combos: Array = FloorRulesLib.valid_combos(floor, ConfigDB.enemies, ConfigDB.settings)
		print("FLOOR_COMBOS %d %d" % [floor_i + 1, combos.size()])
		_expect(combos.size() == int(expected_combos[floor_i]), "第 %d 层组合数应为 %d，实际 %d" % [floor_i + 1, int(expected_combos[floor_i]), combos.size()])
		var base: Dictionary = FloorRulesLib.baseline_counts(floor)
		for combo in combos:
			var counts: Dictionary = combo
			counts["boss"] = int(base.boss)
			counts["boss_ranged"] = int(base.boss_ranged)
			_expect(FloorRulesLib.within_tolerance(floor, counts, ConfigDB.enemies, ConfigDB.settings), "第 %d 层组合落在容差内" % (floor_i + 1))
			if floor_i == 0 and (int(counts.runner) > 0 or int(counts.tank) > 0 or int(counts.ranged) > 0):
				saw_other = true
			if int(counts.tank) > 0:
				if floor_i == 0:
					floor1_tank = true
				elif floor_i == 2:
					floor3_tank = true
		var rolled: Array = FloorRulesLib.roll_spawns(floor, ConfigDB.enemies, ConfigDB.settings, 0)
		var rolled_counts := {"grunt": 0, "runner": 0, "tank": 0, "ranged": 0, "boss": 0, "boss_ranged": 0}
		for s in rolled:
			rolled_counts[str(s.type)] = int(s.count)
		_expect(int(rolled_counts.boss) == int(base.boss) and int(rolled_counts.boss_ranged) == int(base.boss_ranged), "第 %d 层 Boss 数量不变" % (floor_i + 1))
	_expect(saw_other, "第 1 层可以出现其他小怪")
	_expect(floor1_tank, "第 1 层可以出现重甲怪")
	_expect(floor3_tank, "第 3 层可以出现重甲怪")

func _check_game(game) -> void:
	game.reward_debug = 0
	game.start_run()
	if game.state == GameScript.State.CHALLENGE:
		game.confirm_challenge()
	_expect(_near(game.arena_size.x, 1344.0) and _near(game.arena_size.y, 960.0), "运行时地图尺寸")
	var lim: Rect2 = game._player_move_limits()
	_expect(_near(lim.position.x, 48.0 + float(game.player.radius)), "角色停在墙内侧")
	_expect(_near(lim.end.x, 1344.0 - 48.0 - float(game.player.radius)), "右侧边界对齐墙")
	_expect(_near(lim.position.y, 48.0 + float(game.player.radius)), "上侧边界对齐墙")
	game.player.pos = Vector2(-100, -100)
	var clamped: Vector2 = game._clamp_center(game.player.pos, float(game.player.radius))
	_expect(_near(clamped.x, lim.position.x) and _near(clamped.y, lim.position.y), "夹紧后不会进入墙里")

	game.floor_index = 6
	game._spawn_enemy("ranged", Vector2(400, 400))
	var ranged: Dictionary = game.enemies[game.enemies.size() - 1]
	_expect(_near(float(ranged.hp), 25.0 * 1.6), "第 7 层远程怪吃生命倍率")
	_expect(_near(float(ranged.projectile_damage), 22.0 * 1.35), "第 7 层远程子弹吃伤害倍率")
	_expect(str(ranged.ai) == "ranged", "远程怪会停下射击")
	game.floor_index = 8
	game._spawn_enemy("boss_ranged", Vector2(500, 500))
	var rb: Dictionary = game.enemies[game.enemies.size() - 1]
	_expect(bool(rb.is_boss) and str(rb.slam_cfg.aim) == "player", "第 9 层刷出远程守卫")
	_expect(_near(float(rb.hp), 420.0 * 1.7), "远程守卫吃该层生命倍率")
	_expect(_near(float(rb.slam.timer), 4.5), "魔眼出现后先读完一次完整冷却")
	game.floor_index = 2
	game._spawn_enemy("boss", Vector2(520, 520))
	var melee_boss: Dictionary = game.enemies[game.enemies.size() - 1]
	_expect(_near(float(melee_boss.slam.timer), 1.75), "塔守卫开场仍是半段冷却")

	game.projectiles = [{"pos": Vector2(10, 400), "vel": Vector2(-200, 0), "radius": 5, "damage": 12, "life": 2.0, "team": "player", "hit_ids": {}, "bounces_left": 0, "max_bounces": 0, "armed": false, "pierce": false, "splits_left": 0, "has_split": false, "retain": 0.7, "falloff": 0.3, "split_basis": 12.0}]
	game._update_projectiles(0.05)
	_expect(game.projectiles.is_empty(), "撞到墙内侧的子弹消失")

	var deck_ids: Array = []
	for u in game.run_deck:
		deck_ids.append(str(u.id))
	_expect(deck_ids.has("blast") and deck_ids.has("cycle") and deck_ids.has("flow") and deck_ids.has("fate") and deck_ids.size() == 16, "本局牌池有新效果卡")
	game.apply_upgrade(game._upgrade_by_id("cycle"))
	game.apply_upgrade(game._upgrade_by_id("cycle"))
	game.apply_upgrade(game._upgrade_by_id("cycle"))
	_expect(_near(game._scaled_cd(8.0), 4.4) and _near(game._scaled_cd(20.0), 11.0), "循环按各自冷却缩短，三级是 45%")
	_expect(game._effect_stacks("cycle") == 3 and game.player.slots.size() == 1, "循环升级不额外占槽")
	game.floor_index = 0
	game.state = GameScript.State.PLAYING
	game._on_floor_cleared()
	_expect(game.state == GameScript.State.UPGRADE, "清完第 1 层进入选卡")
	_expect(int(game.player.cores) == 1, "通关一层获得 1 个逆转核心")
	_expect(game.current_choices.size() == 3, "仍然是三张候选")
	game.floor_index = 2
	game.player.boss_kills_floor = 1
	game.state = GameScript.State.PLAYING
	game._on_floor_cleared()
	_expect(int(game.player.cores) == 3, "Boss 层再按击杀数加核心")
	_expect(_near(game.upgrade_boss_mul, 1.5), "Boss 关选卡使用 1.5 倍效果权重")
	game.floor_index = ConfigDB.floors.size() - 1
	game.state = GameScript.State.PLAYING
	game._on_floor_cleared()
	_expect(game.state == GameScript.State.VICTORY, "第 15 层清完直接结算")

	game.player.hp = 100.0
	game.player.charge_t = 1.0
	game.player.charge_dir = 0.0
	game.player.charge_speed = 500.0
	game.player.charge_accel = 0.0
	game.player.pos = Vector2(game.arena_size.x - 48.0 - float(game.player.radius) - 2.0, game.arena_size.y * 0.5)
	game._update_charge(0.05, Vector2.ZERO)
	_expect(absf(wrapf(float(game.player.charge_dir), -PI, PI) - PI) < 0.2 or absf(float(game.player.charge_dir) - PI) < 0.2, "撞墙后冲撞按法线反弹")
	_expect(_near(float(game.player.charge_speed), 500.0), "撞墙后冲撞速度不变")
	game._hurt_player(40.0)
	_expect(_near(float(game.player.hp), 100.0), "冲撞期间不受伤害")
	game.player.charge_t = 0.0
	game.apply_upgrade(game._upgrade_by_id("fate"))
	game.player.cores = 10
	game.player.hp = 0.0
	game.state = GameScript.State.PLAYING
	game._update_playing(0.05)
	_expect(float(game.player.fate_freeze) > 2.0 and int(game.player.cores) == 0, "濒死且核心够时进入逆转并扣 10 核心")
	game._update_playing(3.2)
	_expect(_near(float(game.player.hp), 10.0) and _near(float(game.player.temp_hp), 200.0), "暂停结束后以 10 点生命和 200 临时生命复活")
	_check_v030_game(game)
	_check_v040_game(game)

func _check_v030_game(game) -> void:
	game.reward_debug = 0
	game.start_run()
	if game.state == GameScript.State.CHALLENGE:
		game.confirm_challenge()
	game.apply_upgrade(game._upgrade_by_id("charge"))
	game.player.hp = 100.0
	game.enemies.clear()
	game._spawn_enemy("grunt", game.player.pos + Vector2(40, 0))
	game._spawn_enemy("tank", game.player.pos + Vector2(80, 0))
	var grunt: Dictionary = game.enemies[0]
	var tank: Dictionary = game.enemies[1]
	grunt.hp = 40.0
	tank.hp = 200.0
	var tank_before := float(tank.hp)
	game.player.pos = Vector2(400, 400)
	grunt.pos = game.player.pos + Vector2(30, 0)
	tank.pos = game.player.pos + Vector2(70, 0)
	game._end_charge(game._upgrade_by_id("charge"))
	_expect(float(grunt.hp) <= 0.0, "结束震击在生命更高时击杀")
	_expect(_near(float(tank.hp), tank_before - 60.0), "结束震击在生命不够时造成当前生命 60%")
	_expect(game.player.pos.distance_to(tank.pos) > 70.0, "结束震击仍会推开敌人")

	game.apply_upgrade(game._upgrade_by_id("flow"))
	game.player.flow_t = 1.2
	_expect(_near(game._outgoing_attack(), float(game.player.attack_damage) * 1.3), "心流期间伤害乘 1.3")
	_expect(_near(game._attack_gap(), float(game.player.attack_interval) / 1.5), "心流期间攻击间隔除以 1.5")
	game.player.flow_t = 0.0
	_expect(_near(game._outgoing_attack(), float(game.player.attack_damage)), "心流结束后伤害恢复")
	_expect(_near(game._attack_gap(), float(game.player.attack_interval)), "心流结束后攻击间隔恢复")

	_check_reward_payout(game, true, false, false, false, 1, 5)
	_check_reward_payout(game, true, true, false, false, 2, 5)
	_check_reward_payout(game, true, true, true, false, 0, 3)
	_check_reward_payout(game, false, false, false, false, 0, 3)
	game.reward_debug = 1
	game.start_run()
	game.challenge_nodamage = true
	game.confirm_challenge()
	game.player.temp_hp = 20.0
	game.challenge_hurt = false
	game._hurt_player(5.0)
	_expect(game.challenge_hurt and _near(float(game.player.temp_hp), 15.0), "临时生命损失也算受伤")

	game.reward_debug = 0
	game.start_run()
	if game.state == GameScript.State.CHALLENGE:
		game.confirm_challenge()
	var kinds := {}
	for s in game.floor_spawns:
		kinds[str(s.type)] = int(s.count)
	var counts := {"grunt": int(kinds.get("grunt", 0)), "runner": int(kinds.get("runner", 0)), "tank": int(kinds.get("tank", 0)), "ranged": int(kinds.get("ranged", 0)), "boss": 0, "boss_ranged": 0}
	_expect(FloorRulesLib.within_tolerance(ConfigDB.floors[0], counts, ConfigDB.enemies, ConfigDB.settings), "开局第 1 层构成落在容差内")
	var banner_n := 0
	for c in game._floor_composition(ConfigDB.floors[0]):
		banner_n += 1
		_expect(str(c.text).find("×") >= 0, "开场横幅写出实际数量")
	_expect(banner_n == game.floor_spawns.size(), "开场横幅显示本层实际构成")

func _check_reward_payout(game, pick_time: bool, pick_hp: bool, hurt: bool, timeout: bool, want_rewards: int, want_choices: int) -> void:
	game.reward_debug = 1
	game.start_run()
	_expect(game.state == GameScript.State.CHALLENGE, "强制奖励关会先进入选择")
	game.challenge_time = pick_time
	game.challenge_nodamage = pick_hp
	game.confirm_challenge()
	_expect(game.state == GameScript.State.PLAYING, "确认挑战后进入战斗")
	if hurt:
		game._hurt_player(8.0)
	if timeout:
		game.floor_time = 31.0
		game._update_challenge_timeout()
	game.enemies.clear()
	game.spawn_queue.clear()
	game.spawn_markers.clear()
	var cores_before := int(game.player.cores)
	game.state = GameScript.State.PLAYING
	game._on_floor_cleared()
	var extra := 3 * want_rewards
	_expect(int(game.player.cores) == cores_before + 1 + extra, "挑战核心叠在通关核心上，期望额外 %d" % extra)
	if want_rewards <= 0:
		_expect(game.current_choices.size() == 3, "没有挑战奖励时仍是三选一")
	else:
		_expect(game.current_choices.size() == want_choices, "挑战成功后是五选一")
		_expect(str(game.current_choices[3].cardType) == "effect" and str(game.current_choices[4].cardType) == "effect", "五选一后两张是效果卡")
		if want_rewards == 2:
			game.pending_pick = -1
			game.confirm_next_floor()
			_expect(game.state == GameScript.State.UPGRADE and game.current_choices.size() == 5, "两份奖励会连续两次五选一")
			_expect(int(game.reward_pick_index) == 2, "第二次五选一")

func _check_v040_game(game) -> void:
	game.fire_mode = "auto"
	game.fire_trigger = "hold"
	game.reward_debug = 0
	game.start_run()
	if game.state == GameScript.State.CHALLENGE:
		game.confirm_challenge()
	game.apply_upgrade(game._upgrade_by_id("blast"))
	game.enemies.clear()
	game.projectiles.clear()
	game.effects.clear()
	game.player.pos = Vector2(400, 400)
	game._spawn_enemy("grunt", Vector2(400, 400))
	game._spawn_enemy("grunt", Vector2(470, 400))
	game._spawn_enemy("grunt", Vector2(560, 400))
	var hit: Dictionary = game.enemies[0]
	var near: Dictionary = game.enemies[1]
	var far: Dictionary = game.enemies[2]
	hit.hp = 40.0
	near.hp = 40.0
	far.hp = 40.0
	var near_before := float(near.hp)
	var far_before := float(far.hp)
	var bullet := {"pos": Vector2(400, 400), "damage": 12.0, "from_blast": false}
	game._try_blast(bullet, hit, 12.0)
	_expect(float(near.hp) < near_before, "爆破半径 100 能打到旁边的敌人")
	_expect(_near(float(far.hp), far_before), "爆破打不到半径外的敌人")
	var blast_ring := false
	for fx in game.effects:
		if str(fx.get("type", "")) == "ring" and _near(float(fx.get("radius", 0.0)), 100.0):
			blast_ring = true
	_expect(blast_ring, "爆炸表现半径与实际半径一致")

	game.start_run()
	if game.state == GameScript.State.CHALLENGE:
		game.confirm_challenge()
	game.apply_upgrade(game._upgrade_by_id("bounce"))
	_expect(Rules.exclusive_conflict_id(game.player, game._upgrade_by_id("pierce")) == "bounce", "穿射冲突指向弹射")
	game.state = GameScript.State.UPGRADE
	game.current_choices = [game._upgrade_by_id("pierce"), game._upgrade_by_id("atk_boost"), game._upgrade_by_id("hp_boost")]
	game.pending_pick = -1
	game._present_upgrade()
	_expect(game.choice_buttons[0].disabled, "互斥卡不可选择")
	_expect(not game.choose_upgrade(0), "互斥卡点选无效")
	game.player.cores = 3
	game.discard_slot_at(game.player.slots.size() - 1)
	_expect(not game.choice_buttons[0].disabled, "丢掉冲突卡后恢复可选")
	_expect(game.choose_upgrade(0), "恢复后可以选穿射")

	game.start_run()
	if game.state == GameScript.State.CHALLENGE:
		game.confirm_challenge()
	game.apply_upgrade(game._upgrade_by_id("charge"))
	game.apply_upgrade(game._upgrade_by_id("flow"))
	game.state = GameScript.State.UPGRADE
	game.bind_skill("charge", "shift")
	game.bind_skill("flow", "shift")
	_expect(str(game.skill_binds.charge) == "auto" and str(game.skill_binds.flow) == "shift", "同一按键只能绑一张，原卡改回自动")
	game.bind_skill("charge", "space")
	_expect(str(game.skill_binds.charge) == "space" and str(game.skill_binds.flow) == "shift", "可以分别绑定空格和 Shift")
	game.player.charge_cd = 0.0
	game.player.flow_cd = 0.0
	game.state = GameScript.State.PLAYING
	game._try_bound_skills(KEY_SPACE)
	_expect(float(game.player.charge_t) > 0.0, "绑定空格后按键释放横冲直撞")
	game.player.charge_t = 0.0
	game.player.flow_cd = 4.0
	game._try_bound_skills(KEY_SHIFT)
	_expect(float(game.player.flow_t) <= 0.0, "冷却未完成时按键不释放心流")
	game.player.cores = 2
	game.state = GameScript.State.UPGRADE
	var flow_slot := -1
	for i in game.player.slots.size():
		if str(game.player.slots[i].id) == "flow":
			flow_slot = i
	game.discard_slot_at(flow_slot)
	_expect(str(game.skill_binds.flow) == "auto", "丢弃后解除绑定")
	game.start_run()
	_expect(str(game.skill_binds.charge) == "auto" and str(game.skill_binds.flow) == "auto", "新开一局重置绑定")

	game.fire_mode = "manual"
	game.autoplay = false
	game.debug_aim_angle = PI * 0.5
	game.debug_force_fire = true
	game.projectiles.clear()
	game.enemies.clear()
	game.player.attack_timer = 0.0
	game.state = GameScript.State.PLAYING
	game._try_player_attack()
	_expect(game.projectiles.size() == 1, "手动开火会射出子弹")
	var shot: Dictionary = game.projectiles[0]
	var vel: Vector2 = shot.vel
	_expect(absf(vel.angle() - PI * 0.5) < 0.05, "手动开火子弹朝瞄准方向直线飞行")
	game.debug_force_fire = false
	game.fire_mode = "auto"
	game.debug_aim_angle = null

	game.apply_upgrade(game._upgrade_by_id("atk_boost"))
	game.apply_upgrade(game._upgrade_by_id("hp_boost"))
	game.player.cores = 2
	game.state = GameScript.State.UPGRADE
	game.discard_slot_at(0)
	var held: Array = game._held_settlement_cards()
	var held_ids: Array = []
	for card in held:
		held_ids.append(str(card.id))
	_expect(held_ids.has("hp_boost") and not held_ids.has("atk_boost"), "结算只保留仍持有的卡")
	game.state = GameScript.State.GAMEOVER
	game._show_end(false)
	held = game._held_settlement_cards()
	held_ids.clear()
	for card in held:
		held_ids.append(str(card.id))
	_expect(held_ids.has("hp_boost") and not held_ids.has("atk_boost"), "失败结算也不显示已丢弃的卡")
	game.state = GameScript.State.VICTORY
	game._show_end(true)
	held = game._held_settlement_cards()
	held_ids.clear()
	for card in held:
		held_ids.append(str(card.id))
	_expect(held_ids.has("hp_boost") and not held_ids.has("atk_boost"), "通关结算也不显示已丢弃的卡")

func _fresh() -> Dictionary:
	return {
		"max_hp": 100.0,
		"hp": 100.0,
		"move_speed": 230.0,
		"attack_damage": 12.0,
		"attack_interval": 0.45,
		"base_attack_interval": 0.45,
		"slots": [],
		"spec_max_times": 2,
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
	return is_equal_approx(a, b) or absf(a - b) < 0.001

func _expect(ok: bool, message: String) -> void:
	if ok:
		return
	failures += 1
	print("FAIL ", message)
