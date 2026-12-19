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
	for frame in 5:
		await process_frame
	if failures == 0:
		print("CARD UI CHECK OK: ", cards.size(), " cards")
	quit(0 if failures == 0 else 1)
