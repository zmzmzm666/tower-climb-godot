extends Node2D
## 俯视角爬塔：玩法对齐 HTML 白模。配置来自 ConfigDB（data/*.json）。

enum State { TITLE, PLAYING, UPGRADE, GAMEOVER, VICTORY }

var state: State = State.TITLE
var arena_size := Vector2(960, 600)

var player: Dictionary = {}
var enemies: Array = []
var projectiles: Array = []
var effects: Array = []
var floor_index: int = 0
var spawn_queue: Array = []
var spawn_timer: float = 0.0
var total_this_floor: int = 0
var picked_upgrades: Array = []
var current_choices: Array = []
var banner: Dictionary = {}
var autoplay: bool = false
var autoplay_timer: float = 0.0
var screenshot_stage: String = ""
var preview_god: bool = false  # 仅截图验证用：-- --autoplay --preview-god，玩家不受伤

var _shots_done: Dictionary = {}
const PREVIEW_DIR := "/workspace/tower-climb-godot-preview"

func _maybe_shot(key: String, delay: float = 0.0) -> void:
	if not autoplay:
		return
	if _shots_done.get(key, false):
		return
	_shots_done[key] = true
	if delay > 0.0:
		await get_tree().create_timer(delay).timeout
	await get_tree().process_frame
	await get_tree().process_frame
	RenderingServer.force_draw(true)
	await get_tree().process_frame
	var img: Image = get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(PREVIEW_DIR)
	var path := "%s/%s.png" % [PREVIEW_DIR, key]
	img.save_png(path)
	print("SHOT ", path)

@onready var hud_floor: Label = %HudFloor
@onready var hud_remain: Label = %HudRemain
@onready var hud_hp: Label = %HudHp
@onready var hud_hp_bar: ProgressBar = %HudHpBar
@onready var hud_buffs: Label = %HudBuffs
@onready var overlay: ColorRect = %Overlay
@onready var panel: VBoxContainer = %Panel
@onready var title_label: Label = %TitleLabel
@onready var body_label: Label = %BodyLabel
@onready var note_label: Label = %NoteLabel
@onready var choices_box: VBoxContainer = %ChoicesBox
@onready var primary_btn: Button = %PrimaryBtn
@onready var floor_tex: Texture2D = preload("res://assets/tiny/tile_0048.png")
@onready var floor_tex_alt: Texture2D = preload("res://assets/tiny/tile_0049.png")
@onready var wall_tex: Texture2D = preload("res://assets/tiny/tile_0057.png")
@onready var wall_tex_alt: Texture2D = preload("res://assets/tiny/tile_0058.png")
const TILE := 48.0  # 16px 像素砖 × 3，整数倍最近邻放大
@onready var bullet_tex: Texture2D = preload("res://assets/fx/bullet.png")
@onready var spark_tex: Texture2D = preload("res://assets/fx/hit_spark.png")

var _tex_cache: Dictionary = {}
var _ui_font: Font = preload("res://assets/fonts/NotoSansSC-Game.otf")

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_build_ui_styles()
	arena_size = Vector2(float(ConfigDB.settings.get("canvasWidth", 960)), float(ConfigDB.settings.get("canvasHeight", 600)))
	# URL / 命令行自动试玩：?autoplay=1 或 -- --autoplay
	for arg in OS.get_cmdline_user_args():
		if arg == "--autoplay" or arg.begins_with("autoplay"):
			autoplay = true
		if arg == "--preview-god":
			preview_god = true
	if OS.has_feature("web"):
		# 网页端可通过 query 开启
		pass
	randomize()
	_show_title()
	if autoplay:
		await get_tree().create_timer(0.4).timeout
		start_run()

func _process(dt: float) -> void:
	dt = min(dt, 0.05)
	if state == State.PLAYING:
		_update_playing(dt)
	_update_effects(dt)
	if autoplay:
		_update_autoplay(dt)
		_autoplay_event_shots()
	queue_redraw()
	_update_hud()

func _unhandled_input(event: InputEvent) -> void:
	if state == State.UPGRADE and event is InputEventKey and event.pressed and not event.echo:
		var k: int = event.keycode
		if k >= KEY_1 and k <= KEY_9:
			choose_upgrade(k - KEY_1)

