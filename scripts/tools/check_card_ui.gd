extends SceneTree
## Run with: godot --headless --path . --script res://scripts/tools/check_card_ui.gd

var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _run() -> void:
	if change_scene_to_file("res://scenes/main.tscn") != OK:
		quit(1)
		return
	await scene_changed
	var game := current_scene
	var db := root.get_node("ConfigDB")
	# 不启动音频播放，测试退出时无需等待音效结束。
	root.get_node("Sfx")._streams.clear()
	game.reward_debug = 0
	game.start_run()
	game.state = game.State.UPGRADE
	game.floor_index = 5
	var cards: Array = db.upgrades
	var paths := {}
	for card in cards:
		var path := str(card.get("icon", ""))
		_check(not paths.has(path), "重复卡图：" + path)
		paths[path] = true
		_check(ResourceLoader.exists(path) and load(path) is Texture2D, "缺少卡图：" + path)
	for count in [3, 5]:
		for start in range(0, cards.size(), count):
			game.current_choices = []
			for i in count:
				game.current_choices.append(cards[(start + i) % cards.size()])
			game._present_upgrade()
			for frame in 5:
				await process_frame
			_check(game.choice_buttons.size() == count, "卡牌按钮数量异常")
			for i in game.choice_buttons.size():
				var btn: Button = game.choice_buttons[i]
				var card: Dictionary = game.current_choices[i]
				var face := btn.get_child(0)
				_check(face.art == load(card.icon), "卡面与配置不符：" + str(card.id))
				var desc := face.find_children("*", "RichTextLabel", true, false)[0] as RichTextLabel
				_check(btn.get_global_rect().encloses(desc.get_global_rect()), "描述超出卡面：" + str(card.id))
				_check(desc.get_content_height() <= desc.size.y + 1, "描述未完整显示：" + str(card.id))
				if str(card.id) == "charge" or str(card.id) == "flow":
					var icons := btn.find_children("*", "TextureRect", true, false)
					_check(icons.size() >= (2 if str(card.id) == "charge" else 1), "效果卡缺少属性图标：" + str(card.id))

	game.current_choices = [game._upgrade_by_id("atk_boost"), game._upgrade_by_id("hp_spec"), game._upgrade_by_id("cycle")]
	game._present_upgrade()
	game.choice_buttons[0].pressed.emit()
	_check(game.pending_pick == 0 and game.player.slots.is_empty(), "选中时不应直接结算")
	game.choice_buttons[0].pressed.emit()
	_check(game.pending_pick == -1, "再次点击应取消")
	game.choice_buttons[1].pressed.emit()
	_check(game._spec_target_count(game._selected_spec_card()) == 0, "空槽不应有专精目标")
	game.player.cores = 5
	game.choice_buttons[1].get_parent().get_child(1).pressed.emit()
	_check(game.pending_pick == -1 and game.current_choices[1].id != "hp_spec", "刷新应替换选中的卡")
	_check(game.player.cores == 5 - int(db.settings.rerollCost), "刷新费用异常")
	game.choice_buttons[0].pressed.emit()
	game.confirm_next_floor()
	_check(game.floor_index == 6 and game.player.slots.size() == 1, "确认下一层未结算")
	game.state = game.State.UPGRADE
	game._show_upgrade()
	_check(game._spec_target_count(game._upgrade_by_id("atk_spec")) == 1, "专精未找到对应槽位")
	game.discard_slot_at(0)
	_check(game.player.slots.is_empty() and game.player.cores == 5 - int(db.settings.rerollCost) - int(db.settings.discardCost), "丢弃异常")
	game.confirm_next_floor()
	_check(game.floor_index == 7 and game.player.slots.is_empty(), "不选卡应跳过")
	game.reward_debug = 1
	game.start_run()
	game._toggle_challenge(true)
	game._toggle_challenge(false)
	game.confirm_challenge()
	game._on_floor_cleared()
	game.reward_debug = 0
	for round_index in [1, 2]:
		_check(game.reward_pick_index == round_index and game.choice_buttons.size() == 5, "奖励轮次或卡数异常")
		game.confirm_next_floor()
	_check(game.floor_index == 1 and game.state == game.State.PLAYING, "连续领奖后未进入下一层")
	game.reward_debug = 0
	game.start_run()
	game.apply_upgrade(game._upgrade_by_id("bounce"))
	game.player.cores = 4
	game.state = game.State.UPGRADE
	game.current_choices = [game._upgrade_by_id("pierce"), game._upgrade_by_id("blast"), game._upgrade_by_id("charge")]
	game.pending_pick = -1
	game._present_upgrade()
	for frame in 4:
		await process_frame
	_check(game.choice_buttons[0].disabled and game.choice_buttons[1].disabled, "互斥卡应变灰且不可选")
	_check(not game.choice_buttons[2].disabled, "不冲突的卡仍可选")
	var pierce_col: Control = game.choice_buttons[0].get_parent()
	var warn := pierce_col.get_child(0) as Label
	_check(warn != null and warn.text.find("子弹弹射") >= 0, "互斥提示应写出实际冲突卡名")
	game.choice_buttons[0].get_parent().get_child(2).pressed.emit()
	_check(game.player.cores == 4 - int(db.settings.rerollCost), "变灰卡刷新仍扣核心")
	_check(game.choice_buttons.size() == 3, "变灰时刷新后仍是三张候选")
	game.discard_slot_at(0)
	for frame in 3:
		await process_frame
	_check(not game.choice_buttons[0].disabled, "丢弃冲突卡后应立即恢复")
	game.pending_pick = -1
	game.current_choices = [game._upgrade_by_id("charge"), game._upgrade_by_id("flow"), game._upgrade_by_id("cycle")]
	game._present_upgrade()
	game.choice_buttons[0].pressed.emit()
	_check(game.pick_root.find_child("SettingsScreen", true, false) == null, "选卡界面不应误开设置")
	game.bind_skill("charge", "shift")
	_check(str(game.skill_binds.charge) == "shift", "待确认的横冲直撞可以先绑定")
	game.choice_buttons[0].pressed.emit()
	_check(str(game.skill_binds.charge) == "auto", "取消待确认后未持有的绑定应清掉")
	for frame in 5:
		await process_frame
	if failures == 0:
		print("CARD UI CHECK OK: ", cards.size(), " cards")
	quit(0 if failures == 0 else 1)
