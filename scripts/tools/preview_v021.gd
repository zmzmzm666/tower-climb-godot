extends SceneTree

const OUT := "/tmp/v021-preview"

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	call_deferred("_run")

func _run() -> void:
	DisplayServer.window_set_size(Vector2i(960, 600))
	var err := change_scene_to_file("res://scenes/main.tscn")
	if err != OK:
		push_error(str(err))
		quit(1)
		return
	await process_frame
	await process_frame
	await create_timer(0.4).timeout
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
	game.start_run()
	game.apply_upgrade(game._upgrade_by_id("multishot"))
	game.player.cores = 3
	game.floor_index = 5
	game.state = 4
	game.upgrade_boss_mul = 1.5
	game.pending_pick = -1
	game.rest_bought = false
	game.upgrade_notice = ""
	game.current_choices = [
		game._upgrade_by_id("multishot"),
		game._upgrade_by_id("atk_boost"),
		game._upgrade_by_id("hp_boost"),
	]
	game._present_upgrade()
	await process_frame
	await process_frame
	game.choose_upgrade(0)
	await create_timer(0.3).timeout
	await _shot(OUT + "/01_pick_selected.png")
	root.size = Vector2i(420, 760)
	DisplayServer.window_set_size(Vector2i(420, 760))
	await process_frame
	await process_frame
	await create_timer(0.3).timeout
	game._present_upgrade()
	await process_frame
	await process_frame
	await _shot(OUT + "/02_pick_portrait.png")
	root.size = Vector2i(960, 600)
	DisplayServer.window_set_size(Vector2i(960, 600))
	await process_frame
	await process_frame
	game.start_floor(0)
	game.apply_upgrade(game._upgrade_by_id("charge"))
	game._arm_floor_charge()
	game.player.charge_cd = game._charge_stat("cooldown", 12.0) * 0.4
	await process_frame
	await process_frame
	await _shot(OUT + "/03_charge_bar.png")
	game._open_pause()
	await process_frame
	await process_frame
	await _shot(OUT + "/04_pause.png")
	print("OK shots")
	quit(0)

func _shot(path: String) -> void:
	await process_frame
	RenderingServer.force_draw(true)
	await process_frame
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(path)
	print("wrote ", path, " ", img.get_width(), "x", img.get_height())