func _draw() -> void:
	_draw_floor()
	if player.is_empty():
		return
	# attack range
	if state == State.PLAYING or state == State.UPGRADE:
		draw_arc(player.pos, player.attack_range, 0, TAU, 64, Color(0.2, 0.35, 0.55, 0.22), 2.0)
	# boss telegraph
	for e in enemies:
		if e.get("is_boss", false) and e.slam.phase == "telegraph":
			var cfg: Dictionary = ConfigDB.boss.slam
			var prog: float = 1.0 - float(e.slam.timer) / float(cfg.telegraphTime)
			var r: float = float(cfg.radius)
			draw_circle(e.pos, r, Color(1, 0.25, 0.2, 0.18 + 0.22 * prog))
			draw_arc(e.pos, r, 0, TAU, 64, Color(1, 0.2, 0.15, 0.95), 4.0)
			draw_arc(e.pos, r * prog, 0, TAU, 64, Color(1, 0.85, 0.8, 0.8), 2.0)
	# slam rings
	for fx in effects:
		if fx.type == "ring":
			var a: float = 0.55 * fx.time / fx.max_time
			draw_circle(fx.pos, fx.radius, Color(1, 0.45, 0.35, a))
			draw_arc(fx.pos, fx.radius * (1.0 + 0.15 * (1.0 - fx.time / fx.max_time)), 0, TAU, 64, Color(1, 0.9, 0.7, a + 0.3), 5.0)
	# ground markers under units (helps tell units apart at a glance)
	for e in enemies:
		_draw_marker(e.pos, e.radius, _enemy_color(e))
	_draw_marker(player.pos, player.radius, Color(0.25, 0.65, 1.0))
	# enemies
	for e in enemies:
		var tex: Texture2D = _tex(e.sprite)
		var col := Color.WHITE
		if e.flash > 0.0:
			col = Color(2.6, 2.6, 2.6, 1)  # 受击闪白
		var sc: float = e.sprite_scale
		var sz: Vector2 = (tex.get_size() * sc).floor()
		var flip: float = -1.0 if e.pos.x > player.pos.x else 1.0
		var bob: float = 0.0
		if e.get("moving", false):
			bob = -absf(sin(e.anim * 9.0)) * 3.0
		var rect := Rect2(e.pos - sz * 0.5 + Vector2(0, bob - 4.0), sz)
		rect.position = rect.position.floor()
		if flip < 0.0:
			draw_set_transform(Vector2(e.pos.x * 2.0, 0), 0.0, Vector2(-1, 1))
		draw_texture_rect(tex, rect, false, col)
		if flip < 0.0:
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if e.is_boss or e.hp < e.max_hp:
			var w: float = 110.0 if e.is_boss else maxf(e.radius * 2.0, 36.0)
			var y: float = e.pos.y - sz.y * 0.5 - 14.0
			draw_rect(Rect2(e.pos.x - w * 0.5 - 2, y - 2, w + 4, 9), Color(0.05, 0.04, 0.04, 0.85), true)
			var ratio: float = max(0.0, e.hp / e.max_hp)
			draw_rect(Rect2(e.pos.x - w * 0.5, y, w * ratio, 5), Color(1, 0.3, 0.25) if e.is_boss else Color(0.45, 0.9, 0.4), true)
		if e.is_boss:
			var label := str(e.name)
			var lw: float = _ui_font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
			var lp := Vector2(e.pos.x - lw * 0.5, e.pos.y + sz.y * 0.5 + 14.0)
			draw_rect(Rect2(lp.x - 6, lp.y - 16, lw + 12, 22), Color(0.35, 0.05, 0.05, 0.85), true)
			draw_string(_ui_font, lp, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 0.9, 0.75))
	# projectiles: bright bolt with a short trail
	for p in projectiles:
		var dir: Vector2 = p.vel.normalized()
		var tail: Vector2 = p.pos - dir * 22.0
		draw_line(tail, p.pos, Color(1.0, 0.75, 0.2, 0.55), 6.0)
		draw_line(tail + dir * 6.0, p.pos, Color(1.0, 0.95, 0.55, 0.95), 4.0)
		draw_circle(p.pos, 5.0, Color(1.0, 0.98, 0.85))
		draw_arc(p.pos, 6.0, 0, TAU, 16, Color(0.85, 0.5, 0.1), 1.5)
	# player
	if not player.is_empty():
		var blink: bool = player.invincible > 0.0 and int(player.invincible * 12.0) % 2 == 0
		var ptex: Texture2D = _tex(player.sprite)
		var psz: Vector2 = (ptex.get_size() * float(player.sprite_scale)).floor()
		var pcol := Color(1, 1, 1, 0.5) if blink else Color.WHITE
		if player.get("hurt_flash", 0.0) > 0.0:
			pcol = Color(1.0, 0.35, 0.35, pcol.a)
		var pflip: float = -1.0 if cos(player.facing) < -0.05 and player.get("face_left", false) else 1.0
		var prect := Rect2(player.pos - psz * 0.5 + Vector2(0, -4), psz)
		prect.position = prect.position.floor()
		if pflip < 0.0:
			draw_set_transform(Vector2(player.pos.x * 2.0, 0), 0.0, Vector2(-1, 1))
		draw_texture_rect(ptex, prect, false, pcol)
		if pflip < 0.0:
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# effects
	for fx in effects:
		match str(fx.type):
			"text":
				var a: float = min(1.0, fx.time * 2.0)
				var c: Color = fx.color
				c.a = a
				var s := str(fx.text)
				var fs: int = int(fx.get("size", 16))
				draw_string_outline(_ui_font, fx.pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, a))
				draw_string(_ui_font, fx.pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)
			"spark":
				var prog: float = 1.0 - fx.time / fx.max_time
				var rr: float = 6.0 + 16.0 * prog
				draw_circle(fx.pos, 5.0 * (1.0 - prog), Color(1, 1, 0.9, 1.0 - prog))
				for i in range(6):
					var ang: float = TAU * i / 6.0 + 0.4
					var a1: Vector2 = fx.pos + Vector2.from_angle(ang) * rr * 0.55
					var a2: Vector2 = fx.pos + Vector2.from_angle(ang) * rr
					draw_line(a1, a2, Color(1, 0.9, 0.45, 1.0 - prog), 3.0)
			"muzzle":
				var prog2: float = 1.0 - fx.time / fx.max_time
				draw_set_transform(fx.pos, fx.angle, Vector2.ONE)
				var L: float = 18.0 * (1.0 - prog2 * 0.5)
				draw_colored_polygon(PackedVector2Array([Vector2(0, -6), Vector2(L, 0), Vector2(0, 6), Vector2(5, 0)]), Color(1, 0.95, 0.6, 1.0 - prog2))
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			"death":
				var prog3: float = 1.0 - fx.time / fx.max_time
				var fade: float = 1.0 - prog3
				var dtex: Texture2D = _tex(fx.sprite)
				var dsz: Vector2 = (dtex.get_size() * float(fx.scale)).floor()
				var squash := Vector2(1.0 + 0.4 * prog3, maxf(0.1, 1.0 - prog3))
				var drect := Rect2(fx.pos - dsz * squash * 0.5 + Vector2(0, dsz.y * 0.25 * prog3), dsz * squash)
				draw_texture_rect(dtex, drect, false, Color(1, 1, 1, fade))
				draw_arc(fx.pos, fx.radius * (0.6 + 1.2 * prog3), 0, TAU, 32, Color(1, 0.95, 0.8, fade * 0.9), 3.0)
				for i in range(7):
					var ang2: float = TAU * i / 7.0 + fx.seed
					var pp: Vector2 = fx.pos + Vector2.from_angle(ang2) * (fx.radius * 0.4 + 46.0 * prog3) + Vector2(0, 20.0 * prog3 * prog3)
					var ps: float = 6.0 * fade + 1.0
					draw_rect(Rect2(pp - Vector2(ps, ps) * 0.5, Vector2(ps, ps)), Color(fx.color, fade), true)
	# banner
	if not banner.is_empty() and state == State.PLAYING:
		var a: float = min(1.0, float(banner.time))
		var bt := str(banner.text)
		var bw: float = _ui_font.get_string_size(bt, HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x
		var bp := Vector2(arena_size.x * 0.5 - bw * 0.5, 170)
		draw_rect(Rect2(bp.x - 24, bp.y - 44, bw + 48, 60), Color(0.05, 0.04, 0.06, 0.6 * a), true)
		draw_string_outline(_ui_font, bp, bt, HORIZONTAL_ALIGNMENT_LEFT, -1, 40, 6, Color(0, 0, 0, a))
		draw_string(_ui_font, bp, bt, HORIZONTAL_ALIGNMENT_LEFT, -1, 40, Color(1, 1, 1, a))

func _enemy_color(e: Dictionary) -> Color:
	if e.is_boss:
		return Color(0.95, 0.2, 0.2)
	match str(e.kind):
		"runner": return Color(1.0, 0.85, 0.25)
		"tank": return Color(0.75, 0.4, 0.95)
		_: return Color(1.0, 0.45, 0.3)

func _draw_marker(pos: Vector2, radius: float, col: Color) -> void:
	var rx: float = radius + 6.0
	var ry: float = rx * 0.42
	var pts := PackedVector2Array()
	for i in range(28):
		var a := TAU * i / 28.0
		pts.append(pos + Vector2(cos(a) * rx, sin(a) * ry + radius * 0.55))
	draw_colored_polygon(pts, Color(0, 0, 0, 0.28))
	var ring := pts.duplicate()
	ring.append(pts[0])
	draw_polyline(ring, Color(col, 0.9), 2.5)

func _draw_floor() -> void:
	# 地面：浅色石砖，间隔铺一点变化砖
	var cols := int(ceil(arena_size.x / TILE))
	var rows := int(ceil(arena_size.y / TILE))
	for cx in range(cols):
		for cy in range(rows):
			var tex: Texture2D = floor_tex_alt if ((cx * 7 + cy * 13) % 11 == 0) else floor_tex
			draw_texture_rect(tex, Rect2(cx * TILE, cy * TILE, TILE, TILE), false)
	# 边界：一圈石墙，做出塔内房间的感觉（只是表现，不参与碰撞）
	for cx in range(cols):
		for cy in range(rows):
			if cx == 0 or cy == 0 or cx == cols - 1 or cy == rows - 1:
				var wt: Texture2D = wall_tex_alt if ((cx + cy) % 4 == 0) else wall_tex
				draw_texture_rect(wt, Rect2(cx * TILE, cy * TILE, TILE, TILE), false)
	# 房间内侧阴影，强调边界
	var inner := Rect2(TILE, TILE, arena_size.x - TILE * 2.0, arena_size.y - TILE * 2.0)
	draw_rect(inner, Color(0, 0, 0, 0.35), false, 3.0)

func _tex(path: String) -> Texture2D:
	if _tex_cache.has(path):
		return _tex_cache[path]
	var t: Texture2D = load(path)
	_tex_cache[path] = t
	return t

func start_run() -> void:
	player = _new_player()
	picked_upgrades.clear()
	floor_index = 0
	start_floor(0)

func start_floor(idx: int) -> void:
	floor_index = idx
	enemies.clear()
	projectiles.clear()
	effects.clear()
	var f: Dictionary = ConfigDB.floors[floor_index]
	var normal: Array = []
	for s in f.spawns:
		for i in range(int(s.count)):
			normal.append(str(s.type))
	normal.shuffle()
	spawn_queue = normal.duplicate()
	if f.get("isBoss", false):
		spawn_queue.insert(0, "boss")
	total_this_floor = spawn_queue.size()
	spawn_timer = 0.3
	banner = {"text": str(f.name), "time": 1.8}
	state = State.PLAYING
	_hide_overlay()
	if autoplay:
		call_deferred("_shot_floor_when_visible", floor_index + 1)

func _new_player() -> Dictionary:
	var p: Dictionary = ConfigDB.player
	return {
		"pos": arena_size * 0.5,
		"radius": float(p.radius),
		"max_hp": float(p.maxHp),
		"hp": float(p.maxHp),
		"move_speed": float(p.moveSpeed),
		"attack_damage": float(p.attackDamage),
		"attack_interval": float(p.attackInterval),
		"attack_range": float(p.attackRange),
		"attack_timer": 0.0,
		"invincible": 0.0,
		"facing": 0.0,
		"face_left": false,
		"hurt_flash": 0.0,
		"sprite": str(p.sprite),
		"sprite_scale": float(p.get("spriteScale", 1.3)),
	}

func remaining_monsters() -> int:
	return spawn_queue.size() + enemies.size()

func _update_playing(dt: float) -> void:
	_update_player(dt)
	_update_spawning(dt)
	_update_enemies(dt)
	_update_projectiles(dt)
	if not banner.is_empty():
		banner.time -= dt
		if banner.time <= 0.0:
			banner = {}
	if player.hp <= 0.0:
		_on_player_dead()
		return
	if spawn_queue.is_empty() and enemies.is_empty():
		_on_floor_cleared()

func _update_player(dt: float) -> void:
	var dx := 0.0
	var dy := 0.0
	if Input.is_action_pressed("move_up"):
		dy -= 1.0
	if Input.is_action_pressed("move_down"):
		dy += 1.0
	if Input.is_action_pressed("move_left"):
		dx -= 1.0
	if Input.is_action_pressed("move_right"):
		dx += 1.0
	if autoplay and state == State.PLAYING:
		# 简易自动走位：朝远离最近敌人的方向移动，没有敌人则原地
		if not enemies.is_empty():
			var nearest = enemies[0]
			var best: float = player.pos.distance_to(nearest.pos)
			for e in enemies:
				var d: float = player.pos.distance_to(e.pos)
				if d < best:
					best = d
					nearest = e
			var away: Vector2 = player.pos - nearest.pos
			if away.length() > 1.0:
				away = away.normalized()
				dx = away.x
				dy = away.y
			# 靠近边缘时往回拉
			if player.pos.x < 80: dx = 1
			if player.pos.x > arena_size.x - 80: dx = -1
			if player.pos.y < 80: dy = 1
			if player.pos.y > arena_size.y - 80: dy = -1
	if dx != 0.0 or dy != 0.0:
		var v := Vector2(dx, dy).normalized()
		player.pos += v * player.move_speed * dt
		player.facing = v.angle()
		if absf(v.x) > 0.05:
			player.face_left = v.x < 0.0
	if player.hurt_flash > 0.0:
		player.hurt_flash -= dt
	player.pos.x = clampf(player.pos.x, player.radius, arena_size.x - player.radius)
	player.pos.y = clampf(player.pos.y, player.radius, arena_size.y - player.radius)
	if player.invincible > 0.0:
		player.invincible -= dt
	player.attack_timer -= dt
	if player.attack_timer <= 0.0:
		var target = null
		var best_d: float = player.attack_range
		for e in enemies:
			var d: float = player.pos.distance_to(e.pos) - e.radius
			if d <= best_d:
				best_d = d
				target = e
		if target != null:
			var a: float = (target.pos - player.pos).angle()
			var spd: float = float(ConfigDB.player.projectileSpeed)
			projectiles.append({
				"pos": player.pos,
				"vel": Vector2.from_angle(a) * spd,
				"radius": float(ConfigDB.player.projectileRadius),
				"damage": player.attack_damage,
				"life": 2.0,
			})
			player.attack_timer = player.attack_interval
			player.facing = a
			if absf(cos(a)) > 0.05:
				player.face_left = cos(a) < 0.0
			effects.append({"type": "muzzle", "pos": player.pos + Vector2.from_angle(a) * (player.radius + 8.0), "angle": a, "time": 0.09, "max_time": 0.09})

func _update_spawning(dt: float) -> void:
	if spawn_queue.is_empty():
		return
	spawn_timer -= dt
	if spawn_timer <= 0.0:
		_spawn_enemy(str(spawn_queue.pop_front()))
		spawn_timer = float(ConfigDB.floors[floor_index].spawnInterval)

func _spawn_enemy(kind: String) -> void:
	var f: Dictionary = ConfigDB.floors[floor_index]
	var is_boss := kind == "boss"
	var base: Dictionary = ConfigDB.boss if is_boss else ConfigDB.enemies[kind]
	var pos := _find_spawn_pos(float(base.radius))
	var hp_mul := float(f.get("hpMultiplier", 1.0))
	var dmg_mul := float(f.get("damageMultiplier", 1.0))
	var e := {
		"kind": kind,
		"name": str(base.name),
		"pos": pos,
		"radius": float(base.radius),
		"hp": float(base.hp) * hp_mul,
		"max_hp": float(base.hp) * hp_mul,
		"move_speed": float(base.moveSpeed),
		"contact_damage": float(base.contactDamage) * dmg_mul,
		"contact_interval": float(base.contactInterval),
		"contact_timer": 0.0,
		"flash": 0.0,
		"anim": randf() * 2.0,
		"moving": false,
		"is_boss": is_boss,
		"sprite": str(base.sprite),
		"sprite_scale": float(base.get("spriteScale", 1.3)),
		"slam": {"phase": "cooldown", "timer": float(ConfigDB.boss.slam.cooldown) * 0.5, "x": 0.0, "y": 0.0},
	}
	enemies.append(e)
	if autoplay and is_boss:
		call_deferred("_shot_boss_when_visible")

func _find_spawn_pos(radius: float) -> Vector2:
	var margin := float(ConfigDB.settings.get("spawnMargin", 24))
	var min_d := float(ConfigDB.settings.get("minSpawnDistanceFromPlayer", 220))
	for _i in range(20):
		var side := randi() % 4
		var p := Vector2.ZERO
		match side:
			0: p = Vector2(randf_range(margin, arena_size.x - margin), margin)
			1: p = Vector2(randf_range(margin, arena_size.x - margin), arena_size.y - margin)
			2: p = Vector2(margin, randf_range(margin, arena_size.y - margin))
			_: p = Vector2(arena_size.x - margin, randf_range(margin, arena_size.y - margin))
		if player.is_empty() or p.distance_to(player.pos) >= min_d:
			return p
	return Vector2(margin + radius, margin + radius)

func _hurt_player(dmg: float) -> void:
	if player.invincible > 0.0 or player.hp <= 0.0:
		return
	if preview_god:
		return
	player.hp -= dmg
	player.invincible = float(ConfigDB.player.invincibleTime)
	player.hurt_flash = 0.18
	effects.append({"type": "text", "pos": player.pos + Vector2(-8, -player.radius - 22), "text": "-%d" % int(round(dmg)), "color": Color(1, 0.45, 0.4), "time": 0.8, "size": 20})

func _update_enemies(dt: float) -> void:
	for e in enemies:
		if e.flash > 0.0:
			e.flash -= dt
		if e.contact_timer > 0.0:
			e.contact_timer -= dt
		var d: float = e.pos.distance_to(player.pos)
		e.anim += dt
		e.moving = d > 1.0
		if d > 1.0:
			e.pos += (player.pos - e.pos) / d * e.move_speed * dt
		e.pos.x = clampf(e.pos.x, e.radius, arena_size.x - e.radius)
		e.pos.y = clampf(e.pos.y, e.radius, arena_size.y - e.radius)
		if e.pos.distance_to(player.pos) <= e.radius + player.radius and e.contact_timer <= 0.0:
			_hurt_player(e.contact_damage)
			e.contact_timer = e.contact_interval
		if e.is_boss:
			_update_boss_slam(e, dt)

func _update_boss_slam(b: Dictionary, dt: float) -> void:
	var cfg: Dictionary = ConfigDB.boss.slam
	var s: Dictionary = b.slam
	s.timer -= dt
	if s.phase == "cooldown":
		if s.timer <= 0.0:
			s.phase = "telegraph"
			s.timer = float(cfg.telegraphTime)
	elif s.phase == "telegraph":
		if s.timer <= 0.0:
			s.x = b.pos.x
			s.y = b.pos.y
			var center := Vector2(s.x, s.y)
			var dmg_mul := float(ConfigDB.floors[floor_index].get("damageMultiplier", 1.0))
			if player.pos.distance_to(center) <= float(cfg.radius) + player.radius:
				_hurt_player(float(cfg.damage) * dmg_mul)
			effects.append({"type": "ring", "pos": center, "radius": float(cfg.radius), "time": 0.35, "max_time": 0.35})
			s.phase = "cooldown"
			s.timer = float(cfg.cooldown)

func _update_projectiles(dt: float) -> void:
	var hit_flash := float(ConfigDB.settings.get("hitFlashTime", 0.12))
	for p in projectiles:
		p.pos += p.vel * dt
		p.life -= dt
		if p.pos.x < 0 or p.pos.y < 0 or p.pos.x > arena_size.x or p.pos.y > arena_size.y:
			p.life = 0.0
		for e in enemies:
			if e.hp <= 0.0:
				continue
			if p.pos.distance_to(e.pos) <= p.radius + e.radius:
				e.hp -= p.damage
				e.flash = hit_flash
				effects.append({"type": "text", "pos": p.pos + Vector2(-6, -e.radius - 10), "text": str(int(round(p.damage))), "color": Color(1, 0.96, 0.62), "time": 0.6, "size": 16})
				effects.append({"type": "spark", "pos": p.pos, "time": 0.22, "max_time": 0.22})
				p.life = 0.0
				break
	projectiles = projectiles.filter(func(p): return p.life > 0.0)
	for e in enemies:
		if e.hp <= 0.0:
			effects.append({"type": "death", "pos": e.pos, "sprite": e.sprite, "scale": e.sprite_scale, "radius": e.radius, "color": _enemy_color(e), "seed": randf() * TAU, "time": 0.45 if not e.is_boss else 0.9, "max_time": 0.45 if not e.is_boss else 0.9})
	enemies = enemies.filter(func(e): return e.hp > 0.0)

func _update_effects(dt: float) -> void:
	for fx in effects:
		fx.time -= dt
		if fx.type == "text":
			fx.pos.y -= 30.0 * dt
	effects = effects.filter(func(fx): return fx.time > 0.0)

func _on_floor_cleared() -> void:
	if floor_index >= ConfigDB.floors.size() - 1:
		state = State.VICTORY
		_show_end(true)
		if autoplay:
			call_deferred("_maybe_shot", "04_victory")
		return
	state = State.UPGRADE
	_show_upgrade()
	if autoplay:
		autoplay_timer = 0.0
		call_deferred("_maybe_shot", "02_upgrade", 0.3)

func _on_player_dead() -> void:
	state = State.GAMEOVER
	_show_end(false)
	if autoplay:
		call_deferred("_maybe_shot", "04_gameover")

func pick_choices() -> Array:
	var pool: Array = ConfigDB.upgrades.duplicate()
	pool.shuffle()
	var n: int = mini(int(ConfigDB.settings.get("upgradeChoices", 3)), pool.size())
	return pool.slice(0, n)

func apply_upgrade(u: Dictionary) -> void:
	var v: float = float(u.value)
	match str(u.effect):
		"attackDamageAdd":
			player.attack_damage += v
		"attackDamageMul":
			player.attack_damage *= 1.0 + v
		"attackIntervalMul":
			player.attack_interval = max(0.08, player.attack_interval * (1.0 + v))
		"attackRangeAdd":
			player.attack_range += v
		"moveSpeedMul":
			player.move_speed *= 1.0 + v
		"maxHpAdd":
			player.max_hp += v
			player.hp = min(player.max_hp, player.hp + v)
		"heal":
			player.hp = min(player.max_hp, player.hp + v)
		_:
			push_warning("未知强化: %s" % u.effect)
	picked_upgrades.append(u)

func choose_upgrade(i: int) -> void:
	if state != State.UPGRADE:
		return
	if i < 0 or i >= current_choices.size():
		return
	apply_upgrade(current_choices[i])
	start_floor(floor_index + 1)

func _update_hud() -> void:
	if player.is_empty():
		return
	var total := ConfigDB.floors.size()
	var boss_tag := "（Boss）" if ConfigDB.floors[floor_index].get("isBoss", false) else ""
	hud_floor.text = "第 %d / %d 层%s" % [floor_index + 1, total, boss_tag]
	hud_remain.text = "剩余怪物：%d" % remaining_monsters()
	hud_hp.text = "生命：%d / %d" % [maxi(0, int(ceil(player.hp))), int(round(player.max_hp))]
	hud_hp_bar.max_value = player.max_hp
	hud_hp_bar.value = max(0.0, player.hp)
	if picked_upgrades.is_empty():
		hud_buffs.text = "已选强化：无"
	else:
		var names: PackedStringArray = []
		for u in picked_upgrades:
			names.append(str(u.name))
		hud_buffs.text = "已选强化：" + "、".join(names)

func _hide_overlay() -> void:
	overlay.visible = false
	if panel_bg:
		panel_bg.visible = false
	for c in choices_box.get_children():
		c.queue_free()

func _show_title() -> void:
	state = State.TITLE
	overlay.visible = true
	title_label.add_theme_color_override("font_color", Color(0.16, 0.12, 0.1))
	body_label.add_theme_color_override("font_color", Color(0.2, 0.16, 0.14))
	note_label.add_theme_color_override("font_color", Color(0.35, 0.3, 0.28))
	title_label.text = "俯视角爬塔原型"
	body_label.text = "共 %d 层。每层目标：活下来，并清除这一层的所有怪物。\n移动：WASD 或方向键。攻击：自动攻击最近的敌人。\n清完一层后选择一个强化，再进入下一层。" % ConfigDB.floors.size()
	note_label.text = "Godot 4 · 网页可导出 · 配置在 data/"
	choices_box.visible = false
	primary_btn.visible = true
	primary_btn.text = "开始游戏"
	_sync_panel_bg()
	if primary_btn.pressed.is_connected(_on_primary_pressed):
		pass
	else:
		primary_btn.pressed.connect(_on_primary_pressed)

func _sb(path: String, margin: float, content: float, tint: Color = Color.WHITE) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = load(path)
	sb.texture_margin_left = margin
	sb.texture_margin_right = margin
	sb.texture_margin_top = margin
	sb.texture_margin_bottom = margin + 12.0  # 按钮底部有厚度
	sb.content_margin_left = content
	sb.content_margin_right = content
	sb.content_margin_top = content * 0.6
	sb.content_margin_bottom = content * 0.6 + 6.0
	sb.modulate_color = tint
	return sb

var _card_normal: StyleBoxTexture
var _card_hover: StyleBoxTexture
var _card_pressed: StyleBoxTexture

func _build_ui_styles() -> void:
	# 强化选项卡：Kenney UI Pack 的按钮做九宫格拉伸
	_card_normal = _sb("res://assets/ui/btn_grey_depth.png", 28.0, 22.0)
	_card_hover = _sb("res://assets/ui/btn_yellow.png", 28.0, 22.0)
	_card_pressed = _sb("res://assets/ui/btn_yellow.png", 28.0, 22.0, Color(0.9, 0.9, 0.9))
	# 主按钮
	primary_btn.add_theme_stylebox_override("normal", _sb("res://assets/ui/btn_blue.png", 28.0, 28.0))
	primary_btn.add_theme_stylebox_override("hover", _sb("res://assets/ui/btn_blue_hover.png", 28.0, 28.0))
	primary_btn.add_theme_stylebox_override("pressed", _sb("res://assets/ui/btn_blue.png", 28.0, 28.0, Color(0.85, 0.85, 0.85)))
	primary_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	primary_btn.add_theme_color_override("font_color", Color.WHITE)
	primary_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	primary_btn.icon = null
	# 面板底
	var panel_parent := overlay
	if panel_parent.get_node_or_null("PanelBg") == null:
		var bg := PanelContainer.new()
		bg.name = "PanelBg"
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.add_theme_stylebox_override("panel", _sb("res://assets/ui/panel_grey.png", 28.0, 30.0, Color(0.92, 0.92, 0.95)))
		panel_parent.add_child(bg)
		panel_parent.move_child(bg, 0)
		panel_bg = bg
	# HUD 底色
	var hud_bar: PanelContainer = get_node("HUD/HudBar")
	var hsb := StyleBoxFlat.new()
	hsb.bg_color = Color(0.08, 0.07, 0.09, 0.88)
	hsb.border_color = Color(0.45, 0.4, 0.36)
	hsb.border_width_bottom = 3
	hud_bar.add_theme_stylebox_override("panel", hsb)

var panel_bg: PanelContainer

func _sync_panel_bg() -> void:
	if panel_bg == null:
		return
	await get_tree().process_frame
	await get_tree().process_frame
	panel_bg.visible = overlay.visible
	panel_bg.position = panel.global_position - Vector2(34, 26)
	panel_bg.size = panel.size + Vector2(68, 56)

func _show_upgrade() -> void:
	current_choices = pick_choices()
	overlay.visible = true
	title_label.text = "%s 已清除 · 选择一个强化" % str(ConfigDB.floors[floor_index].name)
	title_label.add_theme_color_override("font_color", Color(0.16, 0.12, 0.1))
	body_label.text = ""
	note_label.text = "（层间强化目前是占位接口）点击选项卡，或按数字键 1 / 2 / 3 选择。"
	note_label.add_theme_color_override("font_color", Color(0.35, 0.3, 0.28))
	primary_btn.visible = false
	choices_box.visible = true
	for c in choices_box.get_children():
		c.queue_free()
	for i in range(current_choices.size()):
		var u: Dictionary = current_choices[i]
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(560, 84)
		btn.add_theme_stylebox_override("normal", _card_normal)
		btn.add_theme_stylebox_override("hover", _card_hover)
		btn.add_theme_stylebox_override("pressed", _card_pressed)
		btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		var idx := i
		btn.pressed.connect(func(): choose_upgrade(idx))

		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.set_anchors_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 22
		row.offset_right = -22
		row.offset_bottom = -8
		row.add_theme_constant_override("separation", 18)
		btn.add_child(row)

		var key := Label.new()
		key.text = str(i + 1)
		key.custom_minimum_size = Vector2(40, 0)
		key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		key.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		key.add_theme_font_size_override("font_size", 28)
		key.add_theme_color_override("font_color", Color(0.2, 0.16, 0.14))
		key.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(key)

		var icon := TextureRect.new()
		if u.has("icon"):
			icon.texture = load(str(u.icon))
		icon.custom_minimum_size = Vector2(56, 56)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(icon)

		var texts := VBoxContainer.new()
		texts.mouse_filter = Control.MOUSE_FILTER_IGNORE
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		texts.add_theme_constant_override("separation", 2)
		row.add_child(texts)
		var nm := Label.new()
		nm.text = str(u.name)
		nm.add_theme_font_size_override("font_size", 24)
		nm.add_theme_color_override("font_color", Color(0.15, 0.1, 0.08))
		nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		texts.add_child(nm)
		var ds := Label.new()
		ds.text = str(u.desc)
		ds.add_theme_font_size_override("font_size", 17)
		ds.add_theme_color_override("font_color", Color(0.32, 0.26, 0.22))
		ds.mouse_filter = Control.MOUSE_FILTER_IGNORE
		texts.add_child(ds)

		choices_box.add_child(btn)
	_sync_panel_bg()

func _show_end(win: bool) -> void:
	overlay.visible = true
	_sync_panel_bg()
	title_label.text = "通关！" if win else "本局失败"
	body_label.text = ("你打上了第 %d 层，完成了爬塔。" % ConfigDB.floors.size()) if win else ("你倒在了%s。" % str(ConfigDB.floors[floor_index].name))
	var names: PackedStringArray = []
	for u in picked_upgrades:
		names.append(str(u.name))
	note_label.text = "本局选择的强化：" + ("、".join(names) if names.size() else "无")
	choices_box.visible = false
	primary_btn.visible = true
	primary_btn.text = "重新开始"

func _on_primary_pressed() -> void:
	start_run()

func get_debug_state() -> Dictionary:
	var state_name := "UNKNOWN"
	match state:
		State.TITLE: state_name = "TITLE"
		State.PLAYING: state_name = "PLAYING"
		State.UPGRADE: state_name = "UPGRADE"
		State.GAMEOVER: state_name = "GAMEOVER"
		State.VICTORY: state_name = "VICTORY"
	return {
		"state": state_name,
		"floor": floor_index + 1,
		"totalFloors": ConfigDB.floors.size(),
		"remaining": remaining_monsters() if not player.is_empty() else null,
		"hp": player.get("hp", null),
		"maxHp": player.get("max_hp", null),
	}

func _shot_floor_when_visible(n: int) -> void:
	var waited := 0.0
	while waited < 12.0:
		await get_tree().create_timer(0.2).timeout
		waited += 0.2
		if state != State.PLAYING or floor_index + 1 != n:
			return
		if waited >= 2.5 and not player.is_empty() and player.pos.y > 170.0 and enemies.size() >= 2:
			await _maybe_shot("01_playing_f%d" % n)
			return
	if state == State.PLAYING and floor_index + 1 == n:
		await _maybe_shot("01_playing_f%d" % n)

func _shot_boss_when_visible() -> void:
	var waited := 0.0
	while waited < 20.0:
		await get_tree().create_timer(0.2).timeout
		waited += 0.2
		for e in enemies:
			if e.is_boss and e.pos.y > 190.0 and e.pos.y < arena_size.y - 110.0 and state == State.PLAYING:
				await _maybe_shot("03_boss")
				return

func _autoplay_event_shots() -> void:
	if state != State.PLAYING:
		return
	for e in enemies:
		if e.flash > 0.0 and not e.is_boss and e.pos.y > 140.0 and e.pos.x > 80.0 and e.pos.x < arena_size.x - 80.0:
			call_deferred("_maybe_shot", "05_hit_feedback")
			break
	for fx in effects:
		if fx.type == "death" and fx.pos.y > 140.0:
			call_deferred("_maybe_shot", "06_death_feedback")
			break
	if floor_index >= 3 and enemies.size() >= 4 and player.pos.y > 160.0:
		var kinds := {}
		for e in enemies:
			kinds[str(e.kind)] = true
		if kinds.size() >= 2:
			call_deferred("_maybe_shot", "07_late_floor_mixed_enemies", 0.4)

func _update_autoplay(dt: float) -> void:
	autoplay_timer += dt
	if state == State.UPGRADE and autoplay_timer > 1.2:
		choose_upgrade(0)
		autoplay_timer = 0.0
	elif state == State.TITLE and autoplay_timer > 0.5:
		start_run()
		autoplay_timer = 0.0
	elif (state == State.VICTORY or state == State.GAMEOVER) and autoplay_timer > 1.0:
		# stay on end screen for screenshot
		pass

func save_preview_png(path: String) -> void:
	await RenderingServer.force_draw()
	await get_tree().process_frame
	await get_tree().process_frame
	var img: Image = get_viewport().get_texture().get_image()
	img.save_png(path)
	print("saved preview: ", path)
