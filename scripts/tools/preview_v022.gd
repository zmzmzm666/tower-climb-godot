extends SceneTree

const OUT := "/opt/cursor/artifacts"

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	call_deferred("_run")

func _run() -> void:
	_set_window(Vector2i(960, 600))
	var err := change_scene_to_file("res://scenes/main.tscn")
	if err != OK:
		push_error(str(err))
		quit(1)
		return
	await process_frame
	await process_frame
	await create_timer(0.35).timeout
	var game: Node = null
	for c in root.get_children():
		if c.has_method("debug_open_sample_upgrade"):
			game = c
			break
	if game == null:
		push_error("no game")
		quit(1)
		return
	game.preview_god = true
	await _shot(OUT + "/v022_home.png")

	game.start_run()
	game.apply_upgrade(game._upgrade_by_id("atk_boost"))
	game.apply_upgrade(game._upgrade_by_id("atk_boost"))
	game.player.cores = 4
	await _open_pick(game, 5, [
		game._upgrade_by_id("multishot"),
		game._upgrade_by_id("atk_boost"),
		game._upgrade_by_id("charge"),
	])
	await _shot(OUT + "/v022_pick_landscape.png")

	_set_window(Vector2i(420, 760))
	await process_frame
	await process_frame
	await create_timer(0.25).timeout
	game._present_upgrade()
	await process_frame
	await process_frame
	await _shot(OUT + "/v022_pick_portrait.png")

	_set_window(Vector2i(960, 600))
	await process_frame
	await process_frame
	await _open_pick(game, 5, [
		game._upgrade_by_id("atk_spec"),
		game._upgrade_by_id("hp_spec"),
		game._upgrade_by_id("cycle"),
	])
	game.choose_upgrade(0)
	await process_frame
	await _shot(OUT + "/v022_spec_plus.png")
	_set_window(Vector2i(420, 760))
	await process_frame
	await process_frame
	await create_timer(0.2).timeout
	game._present_upgrade()
	await process_frame
	await _shot(OUT + "/v022_spec_plus_portrait.png")
	_set_window(Vector2i(960, 600))
	await process_frame
	await process_frame
	game.choose_upgrade(0)
	game.choose_upgrade(1)
	await process_frame
	await _shot(OUT + "/v022_spec_none.png")

	_set_window(Vector2i(960, 600))
	await process_frame
	await process_frame
	game.start_floor(0)
	game.enemies.clear()
	game.spawn_queue.clear()
	game.spawn_markers.clear()
	game.apply_upgrade(game._upgrade_by_id("blast"))
	game._spawn_enemy("grunt", game.player.pos + Vector2(80, 0))
	game._spawn_enemy("grunt", game.player.pos + Vector2(110, 28))
	var hit: Dictionary = game.enemies[0]
	var bullet := {
		"pos": hit.pos,
		"vel": Vector2.ZERO,
		"damage": 12.0,
		"split_basis": 12.0,
		"life": 2.0,
		"team": "player",
		"hit_ids": {},
		"bounces_left": 0,
		"max_bounces": 0,
		"armed": false,
		"pierce": false,
		"splits_left": 0,
		"has_split": false,
		"retain": 0.7,
		"falloff": 0.3,
	}
	game._hit_enemy_with_bullet(bullet, hit, 0.12, [])
	for fx in game.effects:
		if str(fx.get("type", "")) == "ring":
			fx.time = 0.45
			fx.max_time = 0.45
	game.state = 7
	await process_frame
	await _shot(OUT + "/v022_blast_ring.png")

	game.effects.clear()
	game.apply_upgrade(game._upgrade_by_id("charge"))
	game.apply_upgrade(game._upgrade_by_id("flow"))
	game._arm_floor_charge()
	game._arm_floor_flow()
	game.player.flow_t = 1.6
	game.player.flow_dur = 2.0
	game.player.flow_cd = 11.0
	game.player.charge_t = 0.0
	game.player.charge_cd = 6.0
	game.state = 7
	await process_frame
	await _shot(OUT + "/v022_flow_bars.png")

	game.effects.clear()
	game.apply_upgrade(game._upgrade_by_id("fate"))
	game.player.hp = 0.0
	game.player.temp_hp = 0.0
	game.player.fate_buff_t = 0.0
	game.player.fate_freeze = 2.4
	game.player.flow_t = 0.0
	game.state = 7
	await process_frame
	await process_frame
	await _shot(OUT + "/v022_fate_freeze.png")
	game.player.fate_freeze = 0.0
	game.player.hp = 10.0
	game.player.temp_hp = 200.0
	game.player.fate_buff_t = 3.0
	await process_frame
	await _shot(OUT + "/v022_fate_hp.png")

	print("OK shots")
	quit(0)

func _open_pick(game: Node, floor_i: int, choices: Array) -> void:
	game.floor_index = floor_i
	game.state = 4
	game.upgrade_boss_mul = 1.5
	game.pending_pick = -1
	game.rest_bought = false
	game.upgrade_notice = ""
	game.current_choices = choices
	game._present_upgrade()
	await process_frame
	await process_frame

func _set_window(size: Vector2i) -> void:
	root.size = size
	DisplayServer.window_set_size(size)

func _shot(path: String) -> void:
	await process_frame
	RenderingServer.force_draw(true)
	await process_frame
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(path)
	print("wrote ", path, " ", img.get_width(), "x", img.get_height())
