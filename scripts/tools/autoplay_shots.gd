extends SceneTree
## 无头/有显示环境下自动开一局并截图。用法：
## godot --path . --script res://scripts/tools/autoplay_shots.gd
## 或：godot --path . --headless --script res://scripts/tools/autoplay_shots.gd

const OUT_DIR := "/workspace/tower-climb-godot-preview"

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	call_deferred("_run")

func _run() -> void:
	var err := change_scene_to_file("res://scenes/main.tscn")
	if err != OK:
		push_error("change_scene failed: %s" % err)
		quit(1)
		return
	await process_frame
	await process_frame
	var root := root
	var game: Node = root.get_child(0)
	# wait for ConfigDB + game ready
	await create_timer(0.5).timeout
	if game.has_method("start_run"):
		game.autoplay = true
		game.start_run()
	await create_timer(0.8).timeout
	await _shot(game, "01_playing.png")
	# run until upgrade / boss / end, with timeout
	var deadline := Time.get_ticks_msec() + 90000
	var got_upgrade := false
	var got_boss := false
	var got_end := false
	while Time.get_ticks_msec() < deadline:
		await create_timer(0.25).timeout
		if not is_instance_valid(game):
			break
		var st: Dictionary = game.get_debug_state()
		var s := str(st.get("state", ""))
		if s == "UPGRADE" and not got_upgrade:
			got_upgrade = true
			await _shot(game, "02_upgrade.png")
			game.choose_upgrade(0)
		if int(st.get("floor", 0)) == 3 and s == "PLAYING" and not got_boss:
			# wait a bit for boss to spawn / telegraph
			await create_timer(1.2).timeout
			got_boss = true
			await _shot(game, "03_boss.png")
		if s == "VICTORY" or s == "GAMEOVER":
			got_end = true
			await _shot(game, "04_end.png")
			break
	if not got_end:
		await _shot(game, "04_timeout.png")
	print("autoplay_shots done upgrade=%s boss=%s end=%s" % [got_upgrade, got_boss, got_end])
	quit(0)

func _shot(game: Node, name: String) -> void:
	await process_frame
	await process_frame
	RenderingServer.force_draw(true)
	await process_frame
	var img: Image = root.get_viewport().get_texture().get_image()
	var path := OUT_DIR.path_join(name)
	img.save_png(path)
	print("wrote ", path)
