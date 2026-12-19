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
	game.reward_debug = 1
	game.start_run()
	await process_frame
	await process_frame
	await _shot(OUT + "/v030_challenge_landscape.png")

	game.challenge_time = true
	game.challenge_nodamage = true
	game._present_challenge()
	await process_frame
	await _shot(OUT + "/v030_challenge_both.png")

	_set_window(Vector2i(420, 760))
	await process_frame
	await process_frame
	await create_timer(0.25).timeout
	game._present_challenge()
	await process_frame
	await _shot(OUT + "/v030_challenge_portrait.png")

	_set_window(Vector2i(960, 600))
	await process_frame
	await process_frame
	game.confirm_challenge()
	game.banner.time = 2.0
	game.banner.max_time = 2.4
	await process_frame
	await process_frame
	await _shot(OUT + "/v030_banner_hud.png")

	game.enemies.clear()
	game.spawn_queue.clear()
	game.spawn_markers.clear()
	game.floor_time = 12.0
	game._on_floor_cleared()
	await process_frame
	await process_frame
	await _shot(OUT + "/v030_five_pick_landscape.png")

	_set_window(Vector2i(420, 760))
	await process_frame
	await process_frame
	await create_timer(0.2).timeout
	game._present_upgrade()
	await process_frame
	await _shot(OUT + "/v030_five_pick_portrait.png")

	print("OK shots")
	quit(0)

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
