extends SceneTree
## 截 V0.2.0 选卡、高层、横屏贴墙、竖屏贴墙和浮动摇杆。
## godot --path . --script res://scripts/tools/preview_v020.gd

const OUT := "/tmp/v020-preview"

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	call_deferred("_run")

func _run() -> void:
	DisplayServer.window_set_size(Vector2i(960, 600))
	var err := change_scene_to_file("res://scenes/main.tscn")
	if err != OK:
		push_error("scene %s" % err)
		quit(1)
		return
	await process_frame
	await process_frame
	await create_timer(0.5).timeout
	var game: Node = null
	for c in root.get_children():
		if c.has_method("debug_open_sample_upgrade"):
			game = c
			break
	if game == null:
		push_error("找不到游戏节点")
		quit(1)
		return
	game.preview_god = true
	game.debug_open_sample_upgrade()
	await create_timer(0.6).timeout
	await _shot(OUT + "/01_upgrade_landscape.png")
	game.start_run()
	game.preview_god = true
	game.start_floor(7)
	await create_timer(0.8).timeout
	game._spawn_enemy("ranged", game.player.pos + Vector2(180, -40))
	game._spawn_enemy("runner", game.player.pos + Vector2(-160, 70))
	game.banner = {}
	game.apply_upgrade(game._upgrade_by_id("charge"))
	await process_frame
	await _shot(OUT + "/02_floor8_landscape.png")
	game.debug_pin_player_to_wall()
	await process_frame
	await process_frame
	await _shot(OUT + "/03_wall_landscape.png")
	print("LAND ", game.get_debug_state())
	root.size = Vector2i(420, 760)
	DisplayServer.window_set_size(Vector2i(420, 760))
	await process_frame
	await process_frame
	await create_timer(0.4).timeout
	print("WINDOW ", DisplayServer.window_get_size(), " ROOT ", root.size, " VIEW ", game._view_size(), " PORTRAIT ", game._window_is_portrait())
	game.debug_pin_player_to_wall()
	await process_frame
	await process_frame
	await _shot(OUT + "/04_wall_portrait.png")
	print("PORT ", game.get_debug_state())
	var vp: Vector2 = game._view_size()
	game.debug_begin_joystick(Vector2(vp.x * 0.38, vp.y * 0.58))
	await process_frame
	await process_frame
	await _shot(OUT + "/05_joystick_portrait.png")
	print("JOY ", game.get_debug_state())
	quit(0)

func _shot(path: String) -> void:
	await process_frame
	await process_frame
	RenderingServer.force_draw(true)
	await process_frame
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(path)
	print("wrote ", path, " ", img.get_width(), "x", img.get_height())
