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
	_check_fire_mode_defaults(game)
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
			_check_offer_layout(game, "默认构筑")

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
	await _check_layouts_both_sizes(game)
	await _check_manual_pause_click(game)
	for frame in 5:
		await process_frame
	if failures == 0:
		print("CARD UI CHECK OK: ", cards.size(), " cards")
	quit(0 if failures == 0 else 1)

func _play_settings_path() -> String:
	return ProjectSettings.globalize_path("user://play_settings.json")

func _write_play_settings(payload: Dictionary) -> void:
	var f := FileAccess.open("user://play_settings.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(payload, "\t"))
	f.close()

func _clear_play_settings() -> void:
	var path := _play_settings_path()
	if FileAccess.file_exists("user://play_settings.json"):
		DirAccess.remove_absolute(path)

func _check_fire_mode_defaults(game: Node) -> void:
	_clear_play_settings()
	game._load_play_settings()
	_check(game.fire_mode == "manual", "PC 无存档时默认手动开火")
	_check(game._using_manual_fire(), "PC 无存档时应进入手动开火")
	_write_play_settings({"fireMode": "auto", "fireTrigger": "hold"})
	game._load_play_settings()
	_check(game.fire_mode == "manual", "旧档默认自动应迁移为 PC 手动开火")
	_write_play_settings({"fireMode": "manual", "fireTrigger": "toggle"})
	game._load_play_settings()
	_check(game.fire_mode == "manual" and game.fire_trigger == "toggle", "旧档已选手动应保留")
	game.fire_mode = "auto"
	game.fire_trigger = "hold"
	game._save_play_settings()
	game.fire_mode = "manual"
	game._load_play_settings()
	_check(game.fire_mode == "auto", "设置里选定的自动开火应保存并在下次打开生效")
	game.fire_mode = "manual"
	game._save_play_settings()
	game.fire_mode = "auto"
	game._load_play_settings()
	_check(game.fire_mode == "manual", "设置里选定的手动开火应保存并在下次打开生效")
	_clear_play_settings()
	game._load_play_settings()
	game._show_home()
	var summary := str(game._home_controls_summary())
	_check(summary.find("左键开火") >= 0 and summary.find("绑键") >= 0, "PC 主页应显示手动开火和技能绑键说明")

func _resize_window(size: Vector2i) -> void:
	DisplayServer.window_set_size(size)
	root.size = size
	for _i in 6:
		await process_frame

func _check_offer_layout(game: Node, tag: String) -> void:
	_check(game.choice_buttons.size() == game.current_choices.size(), tag + " 卡牌按钮数量异常")
	var heights := {}
	for i in game.choice_buttons.size():
		var btn: Button = game.choice_buttons[i]
		var card: Dictionary = game.current_choices[i]
		var face := btn.get_child(0)
		_check(face.art == load(card.icon), "卡面与配置不符：" + str(card.id))
		var desc := face.find_children("*", "RichTextLabel", true, false)[0] as RichTextLabel
		var inner := btn.get_global_rect().grow(-4.0)
		_check(inner.encloses(desc.get_global_rect()), tag + " 描述超出卡面：" + str(card.id))
		_check(desc.get_content_height() <= desc.size.y + 1, tag + " 描述未完整显示：" + str(card.id))
		var icons := btn.find_children("*", "TextureRect", true, false)
		if str(card.id) == "charge" or str(card.id) == "flow":
			_check(icons.size() >= (2 if str(card.id) == "charge" else 1), "效果卡缺少属性图标：" + str(card.id))
		for icon in icons:
			_check(inner.encloses((icon as Control).get_global_rect()), tag + " 图标超出卡面：" + str(card.id))
		var row_key := btn.get_parent().get_parent().get_instance_id()
		if not heights.has(row_key):
			heights[row_key] = []
		heights[row_key].append(btn.size.y)
	for row in heights.values():
		var first := float(row[0])
		for h in row:
			_check(absf(float(h) - first) <= 1.0, tag + " 同一行卡片高度不一致")

func _check_layouts_both_sizes(game: Node) -> void:
	var effect_ids := ["split", "bounce", "multishot", "pierce", "charge", "blast", "cycle", "flow", "fate"]
	for size in [Vector2i(960, 600), Vector2i(420, 760)]:
		await _resize_window(size)
		game.reward_debug = 0
		game.start_run()
		if game.state == game.State.CHALLENGE:
			game.confirm_challenge()
		game.apply_upgrade(game._upgrade_by_id("charge"))
		game.apply_upgrade(game._upgrade_by_id("flow"))
		game.apply_upgrade(game._upgrade_by_id("cycle"))
		game.apply_upgrade(game._upgrade_by_id("move_boost"))
		game.apply_upgrade(game._upgrade_by_id("move_boost"))
		game.state = game.State.UPGRADE
		game.floor_index = 5
		game.pending_pick = -1
		for count in [3, 5]:
			var start := 0
			while start < effect_ids.size():
				game.current_choices = []
				for i in count:
					game.current_choices.append(game._upgrade_by_id(effect_ids[(start + i) % effect_ids.size()]))
				game._present_upgrade()
				for frame in 6:
					await process_frame
				_check_offer_layout(game, "%dx%d %d选一" % [size.x, size.y, count])
				start += count
		var charge_face: Dictionary = game._card_face(game._upgrade_by_id("charge"), false)
		var charge_plain := str(charge_face.body).replace("[color=#70ffca]", "").replace("[/color]", "")
		_check(charge_plain.find("3.5秒") >= 0 and charge_plain.find("3.50") < 0, "横冲直撞升级后应显示 3.5秒")

func _push_click(pos: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	motion.global_position = pos
	root.push_input(motion)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = pos
	press.global_position = pos
	root.push_input(press)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = pos
	release.global_position = pos
	root.push_input(release)

func _check_manual_pause_click(game: Node) -> void:
	await _resize_window(Vector2i(960, 600))
	game.autoplay = false
	game.fire_mode = "manual"
	game.fire_trigger = "hold"
	game.reward_debug = 0
	game.start_run()
	if game.state == game.State.CHALLENGE:
		game.confirm_challenge()
	game.state = game.State.PLAYING
	game._layout_pause_button()
	for frame in 4:
		await process_frame
	game.projectiles.clear()
	var pause_pos: Vector2 = game.pause_btn.get_global_rect().get_center()
	_push_click(pause_pos)
	for frame in 4:
		await process_frame
	_check(game.state == game.State.PAUSED, "手动模式下点击暂停应生效")
	_check(game.projectiles.is_empty(), "点击暂停不应开火")
	game._close_pause()
	game._layout_pause_button()
	for frame in 4:
		await process_frame
	game.fire_trigger = "toggle"
	game.fire_toggle_on = false
	game.projectiles.clear()
	pause_pos = game.pause_btn.get_global_rect().get_center()
	_push_click(pause_pos)
	for frame in 4:
		await process_frame
	_check(game.state == game.State.PAUSED, "开关开火模式下点击暂停应生效")
	_check(game.projectiles.is_empty() and not game.fire_toggle_on, "开关模式下点击暂停不应开火")
	game._close_pause()
	var mute: Button = game.hud_nodes.mute
	var muted_before: bool = root.get_node("Sfx").muted
	_push_click(mute.get_global_rect().get_center())
	for frame in 3:
		await process_frame
	_check(root.get_node("Sfx").muted != muted_before, "手动模式下点击静音应生效")
	_check(game.projectiles.is_empty(), "点击静音不应开火")
	game.fire_trigger = "hold"
	game.projectiles.clear()
	game.player.attack_timer = 0.0
	var ground := Vector2(root.size.x * 0.5, root.size.y * 0.62)
	var motion := InputEventMouseMotion.new()
	motion.position = ground
	motion.global_position = ground
	root.push_input(motion)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = ground
	press.global_position = ground
	root.push_input(press)
	game.debug_aim_angle = 0.0
	game._try_player_attack()
	_check(game.fire_hold_armed and game.projectiles.size() > 0, "手动按住点空地应能开火")
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = ground
	release.global_position = ground
	root.push_input(release)
	game.projectiles.clear()
	game.fire_trigger = "toggle"
	game.fire_toggle_on = false
	_push_click(ground)
	game.player.attack_timer = 0.0
	game._try_player_attack()
	_check(game.fire_toggle_on and game.projectiles.size() > 0, "手动开关点空地应能开火")
	game.fire_mode = "auto"
	game.fire_toggle_on = false
	game.debug_aim_angle = null

