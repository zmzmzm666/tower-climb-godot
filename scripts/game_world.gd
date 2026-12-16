extends Node2D
## 俯视角爬塔：玩法对齐 HTML 白模。配置来自 ConfigDB（data/*.json）。

const UpgradeRulesLib = preload("res://scripts/core/upgrade_rules.gd")

enum State { HOME, DECK, COLLECTION, PLAYING, UPGRADE, GAMEOVER, VICTORY }

var state: State = State.HOME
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
var secondary_btn: Button
var collection_btn: Button   # 第 5 轮：主页「局外收藏」入口（只展示，暂定）
var button_row: BoxContainer
var saved_optional_ids: Array = []
var deck_draft_ids: Array = []
var deck_notice: String = ""   # 配卡页的临时提示，例如自选槽已满
var run_deck: Array = []
const DECK_SAVE_PATH := "user://deck_selection.json"
const OVERLAY_COMBAT := Color(0.04, 0.04, 0.06, 0.66)
const OVERLAY_MENU := Color(0.06, 0.05, 0.08, 1.0)
var panel_compact: bool = false   # 配卡页内容多，使用更紧凑的间距和面板边距

var canvas_size := Vector2(960, 600)
var hud_height: float = 66.0
var run_time: float = 0.0
var kills: int = 0
var floor_time: float = 0.0
var spawn_markers: Array = []   # 即将刷出的敌人位置提示（只是表现）
var hud_nodes: Dictionary = {}
var extra_box: VBoxContainer    # 面板里的附加内容：操作说明 / 已选强化图标 / 结算信息
var _hurt_flash_screen: float = 0.0
var _buff_signature: String = ""
var more_popup: PanelContainer        # 第 4 轮：「+N」点击/点按后展开的浮层，内容与悬停提示相同
var more_popup_catcher: Control        # 浮层打开时铺满画面，点浮层以外的地方关闭
var more_popup_label: Label
var _debug_checked: bool = false

# 第 9 轮：竖屏单独排版 + 战斗虚拟摇杆
var joy_root: Control
var joy_base: Control
var joy_knob: Control
var joy_touch_index: int = -1
var joy_vector: Vector2 = Vector2.ZERO
var joy_origin: Vector2 = Vector2.ZERO
var _touch_input_seen: bool = false
var _menu_was_portrait: bool = false
var _ignore_portrait_rebuild: bool = false
const JOY_RADIUS := 72.0
const JOY_KNOB_RADIUS := 30.0
const JOY_DEADZONE := 0.18
const JOY_PAD := 26.0
const PORTRAIT_RATIO := 1.0
const PANEL_MIN_WIDTH_LAND := 640.0
const PANEL_MIN_WIDTH_PORTRAIT := 280.0

var _shots_done: Dictionary = {}
var preview_prefix: String = ""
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
	var path := "%s/%s%s.png" % [PREVIEW_DIR, preview_prefix, key]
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
	canvas_size = Vector2(float(ConfigDB.settings.get("canvasWidth", 960)), float(ConfigDB.settings.get("canvasHeight", 600)))
	hud_height = float(ConfigDB.settings.get("hudHeight", 66))
	# 场地放在 HUD 下方，顶部的墙不会再被 HUD 挡住
	arena_size = Vector2(canvas_size.x, canvas_size.y - hud_height)
	_build_ui_styles()
	_build_hud()
	_build_extra_box()
	_build_joystick()
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	# URL / 命令行自动试玩：?autoplay=1 或 -- --autoplay
	for arg in OS.get_cmdline_user_args():
		if arg == "--autoplay" or arg.begins_with("autoplay"):
			autoplay = true
		if arg == "--preview-god":
			preview_god = true
		if arg.begins_with("--shot-prefix="):
			preview_prefix = arg.get_slice("=", 1)
		if arg == "--shot-title":
			call_deferred("_shot_title")
		if arg == "--hurt-player":
			call_deferred("_debug_hurt")
		if arg == "--check-balance":
			call_deferred("_run_balance_check")
	randomize()
	_load_deck_selection()
	_show_home()
	if autoplay:
		await get_tree().create_timer(0.4).timeout
		start_run()

func _run_balance_check() -> void:
	# scripts/tools 被 .gdignore 排除在编辑器扫描外，用 load 避免导出时把它当成必须打包的依赖。
	var script: GDScript = load("res://scripts/tools/check_balance.gd")
	if script == null:
		push_error("找不到数值核对脚本")
		get_tree().quit(1)
		return
	var code: int = script.new().run(self)
	get_tree().quit(code)

func _process(dt: float) -> void:
	dt = min(dt, 0.05)
	if state == State.PLAYING:
		_update_playing(dt)
	_update_effects(dt)
	if autoplay:
		_update_autoplay(dt)
		_autoplay_event_shots()
	_check_debug_args()
	queue_redraw()
	_update_hud()

func _input(event: InputEvent) -> void:
	# 第 9 轮虚拟摇杆：与「+N」相同，默认开启触摸模拟鼠标时只处理鼠标事件，
	# 关闭模拟时只处理触屏事件，避免同一次点按开了又关。
	if state != State.PLAYING:
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_touch_input_seen = true
		_update_joystick_visibility()
	if not joy_root or not joy_root.visible:
		return
	var emulate := bool(ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true))
	if event is InputEventScreenTouch:
		if emulate:
			return
		var st := event as InputEventScreenTouch
		if st.pressed:
			if joy_touch_index < 0 and _joy_hit(st.position):
				joy_touch_index = st.index
				_joy_set_from_pos(st.position)
				get_viewport().set_input_as_handled()
		elif st.index == joy_touch_index:
			_reset_joystick()
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if emulate:
			return
		var sd := event as InputEventScreenDrag
		if sd.index == joy_touch_index:
			_joy_set_from_pos(sd.position)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if not emulate and event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		var mb := event as InputEventMouseButton
		if mb.pressed:
			if joy_touch_index < 0 and _joy_hit(mb.position):
				joy_touch_index = 1000
				_joy_set_from_pos(mb.position)
				get_viewport().set_input_as_handled()
		elif joy_touch_index == 1000:
			_reset_joystick()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and joy_touch_index == 1000:
		var mm := event as InputEventMouseMotion
		if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_joy_set_from_pos(mm.position)
			get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k: int = event.keycode
		if state == State.UPGRADE and k >= KEY_1 and k <= KEY_9:
			choose_upgrade(k - KEY_1)
		elif k == KEY_M:
			_toggle_mute()
		elif (k == KEY_ENTER or k == KEY_SPACE or k == KEY_KP_ENTER) and (state == State.HOME or state == State.DECK or state == State.COLLECTION or state == State.GAMEOVER or state == State.VICTORY):
			_on_primary_pressed()

# —— 第 9 轮追加：竖屏战斗跟随镜头 ——
# 竖屏（含 600x640 窄窗口）战斗不再把整张横版竞技场按宽度缩在上方，而是等比放大地图，
# 让 HUD 下方的画面被地图铺满，镜头跟随角色，并夹在地图范围内，不露出地图外的黑边。
# 横屏战斗保持原来的整张地图显示（缩放 1、不跟随）。
const PORTRAIT_CAM_ZOOM := 1.9
var _cam_follow: bool = false
var _cam_scale: float = 1.0
var _cam_pos: Vector2 = Vector2.ZERO   # 镜头左上角对应的竞技场坐标（竞技场坐标从 HUD 下方开始）

func _player_move_limits() -> Rect2:
	# 返回角色中心可到达的范围（position 为左上，end 为右下）。
	# 竖屏跟随镜头下，角色贴边时整张贴图都要留在地图内，这样镜头停在地图边缘时也不会把角色裁掉。
	var r: float = float(player.radius)
	var lo := Vector2(r, r)
	var hi := Vector2(arena_size.x - r, arena_size.y - r)
	if _portrait_combat_layout():
		var ptex: Texture2D = _tex(player.sprite)
		var psz: Vector2 = (ptex.get_size() * float(player.sprite_scale)).floor()
		# 贴图绘制矩形：player.pos - psz/2 + (0, -4)
		# 额外留一点边距，避免贴图边缘因取整或描边被屏幕边 / HUD 裁掉
		var m := 10.0
		lo.x = maxf(lo.x, psz.x * 0.5 + m)
		hi.x = minf(hi.x, arena_size.x - psz.x * 0.5 - m)
		lo.y = maxf(lo.y, psz.y * 0.5 + 4.0 + m)
		hi.y = minf(hi.y, arena_size.y - psz.y * 0.5 + 4.0 - m)
	return Rect2(lo, hi - lo)

func _update_portrait_camera() -> void:
	_cam_follow = false
	_cam_scale = 1.0
	_cam_pos = Vector2.ZERO
	if not _portrait_combat_layout() or player.is_empty():
		return
	var vp := _view_size()
	var area := Vector2(vp.x, vp.y - hud_height)
	if area.x <= 1.0 or area.y <= 1.0 or arena_size.x <= 1.0 or arena_size.y <= 1.0:
		return
	# 先取铺满 HUD 下方所需的最小等比缩放，再乘以拉近倍数，让画面只显示角色周围一块，
	# 左右和上下都跟随角色；同时不超过地图本身，避免露出地图外。
	var s := maxf(area.x / arena_size.x, area.y / arena_size.y) * PORTRAIT_CAM_ZOOM
	var vis := area / s
	# 可见范围不能大于地图，否则边缘会露出地图外
	if vis.x > arena_size.x or vis.y > arena_size.y:
		s = maxf(area.x / arena_size.x, area.y / arena_size.y)
		vis = area / s
	var target: Vector2 = player.pos - vis * 0.5
	target.x = clampf(target.x, 0.0, maxf(0.0, arena_size.x - vis.x))
	target.y = clampf(target.y, 0.0, maxf(0.0, arena_size.y - vis.y))
	_cam_follow = true
	_cam_scale = s
	_cam_pos = target

func _world_base_transform() -> void:
	if _cam_follow:
		draw_set_transform(Vector2(-_cam_pos.x * _cam_scale, hud_height - _cam_pos.y * _cam_scale), 0.0, Vector2(_cam_scale, _cam_scale))
	else:
		draw_set_transform(Vector2(0, hud_height), 0.0, Vector2.ONE)

func _world_flip_transform(x: float) -> void:
	# 以竞技场横坐标 x 为轴左右翻转
	if _cam_follow:
		draw_set_transform(Vector2((2.0 * x - _cam_pos.x) * _cam_scale, hud_height - _cam_pos.y * _cam_scale), 0.0, Vector2(-_cam_scale, _cam_scale))
	else:
		draw_set_transform(Vector2(x * 2.0, hud_height), 0.0, Vector2(-1, 1))

func _world_to_screen(p: Vector2) -> Vector2:
	if _cam_follow:
		return (p - _cam_pos) * _cam_scale + Vector2(0, hud_height)
	return p + Vector2(0, hud_height)

func _draw() -> void:
	# 背景（HUD 后面）
	draw_rect(Rect2(Vector2.ZERO, _view_size()), Color(0.06, 0.05, 0.07), true)
	_update_portrait_camera()
	_world_base_transform()
	_draw_floor()
	if player.is_empty():
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	# 楼层整体色调：不同层用不同颜色区分（floors.json 的 overlayTint）
	var f: Dictionary = ConfigDB.floors[floor_index]
	var ov := _col(f.get("overlayTint", "#000000"), Color.BLACK)
	if ov.r + ov.g + ov.b > 0.01:
		draw_rect(Rect2(Vector2.ZERO, arena_size), Color(ov, 0.16), true)
	# attack range
	if state == State.PLAYING or state == State.UPGRADE:
		draw_arc(player.pos, player.attack_range, 0, TAU, 64, Color(0.2, 0.35, 0.55, 0.22), 2.0)
	# spawn markers
	for m in spawn_markers:
		var base: Dictionary = ConfigDB.enemies.get(str(m.kind), {})
		var mc := _col(base.get("markerColor", "#ffffff"), Color.WHITE)
		var prog: float = 1.0 - float(m.timer) / float(m.max_time)
		var rr: float = float(base.get("radius", 16)) + 14.0 - 10.0 * prog
		draw_arc(m.pos, rr, 0, TAU, 24, Color(mc, 0.35 + 0.6 * prog), 3.0)
		draw_circle(m.pos, rr * 0.35, Color(mc, 0.25 + 0.4 * prog))
	# boss telegraph
	for e in enemies:
		if e.get("is_boss", false) and e.slam.phase == "telegraph":
			_draw_boss_telegraph(e)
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
	var show_labels := bool(ConfigDB.settings.get("showEnemyLabels", true))
	for e in enemies:
		var tex: Texture2D = _tex(e.sprite)
		var col := Color.WHITE
		if e.flash > 0.0:
			col = Color(2.6, 2.6, 2.6, 1)  # 受击闪白
		var sc: float = e.sprite_scale
		var age: float = float(e.get("spawn_age", 1.0))
		if age < 0.25:
			sc *= 0.4 + 0.6 * (age / 0.25)   # 刷出时从小变大
		var sz: Vector2 = (tex.get_size() * sc).floor()
		var flip: float = -1.0 if e.pos.x > player.pos.x else 1.0
		var bob: float = 0.0
		if e.get("moving", false):
			bob = -absf(sin(e.anim * 9.0)) * 3.0
		var rect := Rect2(e.pos - sz * 0.5 + Vector2(0, bob - 4.0), sz)
		rect.position = rect.position.floor()
		if flip < 0.0:
			_world_flip_transform(e.pos.x)
		draw_texture_rect(tex, rect, false, col)
		if flip < 0.0:
			_world_base_transform()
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
		elif show_labels and str(e.kind) != "grunt":
			# 非普通怪在脚下标出种类名，颜色和脚下标记一致
			var base: Dictionary = ConfigDB.enemies.get(str(e.kind), {})
			var lb := str(base.get("label", ""))
			if lb != "":
				var lw2: float = _ui_font.get_string_size(lb, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
				var lp2 := Vector2(e.pos.x - lw2 * 0.5, e.pos.y + e.radius * 0.55 + e.radius * 0.42 + 20.0)
				draw_string_outline(_ui_font, lp2, lb, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color(0, 0, 0, 0.8))
				draw_string(_ui_font, lp2, lb, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, _enemy_color(e).lightened(0.25))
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
			_world_flip_transform(player.pos.x)
		draw_texture_rect(ptex, prect, false, pcol)
		if pflip < 0.0:
			_world_base_transform()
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
				draw_set_transform(_world_to_screen(fx.pos), fx.angle, Vector2(_cam_scale, _cam_scale))
				var L: float = 18.0 * (1.0 - prog2 * 0.5)
				draw_colored_polygon(PackedVector2Array([Vector2(0, -6), Vector2(L, 0), Vector2(0, 6), Vector2(5, 0)]), Color(1, 0.95, 0.6, 1.0 - prog2))
				_world_base_transform()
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
	# 玩家受伤：场地边缘泛红
	if _hurt_flash_screen > 0.0:
		var ha: float = 0.55 * _hurt_flash_screen / 0.25
		for i in range(6):
			var inset: float = i * 5.0
			draw_rect(Rect2(inset, inset, arena_size.x - inset * 2.0, arena_size.y - inset * 2.0), Color(1, 0.1, 0.1, ha * (1.0 - i / 6.0) * 0.35), false, 5.0)
	# 低生命提示
	if state == State.PLAYING and player.hp > 0.0 and player.hp / player.max_hp <= float(ConfigDB.settings.get("lowHpRatio", 0.3)):
		var pulse: float = 0.25 + 0.2 * sin(Time.get_ticks_msec() / 160.0)
		draw_rect(Rect2(2, 2, arena_size.x - 4, arena_size.y - 4), Color(1, 0.15, 0.1, pulse), false, 4.0)
	# 楼层提示横幅
	if not banner.is_empty() and state == State.PLAYING:
		if _cam_follow:
			# 竖屏跟随镜头下，横幅按屏幕坐标画在可见区域中间，不随镜头移出画面
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			var vp_b := _view_size()
			draw_set_transform(Vector2(vp_b.x * 0.5 - arena_size.x * 0.5, hud_height + (vp_b.y - hud_height) * 0.12), 0.0, Vector2.ONE)
		_draw_banner()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_banner() -> void:
	var mt: float = float(banner.get("max_time", 2.4))
	var t: float = float(banner.time)
	var a: float = min(1.0, t / 0.5) * min(1.0, (mt - t) / 0.25)
	var cx: float = arena_size.x * 0.5
	var bt := str(banner.text)
	var hint := str(banner.get("hint", ""))
	var comp: Array = banner.get("comp", [])
	var bw: float = _ui_font.get_string_size(bt, HORIZONTAL_ALIGNMENT_LEFT, -1, 38).x
	var hw: float = _ui_font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x if hint != "" else 0.0
	var cw: float = 0.0
	for c in comp:
		cw += 34.0 + _ui_font.get_string_size(str(c.text), HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 18.0
	var box_w: float = maxf(maxf(bw, hw), cw) + 64.0
	var box_h: float = 118.0 if hint != "" or not comp.is_empty() else 64.0
	var top: float = 96.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.05, 0.08, 0.82 * a)
	sb.border_color = Color(0.85, 0.72, 0.45, 0.9 * a)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	draw_style_box(sb, Rect2(cx - box_w * 0.5, top, box_w, box_h))
	var is_boss_floor: bool = bool(ConfigDB.floors[floor_index].get("isBoss", false))
	var title_col := Color(1, 0.55, 0.45, a) if is_boss_floor else Color(1, 0.95, 0.82, a)
	draw_string_outline(_ui_font, Vector2(cx - bw * 0.5, top + 46), bt, HORIZONTAL_ALIGNMENT_LEFT, -1, 38, 6, Color(0, 0, 0, a))
	draw_string(_ui_font, Vector2(cx - bw * 0.5, top + 46), bt, HORIZONTAL_ALIGNMENT_LEFT, -1, 38, title_col)
	if hint != "":
		draw_string(_ui_font, Vector2(cx - hw * 0.5, top + 74), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(0.9, 0.88, 0.84, a))
	if not comp.is_empty():
		var x: float = cx - cw * 0.5
		for c in comp:
			var tex: Texture2D = _tex(str(c.sprite))
			var isz := Vector2(28, 28)
			draw_texture_rect(tex, Rect2(Vector2(x, top + 84), isz), false, Color(1, 1, 1, a))
			x += 34.0
			var tw: float = _ui_font.get_string_size(str(c.text), HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
			draw_string(_ui_font, Vector2(x, top + 104), str(c.text), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(c.color, a))
			x += tw + 18.0

func _draw_boss_telegraph(e: Dictionary) -> void:
	var cfg: Dictionary = ConfigDB.boss.slam
	var total: float = maxf(0.01, float(cfg.telegraphTime))
	var prog: float = clampf(1.0 - float(e.slam.timer) / total, 0.0, 1.0)
	var r: float = float(cfg.radius)
	var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() / (90.0 if prog > 0.7 else 160.0))
	draw_circle(e.pos, r, Color(1, 0.2, 0.15, 0.16 + 0.2 * prog))
	# 由内向外填充的圆，表示离震击还有多久
	draw_circle(e.pos, r * prog, Color(1, 0.3, 0.2, 0.22 + 0.12 * pulse))
	draw_arc(e.pos, r, 0, TAU, 72, Color(1, 0.15, 0.1, 0.85 + 0.15 * pulse), 5.0)
	# 外圈倒计时弧
	draw_arc(e.pos, r + 8.0, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - prog), 72, Color(1, 0.9, 0.5, 0.95), 4.0)
	# 斜纹提示
	for i in range(8):
		var ang: float = TAU * i / 8.0 + PI / 8.0
		var p1: Vector2 = e.pos + Vector2.from_angle(ang) * (r - 14.0)
		var p2: Vector2 = e.pos + Vector2.from_angle(ang) * (r - 2.0)
		draw_line(p1, p2, Color(1, 0.85, 0.6, 0.8), 3.0)
	var inside: bool = player.pos.distance_to(e.pos) <= r + player.radius
	var warn := str(cfg.get("warningText", "震击"))
	var txt := warn + " %.1f" % maxf(0.0, float(e.slam.timer))
	var fs := 22
	var tw: float = _ui_font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var tp := Vector2(e.pos.x - tw * 0.5, e.pos.y - r - 16.0)
	if tp.y < 26.0:
		tp.y = e.pos.y + r + 30.0
	draw_rect(Rect2(tp.x - 10, tp.y - 24, tw + 20, 32), Color(0.3, 0.02, 0.02, 0.85), true)
	draw_string(_ui_font, tp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 0.92, 0.7))
	if inside:
		# 玩家站在圈内时，在玩家头顶提示
		var t2 := "快离开！"
		var w2: float = _ui_font.get_string_size(t2, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		var p3 := Vector2(player.pos.x - w2 * 0.5, player.pos.y - player.radius - 34.0)
		draw_string_outline(_ui_font, p3, t2, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, 4, Color(0, 0, 0, 0.9))
		draw_string(_ui_font, p3, t2, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1, 0.35, 0.3))
		draw_arc(player.pos, player.radius + 12.0, 0, TAU, 32, Color(1, 0.3, 0.25, 0.6 + 0.4 * pulse), 3.0)

func _enemy_color(e: Dictionary) -> Color:
	if e.is_boss:
		return _col(ConfigDB.boss.get("markerColor", "#f23333"), Color(0.95, 0.2, 0.2))
	var base: Dictionary = ConfigDB.enemies.get(str(e.kind), {})
	if base.has("markerColor"):
		return _col(base.markerColor, Color.WHITE)
	match str(e.kind):
		"runner": return Color(1.0, 0.85, 0.25)
		"tank": return Color(0.75, 0.4, 0.95)
		_: return Color(1.0, 0.45, 0.3)

func _col(v, fallback: Color) -> Color:
	if v is Color:
		return v
	var s := str(v)
	if Color.html_is_valid(s):
		return Color.html(s)
	return fallback

func _draw_marker(pos: Vector2, radius: float, col: Color) -> void:
	var rx: float = radius + 6.0
	var ry: float = rx * 0.42
	var pts := PackedVector2Array()
	for i in range(28):
		var a := TAU * i / 28.0
		pts.append(pos + Vector2(cos(a) * rx, sin(a) * ry + radius * 0.55))
	# 用缩放的圆画椭圆阴影。draw_colored_polygon 在部分显卡 / 浏览器上会把阴影拉成拖尾状的三角，
	# 之前的截图里角色身后的深色三角就是这个原因。
	draw_set_transform(_world_to_screen(pos + Vector2(0, radius * 0.55)), 0.0, Vector2(_cam_scale, _cam_scale * ry / rx))
	draw_circle(Vector2.ZERO, rx, Color(0, 0, 0, 0.28))
	_world_base_transform()
	var ring := pts.duplicate()
	ring.append(pts[0])
	draw_polyline(ring, Color(col, 0.9), 2.5)

func _draw_floor() -> void:
	var f: Dictionary = ConfigDB.floors[floor_index] if not ConfigDB.floors.is_empty() else {}
	var ftint := _col(f.get("floorTint", "#ffffff"), Color.WHITE)
	var wtint := _col(f.get("wallTint", "#ffffff"), Color.WHITE)
	# 地面：石砖，间隔铺一点变化砖
	var cols := int(ceil(arena_size.x / TILE))
	var rows := int(ceil(arena_size.y / TILE))
	for cx in range(cols):
		for cy in range(rows):
			var tex: Texture2D = floor_tex_alt if ((cx * 7 + cy * 13) % 11 == 0) else floor_tex
			draw_texture_rect(tex, Rect2(cx * TILE, cy * TILE, TILE, TILE), false, ftint)
	# 边界：一圈石墙，做出塔内房间的感觉（只是表现，不参与碰撞）
	for cx in range(cols):
		for cy in range(rows):
			if cx == 0 or cy == 0 or cx == cols - 1 or cy == rows - 1:
				var wt: Texture2D = wall_tex_alt if ((cx + cy) % 4 == 0) else wall_tex
				draw_texture_rect(wt, Rect2(cx * TILE, cy * TILE, TILE, TILE), false, wtint)
	# 房间内侧阴影，强调边界
	var inner := Rect2(TILE, TILE, arena_size.x - TILE * 2.0, arena_size.y - TILE * 2.0)
	draw_rect(inner, Color(0, 0, 0, 0.35), false, 3.0)

func _floor_composition(f: Dictionary) -> Array:
	var out: Array = []
	if f.get("isBoss", false):
		out.append({"sprite": str(ConfigDB.boss.sprite), "text": "%s ×1" % str(ConfigDB.boss.name), "color": _col(ConfigDB.boss.get("markerColor", "#f23333"), Color.RED).lightened(0.3)})
	for s in f.spawns:
		var kind := str(s.type)
		var base: Dictionary = ConfigDB.enemies.get(kind, {})
		out.append({"sprite": str(base.get("sprite", "")), "text": "%s ×%d" % [str(base.get("name", kind)), int(s.count)], "color": _col(base.get("markerColor", "#ffffff"), Color.WHITE).lightened(0.2)})
	return out

func _tex(path: String) -> Texture2D:
	if _tex_cache.has(path):
		return _tex_cache[path]
	var t: Texture2D = load(path)
	_tex_cache[path] = t
	return t

func start_run() -> void:
	player = _new_player()
	picked_upgrades.clear()
	run_deck = _build_run_deck()
	floor_index = 0
	run_time = 0.0
	kills = 0
	Sfx.play("ui_click")
	start_floor(0)

func start_floor(idx: int) -> void:
	_set_menu_backdrop(false)
	_set_panel_compact(false)
	floor_index = idx
	enemies.clear()
	projectiles.clear()
	effects.clear()
	spawn_markers.clear()
	floor_time = 0.0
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
	spawn_timer = 0.6
	var bt := float(ConfigDB.settings.get("floorBannerTime", 2.4))
	banner = {"text": str(f.name), "hint": str(f.get("hint", "")), "comp": _floor_composition(f), "time": bt, "max_time": bt}
	Sfx.play("floor_start")
	state = State.PLAYING
	_apply_stretch_for_state()
	_hide_overlay()
	_update_joystick_visibility()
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
		"base_attack_interval": float(p.attackInterval),
		"upgrade_grants": [],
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
	if joy_vector.length() > JOY_DEADZONE:
		dx = joy_vector.x
		dy = joy_vector.y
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
	var lim := _player_move_limits()
	player.pos.x = clampf(player.pos.x, lim.position.x, lim.end.x)
	player.pos.y = clampf(player.pos.y, lim.position.y, lim.end.y)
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
			Sfx.play("attack")
			player.facing = a
			if absf(cos(a)) > 0.05:
				player.face_left = cos(a) < 0.0
			effects.append({"type": "muzzle", "pos": player.pos + Vector2.from_angle(a) * (player.radius + 8.0), "angle": a, "time": 0.09, "max_time": 0.09})

func _update_spawning(dt: float) -> void:
	floor_time += dt
	run_time += dt
	if _hurt_flash_screen > 0.0:
		_hurt_flash_screen -= dt
	for m in spawn_markers:
		if not m.spawned:
			m.timer -= dt
			if m.timer <= 0.0:
				_spawn_enemy(str(m.kind), m.pos)
				m.spawned = true
	spawn_markers = spawn_markers.filter(func(m): return not m.spawned)
	if spawn_queue.is_empty():
		return
	spawn_timer -= dt
	if spawn_timer <= 0.0:
		var kind := str(spawn_queue.pop_front())
		if bool(ConfigDB.settings.get("showSpawnMarkers", true)) and kind != "boss":
			var base: Dictionary = ConfigDB.enemies[kind]
			spawn_markers.append({"kind": kind, "pos": _find_spawn_pos(float(base.radius)), "timer": 0.45, "max_time": 0.45, "spawned": false})
		else:
			_spawn_enemy(kind)
		spawn_timer = float(ConfigDB.floors[floor_index].spawnInterval)

func _spawn_enemy(kind: String, at_pos = null) -> void:
	var f: Dictionary = ConfigDB.floors[floor_index]
	var is_boss := kind == "boss"
	var base: Dictionary = ConfigDB.boss if is_boss else ConfigDB.enemies[kind]
	var pos: Vector2 = at_pos if at_pos != null else _find_spawn_pos(float(base.radius))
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
		"spawn_age": 0.0,
	}
	enemies.append(e)
	if is_boss:
		Sfx.play("boss_appear")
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
	_hurt_flash_screen = 0.25
	Sfx.play("player_hurt")
	effects.append({"type": "text", "pos": player.pos + Vector2(-8, -player.radius - 22), "text": "-%d" % int(round(dmg)), "color": Color(1, 0.45, 0.4), "time": 0.8, "size": 20})

func _update_enemies(dt: float) -> void:
	for e in enemies:
		if e.flash > 0.0:
			e.flash -= dt
		e.spawn_age = float(e.get("spawn_age", 1.0)) + dt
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
			Sfx.play("boss_telegraph")
	elif s.phase == "telegraph":
		if s.timer <= 0.0:
			s.x = b.pos.x
			s.y = b.pos.y
			var center := Vector2(s.x, s.y)
			var dmg_mul := float(ConfigDB.floors[floor_index].get("damageMultiplier", 1.0))
			if player.pos.distance_to(center) <= float(cfg.radius) + player.radius:
				_hurt_player(float(cfg.damage) * dmg_mul)
			effects.append({"type": "ring", "pos": center, "radius": float(cfg.radius), "time": 0.35, "max_time": 0.35})
			Sfx.play("boss_slam")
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
				Sfx.play("hit")
				p.life = 0.0
				break
	projectiles = projectiles.filter(func(p): return p.life > 0.0)
	for e in enemies:
		if e.hp <= 0.0:
			kills += 1
			Sfx.play("boss_death" if e.is_boss else "enemy_death")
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
		Sfx.play("victory")
		if autoplay:
			call_deferred("_maybe_shot", "04_victory")
		return
	state = State.UPGRADE
	_show_upgrade()
	Sfx.play("floor_clear")
	if autoplay:
		autoplay_timer = 0.0
		call_deferred("_maybe_shot", "02_upgrade", 0.3)

func _on_player_dead() -> void:
	state = State.GAMEOVER
	_show_end(false)
	Sfx.play("gameover")
	if autoplay:
		call_deferred("_maybe_shot", "04_gameover")

func _upgrade_by_id(id: String) -> Dictionary:
	for u in ConfigDB.upgrades:
		if str(u.get("id", "")) == id:
			return u
	return {}

func _sanitize_optional_ids(ids: Array) -> Array:
	var pool: Array = []
	for raw in ConfigDB.deck.get("optionalPoolIds", []):
		pool.append(str(raw))
	var allow_dup := bool(ConfigDB.deck.get("allowDuplicateOptional", false))
	var cap := int(ConfigDB.deck.get("optionalSlotCount", 3))
	var out: Array = []
	for raw in ids:
		var id := str(raw)
		if not pool.has(id):
			continue
		if not allow_dup and out.has(id):
			continue
		if out.size() >= cap:
			break
		out.append(id)
	return out

func _load_deck_selection() -> void:
	saved_optional_ids = _sanitize_optional_ids(ConfigDB.deck.get("defaultOptionalIds", []))
	if not FileAccess.file_exists(DECK_SAVE_PATH):
		return
	var f := FileAccess.open(DECK_SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var data = JSON.parse_string(f.get_as_text())
	if not (data is Dictionary and data.get("optionalIds") is Array):
		return
	# 不在当前可选池里的 id 直接丢掉。这一版可选池是空的，旧存档里的锋利、蓄力等不会进本局牌组。
	saved_optional_ids = _sanitize_optional_ids(data.optionalIds)

func _save_deck_selection() -> void:
	var f := FileAccess.open(DECK_SAVE_PATH, FileAccess.WRITE)
	if f == null:
		push_error("无法保存配卡: %s" % DECK_SAVE_PATH)
		return
	f.store_string(JSON.stringify({"version": int(ConfigDB.deck.get("saveVersion", 1)), "optionalIds": saved_optional_ids}, "\t"))

func _build_run_deck() -> Array:
	var out: Array = []
	for raw in ConfigDB.deck.get("baseUpgradeIds", []):
		var u := _upgrade_by_id(str(raw))
		if not u.is_empty():
			out.append(u)
	for raw in saved_optional_ids:
		var u := _upgrade_by_id(str(raw))
		if not u.is_empty():
			out.append(u)
	return out

func _deck_summary() -> String:
	var names: Array = []
	for raw in ConfigDB.deck.get("baseUpgradeIds", []):
		var u := _upgrade_by_id(str(raw))
		if not u.is_empty():
			names.append(str(u.get("name", raw)))
	if _deck_is_fixed_pool():
		return "固定 %d 张：%s" % [names.size(), "、".join(names)]
	var picked: Array = []
	for raw in saved_optional_ids:
		var opt := _upgrade_by_id(str(raw))
		picked.append(str(opt.get("name", raw)) if not opt.is_empty() else str(raw))
	var opt_text := "、".join(picked) if not picked.is_empty() else "无"
	return "基础 %d 张，自选 %d 张：%s" % [names.size(), saved_optional_ids.size(), opt_text]

func pick_choices() -> Array:
	if run_deck.is_empty():
		run_deck = _build_run_deck()
	if run_deck.is_empty():
		push_warning("本局牌组为空，层间三选一没有可选项")
		return []
	# 抽完不从本局牌组移除。同一张可以再次出现，这是原型现状，不是这版新确认的规则。
	var n: int = mini(int(ConfigDB.settings.get("upgradeChoices", 3)), run_deck.size())
	return UpgradeRulesLib.weighted_sample(run_deck, n)

func apply_upgrade(u: Dictionary) -> void:
	UpgradeRulesLib.apply(player, u)
	picked_upgrades.append(u)

func choose_upgrade(i: int) -> void:
	if state != State.UPGRADE:
		return
	if i < 0 or i >= current_choices.size():
		return
	apply_upgrade(current_choices[i])
	Sfx.play("upgrade_pick")
	start_floor(floor_index + 1)

# ---------------------------------------------------------------- HUD

func _mk_label(text: String, size: int, color: Color = Color(0.95, 0.93, 0.9)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _chip_style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	return sb

func _build_hud() -> void:
	var hud_bar: PanelContainer = get_node("HUD/HudBar")
	hud_bar.offset_bottom = hud_height
	var hsb := StyleBoxFlat.new()
	hsb.bg_color = Color(0.09, 0.08, 0.11, 0.98)
	hsb.border_color = Color(0.72, 0.6, 0.38)
	hsb.border_width_bottom = 3
	hud_bar.add_theme_stylebox_override("panel", hsb)
	var margin: MarginContainer = get_node("HUD/HudBar/Margin")
	for c in margin.get_children():
		margin.remove_child(c)
		c.queue_free()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 8)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	margin.add_child(row)

	# 层数 + 楼层进度点
	var floor_box := VBoxContainer.new()
	floor_box.add_theme_constant_override("separation", 2)
	floor_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(floor_box)
	var fl := _mk_label("第 1 / 6 层", 20, Color(1, 0.93, 0.78))
	floor_box.add_child(fl)
	hud_nodes.floor = fl
	var dots := HBoxContainer.new()
	dots.add_theme_constant_override("separation", 5)
	floor_box.add_child(dots)
	hud_nodes.dots = dots

	row.add_child(VSeparator.new())

	# 剩余怪物 + 本层进度
	var rem_box := VBoxContainer.new()
	rem_box.add_theme_constant_override("separation", 3)
	rem_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# 第 6 轮：最小宽度从 150 收窄到 126（「剩余怪物：10 / 10」文字宽度），把空出来的宽度让给强化区
	rem_box.custom_minimum_size = Vector2(126, 0)
	row.add_child(rem_box)
	var rem := _mk_label("剩余怪物：0", 18)
	rem_box.add_child(rem)
	hud_nodes.remain = rem
	var fbar := ProgressBar.new()
	fbar.custom_minimum_size = Vector2(126, 8)
	fbar.show_percentage = false
	fbar.max_value = 1
	fbar.value = 0
	var fbg := StyleBoxFlat.new()
	fbg.bg_color = Color(0.2, 0.19, 0.22)
	fbg.set_corner_radius_all(3)
	var ffg := StyleBoxFlat.new()
	ffg.bg_color = Color(0.55, 0.8, 0.45)
	ffg.set_corner_radius_all(3)
	fbar.add_theme_stylebox_override("background", fbg)
	fbar.add_theme_stylebox_override("fill", ffg)
	rem_box.add_child(fbar)
	hud_nodes.floor_bar = fbar

	row.add_child(VSeparator.new())

	# 生命
	var hp_box := VBoxContainer.new()
	hp_box.add_theme_constant_override("separation", 3)
	hp_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# 第 6 轮：最小宽度从 190 收窄到 140（「生命：100 / 100」文字约 130），把空出来的宽度让给强化区
	hp_box.custom_minimum_size = Vector2(140, 0)
	row.add_child(hp_box)
	var hp := _mk_label("生命：100 / 100", 18)
	hp_box.add_child(hp)
	hud_nodes.hp = hp
	var hbar := ProgressBar.new()
	hbar.custom_minimum_size = Vector2(140, 12)
	hbar.show_percentage = false
	hbar.max_value = 100
	hbar.value = 100
	var hbg := StyleBoxFlat.new()
	hbg.bg_color = Color(0.2, 0.12, 0.12)
	hbg.set_corner_radius_all(4)
	hbg.border_color = Color(0.4, 0.3, 0.3)
	hbg.set_border_width_all(1)
	hbar.add_theme_stylebox_override("background", hbg)
	hp_box.add_child(hbar)
	hud_nodes.hp_bar = hbar
	hud_nodes.hp_fill_normal = _hp_fill(Color(0.86, 0.27, 0.27))
	hud_nodes.hp_fill_low = _hp_fill(Color(1.0, 0.55, 0.15))
	hbar.add_theme_stylebox_override("fill", hud_nodes.hp_fill_normal)

	row.add_child(VSeparator.new())

	# 已选强化
	var buff_box := HBoxContainer.new()
	buff_box.add_theme_constant_override("separation", 6)
	buff_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buff_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(buff_box)
	var bl := _mk_label("已选强化：", 16, Color(0.8, 0.78, 0.74))
	buff_box.add_child(bl)
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 5)
	buff_box.add_child(chips)
	hud_nodes.chips = chips
	var none := _mk_label("无", 16, Color(0.6, 0.58, 0.56))
	buff_box.add_child(none)
	hud_nodes.buff_none = none

	# 静音开关
	var mute := Button.new()
	mute.custom_minimum_size = Vector2(104, 36)
	mute.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mute.focus_mode = Control.FOCUS_NONE
	mute.add_theme_font_size_override("font_size", 15)
	var msb := StyleBoxFlat.new()
	msb.bg_color = Color(0.2, 0.19, 0.24)
	msb.border_color = Color(0.5, 0.46, 0.4)
	msb.set_border_width_all(1)
	msb.set_corner_radius_all(6)
	var msb_h := msb.duplicate()
	msb_h.bg_color = Color(0.3, 0.28, 0.34)
	mute.add_theme_stylebox_override("normal", msb)
	mute.add_theme_stylebox_override("hover", msb_h)
	mute.add_theme_stylebox_override("pressed", msb_h)
	mute.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	mute.add_theme_color_override("font_color", Color(0.92, 0.9, 0.86))
	mute.add_theme_color_override("font_hover_color", Color.WHITE)
	mute.pressed.connect(_toggle_mute)
	row.add_child(mute)
	hud_nodes.mute = mute
	_refresh_mute_button()

	# 楼层进度点
	for i in range(ConfigDB.floors.size()):
		var d := Panel.new()
		d.custom_minimum_size = Vector2(16, 8)
		dots.add_child(d)
	hud_floor = fl
	hud_remain = rem
	hud_hp = hp
	hud_hp_bar = hbar

func _hp_fill(c: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(4)
	return sb

func _refresh_mute_button() -> void:
	if not hud_nodes.has("mute"):
		return
	var b: Button = hud_nodes.mute
	b.text = "已静音 [M]" if Sfx.muted else "声音 开 [M]"

func _toggle_mute() -> void:
	Sfx.toggle_muted()
	Sfx.play("mute_toggle")
	_refresh_mute_button()

func _update_hud() -> void:
	if hud_nodes.is_empty():
		return
	var total := ConfigDB.floors.size()
	var dots: HBoxContainer = hud_nodes.dots
	for i in range(dots.get_child_count()):
		var d: Panel = dots.get_child(i)
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(3)
		var is_boss_floor: bool = bool(ConfigDB.floors[i].get("isBoss", false))
		if player.is_empty() or state == State.HOME or state == State.DECK:
			sb.bg_color = Color(0.35, 0.33, 0.36)
		elif i < floor_index or state == State.VICTORY:
			sb.bg_color = Color(0.55, 0.8, 0.45)
		elif i == floor_index:
			sb.bg_color = Color(1, 0.85, 0.45)
		else:
			sb.bg_color = Color(0.3, 0.28, 0.32)
		if is_boss_floor:
			sb.border_color = Color(1, 0.35, 0.3)
			sb.set_border_width_all(2)
		d.add_theme_stylebox_override("panel", sb)
	if player.is_empty() or state == State.HOME or state == State.DECK:
		hud_nodes.floor.text = "共 %d 层" % total
		hud_nodes.remain.text = "剩余怪物：—"
		hud_nodes.hp.text = "生命：—"
		hud_nodes.hp_bar.value = 0
		hud_nodes.floor_bar.value = 0
		_update_buff_chips()
		return
	var f: Dictionary = ConfigDB.floors[floor_index]
	var boss_tag := " · Boss" if f.get("isBoss", false) else ""
	hud_nodes.floor.text = "第 %d / %d 层%s" % [floor_index + 1, total, boss_tag]
	hud_nodes.floor.add_theme_color_override("font_color", Color(1, 0.6, 0.5) if f.get("isBoss", false) else Color(1, 0.93, 0.78))
	var rem := remaining_monsters() + spawn_markers.size()
	hud_nodes.remain.text = "剩余怪物：%d / %d" % [rem, total_this_floor]
	hud_nodes.floor_bar.max_value = max(1, total_this_floor)
	hud_nodes.floor_bar.value = max(0, total_this_floor - rem)
	hud_nodes.hp.text = "生命：%d / %d" % [maxi(0, int(ceil(player.hp))), int(round(player.max_hp))]
	hud_nodes.hp_bar.max_value = player.max_hp
	hud_nodes.hp_bar.value = max(0.0, player.hp)
	var low: bool = player.hp / player.max_hp <= float(ConfigDB.settings.get("lowHpRatio", 0.3))
	hud_nodes.hp_bar.add_theme_stylebox_override("fill", hud_nodes.hp_fill_low if low else hud_nodes.hp_fill_normal)
	hud_nodes.hp.add_theme_color_override("font_color", Color(1, 0.6, 0.35) if low else Color(0.95, 0.93, 0.9))
	_update_buff_chips()

func _update_buff_chips() -> void:
	var sig := ""
	for u in picked_upgrades:
		sig += str(u.id) + ","
	if sig == _buff_signature and hud_nodes.has("chips_built"):
		return
	_buff_signature = sig
	hud_nodes.chips_built = true
	_hide_more_popup()
	var chips: HBoxContainer = hud_nodes.chips
	for c in chips.get_children():
		chips.remove_child(c)
		c.queue_free()
	hud_nodes.buff_none.visible = picked_upgrades.is_empty()
	# 同名强化合并显示 ×N
	var order: Array = []
	var counts: Dictionary = {}
	for u in picked_upgrades:
		var id := str(u.id)
		if not counts.has(id):
			order.append(u)
			counts[id] = 0
		counts[id] = int(counts[id]) + 1
	var shown := 0
	for u in order:
		if shown >= 5:
			break
		shown += 1
		chips.add_child(_make_buff_chip(u, int(counts[str(u.id)])))
	if order.size() > shown:
		chips.add_child(_make_more_chip(order, counts, shown))
	# 种类多时 HUD 会被撑宽、整体向两侧挤出画面：按实际宽度逐个收起末尾的 chip，改显示 +N
	_fit_buff_chips(order, counts)

## 「+N」：强化种类多、末尾的 chip 被收起时显示。做成可悬停的小 chip，
## 悬停时列出被收起的强化名称、层数和效果，方便查看完整的已选强化。
func _make_more_chip(order: Array, counts: Dictionary, shown: int) -> PanelContainer:
	var chip := PanelContainer.new()
	chip.name = "BuffMore"
	var csb := _chip_style(Color(0.16, 0.15, 0.2), Color(0.5, 0.46, 0.4))
	csb.content_margin_left = 6
	csb.content_margin_right = 6
	chip.add_theme_stylebox_override("panel", csb)
	chip.mouse_filter = Control.MOUSE_FILTER_STOP
	chip.mouse_default_cursor_shape = Control.CURSOR_HELP
	var hidden := maxi(0, order.size() - shown)
	var lines: PackedStringArray = ["还有 %d 种强化未显示：" % hidden]
	for i in range(shown, order.size()):
		var u: Dictionary = order[i]
		var n := int(counts.get(str(u.id), 1))
		lines.append("· %s%s：%s" % [str(u.name), (" ×%d" % n) if n > 1 else "", str(u.get("desc", ""))])
	chip.tooltip_text = "\n".join(lines)
	# 第 4 轮：触屏没有悬停，点一下（或鼠标点一下）也能展开同样的列表；再点一下或点别处收起。
	# 原有悬停提示不变。
	chip.gui_input.connect(_on_more_chip_input.bind(chip))
	var t := _mk_label("+%d" % hidden, 14, Color(0.9, 0.86, 0.76))
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(t)
	return chip

func _on_more_chip_input(event: InputEvent, chip: Control) -> void:
	var pressed := false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		pressed = true
	elif event is InputEventScreenTouch and event.pressed:
		pressed = true
	if not pressed or _is_echo_of_touch(event):
		return
	chip.accept_event()
	if more_popup != null and more_popup.visible:
		_hide_more_popup()
	else:
		_show_more_popup(chip)

func _ensure_more_popup() -> void:
	if more_popup != null:
		return
	var hud: CanvasLayer = get_node("HUD")
	more_popup_catcher = Control.new()
	more_popup_catcher.name = "BuffMoreCatcher"
	more_popup_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	more_popup_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	more_popup_catcher.visible = false
	more_popup_catcher.gui_input.connect(_on_more_catcher_input)
	hud.add_child(more_popup_catcher)
	more_popup = PanelContainer.new()
	more_popup.name = "BuffMorePopup"
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.09, 0.12, 0.96)
	sb.border_color = Color(0.72, 0.6, 0.38)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	more_popup.add_theme_stylebox_override("panel", sb)
	more_popup.mouse_filter = Control.MOUSE_FILTER_STOP
	more_popup.visible = false
	more_popup_label = _mk_label("", 14, Color(0.95, 0.93, 0.9))
	var hint := _mk_label("再点「+N」或点别处收起", 12, Color(0.72, 0.7, 0.66))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(more_popup_label)
	vb.add_child(hint)
	more_popup.add_child(vb)
	hud.add_child(more_popup)

func _on_more_catcher_input(event: InputEvent) -> void:
	var pressed := false
	if event is InputEventMouseButton and event.pressed:
		pressed = true
	elif event is InputEventScreenTouch and event.pressed:
		pressed = true
	if pressed and not _is_echo_of_touch(event):
		more_popup_catcher.accept_event()
		_hide_more_popup()

## 触屏点按会先后送来触摸事件和由触摸模拟的鼠标事件。只处理鼠标事件（项目默认开启触摸模拟鼠标），
## 否则同一次点按会被当成两次点击，刚展开就又收起。若关闭了触摸模拟鼠标，则改为处理触摸事件。
func _is_echo_of_touch(event: InputEvent) -> bool:
	var emulate := bool(ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true))
	if emulate:
		return event is InputEventScreenTouch
	return event is InputEventMouseButton and event.device == InputEvent.DEVICE_ID_EMULATION

func _show_more_popup(chip: Control) -> void:
	if not is_instance_valid(chip):
		return
	_ensure_more_popup()
	more_popup_label.text = chip.tooltip_text
	# 打开期间暂时去掉悬停提示，避免鼠标悬停时两份内容叠在一起
	chip.set_meta("more_tip", chip.tooltip_text)
	chip.tooltip_text = ""
	more_popup_catcher.visible = true
	more_popup.visible = true
	more_popup.reset_size()
	await get_tree().process_frame
	if not more_popup.visible or not is_instance_valid(chip):
		return
	var r := chip.get_global_rect()
	var sz := more_popup.get_combined_minimum_size()
	more_popup.size = sz
	var x := clampf(r.end.x - sz.x, 8.0, maxf(8.0, canvas_size.x - sz.x - 8.0))
	var y := r.end.y + 6.0
	if y + sz.y > canvas_size.y - 8.0:
		y = maxf(8.0, r.position.y - sz.y - 6.0)
	more_popup.position = Vector2(x, y)

func _hide_more_popup() -> void:
	if more_popup == null or not more_popup.visible:
		return
	more_popup.visible = false
	more_popup_catcher.visible = false
	var chips: HBoxContainer = hud_nodes.get("chips")
	if chips:
		for c in chips.get_children():
			if c.name == "BuffMore" and c.has_meta("more_tip") and not c.is_queued_for_deletion():
				c.tooltip_text = str(c.get_meta("more_tip"))

func _make_buff_chip(u: Dictionary, n: int) -> PanelContainer:
	var chip := PanelContainer.new()
	var csb := _chip_style(Color(0.2, 0.19, 0.25), Color(0.55, 0.5, 0.42))
	csb.content_margin_left = 6
	csb.content_margin_right = 6
	chip.add_theme_stylebox_override("panel", csb)
	chip.mouse_filter = Control.MOUSE_FILTER_STOP
	chip.tooltip_text = "%s：%s" % [str(u.name), str(u.desc)]
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 4)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(hb)
	if u.has("icon"):
		var ic := TextureRect.new()
		ic.texture = _tex(str(u.icon))
		ic.custom_minimum_size = Vector2(22, 22)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(ic)
	var t := _mk_label(str(u.name) + (" ×%d" % n if n > 1 else ""), 14)
	hb.add_child(t)
	return chip

func _hud_bar_min_width() -> float:
	var hud_bar: Control = get_node_or_null("HUD/HudBar")
	if hud_bar == null:
		return 0.0
	return hud_bar.get_combined_minimum_size().x

func _fit_buff_chips(order: Array, counts: Dictionary) -> void:
	var chips: HBoxContainer = hud_nodes.chips
	# 等容器完成一次布局，最小宽度才准确
	await get_tree().process_frame
	if not is_instance_valid(chips):
		return
	var guard := 0
	while _hud_bar_min_width() > canvas_size.x and guard < 10:
		guard += 1
		var chip_nodes: Array = []
		for c in chips.get_children():
			if not c.is_queued_for_deletion():
				chip_nodes.append(c)
		# 去掉末尾的 +N（如果有）。第 3 轮起 +N 是名为 BuffMore 的小 chip，不再是 Label
		if not chip_nodes.is_empty() and (chip_nodes[-1] is Label or chip_nodes[-1].name == "BuffMore"):
			var last: Node = chip_nodes.pop_back()
			chips.remove_child(last)
			last.queue_free()
		if chip_nodes.is_empty():
			break
		var last_chip: Node = chip_nodes.pop_back()
		chips.remove_child(last_chip)
		last_chip.queue_free()
		var hidden := order.size() - chip_nodes.size()
		if hidden > 0:
			chips.add_child(_make_more_chip(order, counts, chip_nodes.size()))
		await get_tree().process_frame

# ---------------------------------------------------------------- 面板

func _build_extra_box() -> void:
	extra_box = VBoxContainer.new()
	extra_box.add_theme_constant_override("separation", 8)
	panel.add_child(extra_box)
	panel.move_child(extra_box, body_label.get_index() + 1)
	panel.custom_minimum_size = Vector2(640, 0)
	body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	extra_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL

func _clear_extra() -> void:
	if extra_box == null:
		return
	for c in extra_box.get_children():
		extra_box.remove_child(c)
		c.queue_free()
	extra_box.visible = false

func _hide_overlay() -> void:
	overlay.visible = false
	_update_joystick_visibility()
	_reset_menu_zoom()
	if panel_bg:
		panel_bg.visible = false
	for c in choices_box.get_children():
		c.queue_free()

func _panel_colors(title: Color) -> void:
	title_label.add_theme_color_override("font_color", title)
	body_label.add_theme_color_override("font_color", Color(0.22, 0.18, 0.16))
	note_label.add_theme_color_override("font_color", Color(0.4, 0.35, 0.32))

func _info_row(key: String, value: String) -> Control:
	# 竖屏满宽后用横排即可；键列略收窄，值自动换行，避免窄栏把「WASD 移动」拆碎
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10 if _window_is_portrait() else 14)
	hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var k := _mk_label(key, 25 if _window_is_portrait() else 17, Color(0.2, 0.32, 0.5))
	k.custom_minimum_size = Vector2(112 if _window_is_portrait() else 96, 0)
	hb.add_child(k)
	var v := _mk_label(value, 25 if _window_is_portrait() else 17, Color(0.2, 0.16, 0.14))
	v.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(v)
	return hb

func _upgrade_icons_row(list: Array) -> HFlowContainer:
	var hb := HFlowContainer.new()
	hb.alignment = FlowContainer.ALIGNMENT_CENTER
	hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_theme_constant_override("h_separation", 6)
	hb.add_theme_constant_override("v_separation", 6)
	if list.is_empty():
		hb.add_child(_mk_label("无", 16, Color(0.4, 0.35, 0.32)))
		return hb
	var order: Array = []
	var counts: Dictionary = {}
	for u in list:
		var id := str(u.id)
		if not counts.has(id):
			order.append(u)
			counts[id] = 0
		counts[id] = int(counts[id]) + 1
	for u in order:
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", _chip_style(Color(0.86, 0.86, 0.9), Color(0.6, 0.58, 0.62)))
		chip.tooltip_text = "%s：%s" % [str(u.name), str(u.desc)]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		chip.add_child(row)
		if u.has("icon"):
			var ic := TextureRect.new()
			ic.texture = _tex(str(u.icon))
			ic.custom_minimum_size = Vector2(26, 26)
			ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			row.add_child(ic)
		var n := int(counts[str(u.id)])
		row.add_child(_mk_label(str(u.name) + (" ×%d" % n if n > 1 else ""), 15, Color(0.18, 0.14, 0.12)))
		hb.add_child(chip)
	return hb

func _build_button_row() -> void:
	button_row = HBoxContainer.new()
	button_row.name = "ButtonRow"
	button_row.alignment = BoxContainer.ALIGNMENT_CENTER
	button_row.add_theme_constant_override("separation", 18)
	button_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var idx := primary_btn.get_index()
	var parent := primary_btn.get_parent()
	parent.remove_child(primary_btn)
	secondary_btn = Button.new()
	secondary_btn.name = "SecondaryBtn"
	secondary_btn.custom_minimum_size = Vector2(200, 56)
	secondary_btn.focus_mode = Control.FOCUS_NONE
	secondary_btn.add_theme_stylebox_override("normal", _sb("res://assets/ui/btn_grey_depth.png", 28.0, 28.0))
	secondary_btn.add_theme_stylebox_override("hover", _sb("res://assets/ui/btn_yellow.png", 28.0, 28.0))
	secondary_btn.add_theme_stylebox_override("pressed", _sb("res://assets/ui/btn_yellow.png", 28.0, 28.0, Color(0.9, 0.9, 0.9)))
	secondary_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	secondary_btn.add_theme_color_override("font_color", Color(0.16, 0.12, 0.1))
	secondary_btn.add_theme_color_override("font_hover_color", Color(0.16, 0.12, 0.1))
	secondary_btn.add_theme_color_override("font_pressed_color", Color(0.16, 0.12, 0.1))
	secondary_btn.add_theme_font_size_override("font_size", 22)
	secondary_btn.pressed.connect(_on_secondary_pressed)
	button_row.add_child(primary_btn)
	button_row.add_child(secondary_btn)
	# 第 5 轮：局外收藏入口，样式同次按钮，只在主页显示
	collection_btn = Button.new()
	collection_btn.name = "CollectionBtn"
	collection_btn.custom_minimum_size = Vector2(200, 56)
	collection_btn.focus_mode = Control.FOCUS_NONE
	for st in ["normal", "hover", "pressed", "focus"]:
		collection_btn.add_theme_stylebox_override(st, secondary_btn.get_theme_stylebox(st))
	for ck in ["font_color", "font_hover_color", "font_pressed_color"]:
		collection_btn.add_theme_color_override(ck, Color(0.16, 0.12, 0.1))
	collection_btn.add_theme_font_size_override("font_size", 22)
	collection_btn.text = "局外收藏"
	collection_btn.visible = false
	collection_btn.pressed.connect(_on_collection_pressed)
	button_row.add_child(collection_btn)
	parent.add_child(button_row)
	parent.move_child(button_row, idx)

func _set_buttons(primary_text: String, secondary_text: String = "") -> void:
	if collection_btn:
		collection_btn.visible = false
	primary_btn.text = primary_text
	primary_btn.visible = primary_text != ""
	secondary_btn.text = secondary_text
	secondary_btn.visible = secondary_text != ""
	button_row.visible = primary_btn.visible or secondary_btn.visible

func _section_label(text: String) -> Label:
	var l := _mk_label(text, 25 if _window_is_portrait() else 16, Color(0.2, 0.32, 0.5))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

func _flat_choice_style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb

func _leave_combat_view() -> void:
	player = {}
	enemies.clear()
	projectiles.clear()
	effects.clear()
	spawn_markers.clear()
	banner = {}
	picked_upgrades.clear()
	current_choices.clear()
	_buff_signature = ""
	floor_index = 0

## 主页 / 局外配卡：用不透明底遮住战斗场地，并隐藏战斗 HUD（含右上角静音按钮）。
## 强化三选一和结算仍属于本局，保留半透明遮罩和 HUD。
func _set_panel_compact(compact: bool) -> void:
	panel.add_theme_constant_override("separation", 6 if compact else 12)
	extra_box.add_theme_constant_override("separation", 5 if compact else 8)
	panel_compact = compact

func _set_menu_backdrop(menu: bool) -> void:
	overlay.color = OVERLAY_MENU if menu else OVERLAY_COMBAT
	var hud_bar := get_node_or_null("HUD/HudBar")
	if hud_bar:
		hud_bar.visible = not menu

func _show_home() -> void:
	state = State.HOME
	_hide_more_popup()
	_leave_combat_view()
	_reset_joystick()
	_update_joystick_visibility()
	_set_menu_backdrop(true)
	_set_panel_compact(false)
	overlay.visible = true
	_panel_colors(Color(0.16, 0.12, 0.1))
	var portrait := _window_is_portrait()
	_menu_was_portrait = portrait
	title_label.text = "俯视角爬塔原型"
	title_label.add_theme_font_size_override("font_size", 56 if portrait else 38)
	body_label.text = "一层一层往上打，活下来并清完每一层的怪物。开局前可查看本局牌组。"
	body_label.add_theme_font_size_override("font_size", 27 if portrait else 16)
	_clear_extra()
	extra_box.visible = true
	extra_box.add_child(HSeparator.new())
	extra_box.add_child(_info_row("目标", "打完第 %d 层即通关（暂定）" % ConfigDB.floors.size()))
	extra_box.add_child(_info_row("操作", "键盘或触屏拖动移动 · 自动攻击 · 清层后三选一"))
	extra_box.add_child(_info_row("声音", "点开始后出声 · 战斗中按 M 或右上角静音"))
	extra_box.add_child(_info_row("本局牌组", _deck_summary()))
	if portrait:
		var route := GridContainer.new()
		route.columns = 3
		route.add_theme_constant_override("h_separation", 10)
		route.add_theme_constant_override("v_separation", 10)
		route.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for i in range(ConfigDB.floors.size()):
			var f: Dictionary = ConfigDB.floors[i]
			var chip := PanelContainer.new()
			chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			chip.custom_minimum_size = Vector2(0, 76.0 if get_viewport().get_visible_rect().size.y < 1300.0 else 104.0)
			var boss: bool = bool(f.get("isBoss", false))
			chip.add_theme_stylebox_override("panel", _chip_style(Color(0.95, 0.82, 0.8) if boss else Color(0.86, 0.86, 0.9), Color(0.75, 0.3, 0.25) if boss else Color(0.6, 0.58, 0.62)))
			var lab := _mk_label("%d%s" % [i + 1, " Boss" if boss else ""], 30, Color(0.18, 0.14, 0.12))
			lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			chip.add_child(lab)
			route.add_child(chip)
		extra_box.add_child(route)
	else:
		var route2 := HBoxContainer.new()
		route2.alignment = BoxContainer.ALIGNMENT_CENTER
		route2.add_theme_constant_override("separation", 6)
		route2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for i in range(ConfigDB.floors.size()):
			var f2: Dictionary = ConfigDB.floors[i]
			var chip2 := PanelContainer.new()
			var boss2: bool = bool(f2.get("isBoss", false))
			chip2.add_theme_stylebox_override("panel", _chip_style(Color(0.95, 0.82, 0.8) if boss2 else Color(0.86, 0.86, 0.9), Color(0.75, 0.3, 0.25) if boss2 else Color(0.6, 0.58, 0.62)))
			chip2.add_child(_mk_label("%d%s" % [i + 1, " Boss" if boss2 else ""], 15, Color(0.18, 0.14, 0.12)))
			route2.add_child(chip2)
			if i < ConfigDB.floors.size() - 1:
				route2.add_child(_mk_label("›", 18, Color(0.4, 0.35, 0.32)))
		extra_box.add_child(route2)
	note_label.text = "玩法验证用原型 · 建议数值仍是暂定，见 data/"
	note_label.add_theme_font_size_override("font_size", 21 if portrait else 13)
	choices_box.visible = false
	_apply_menu_chrome_for_window()
	_set_buttons("开始爬塔", "局外配卡")
	collection_btn.visible = true
	_sync_panel_bg()
	if not primary_btn.pressed.is_connected(_on_primary_pressed):
		primary_btn.pressed.connect(_on_primary_pressed)

func _deck_base_chip(u: Dictionary) -> PanelContainer:
	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override("panel", _chip_style(Color(0.86, 0.86, 0.9), Color(0.55, 0.52, 0.48)))
	chip.tooltip_text = str(u.get("desc", ""))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	chip.add_child(row)
	if u.has("icon"):
		var ic := TextureRect.new()
		ic.texture = _tex(str(u.icon))
		ic.custom_minimum_size = Vector2(22, 22)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(ic)
	row.add_child(_mk_label(str(u.get("name", "")), 24 if _window_is_portrait() else 15, Color(0.18, 0.14, 0.12)))
	return chip

func _slot_chip(u: Dictionary, idx: int) -> PanelContainer:
	var chip := PanelContainer.new()
	chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chip.custom_minimum_size = Vector2(0, 56 if _window_is_portrait() else 34)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 6)
	chip.add_child(row)
	if u.is_empty():
		chip.add_theme_stylebox_override("panel", _chip_style(Color(0.9, 0.9, 0.92), Color(0.7, 0.68, 0.66)))
		row.add_child(_mk_label("空槽 %d" % (idx + 1), 24 if _window_is_portrait() else 15, Color(0.55, 0.52, 0.5)))
	else:
		chip.add_theme_stylebox_override("panel", _chip_style(Color(0.86, 0.93, 0.82), Color(0.25, 0.55, 0.3)))
		if u.has("icon"):
			var ic := TextureRect.new()
			ic.texture = _tex(str(u.icon))
			ic.custom_minimum_size = Vector2(24, 24)
			ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			row.add_child(ic)
		row.add_child(_mk_label(str(u.get("name", "")), 25 if _window_is_portrait() else 16, Color(0.18, 0.14, 0.12)))
	return chip

func _pool_card(u: Dictionary, selected: bool, locked: bool) -> Button:
	var btn := Button.new()
	btn.focus_mode = Control.FOCUS_NONE
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 46)
	btn.set_meta("card_name", str(u.get("name", "")))
	var bg := Color(0.9, 0.9, 0.92)
	var border := Color(0.55, 0.52, 0.5)
	if selected:
		bg = Color(0.86, 0.93, 0.82)
		border = Color(0.25, 0.55, 0.3)
	elif locked:
		bg = Color(0.84, 0.84, 0.86)
		border = Color(0.66, 0.64, 0.62)
	var hover := Color(0.95, 0.9, 0.72)
	btn.add_theme_stylebox_override("normal", _flat_choice_style(bg, border))
	btn.add_theme_stylebox_override("hover", _flat_choice_style(hover, border))
	btn.add_theme_stylebox_override("pressed", _flat_choice_style(hover.darkened(0.05), border))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_stylebox_override("disabled", _flat_choice_style(bg, border))

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 12
	row.offset_right = -12
	row.offset_bottom = -4
	row.add_theme_constant_override("separation", 8)
	btn.add_child(row)
	if u.has("icon"):
		var ic := TextureRect.new()
		ic.texture = _tex(str(u.icon))
		ic.custom_minimum_size = Vector2(30, 30)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if locked and not selected:
			ic.modulate = Color(1, 1, 1, 0.55)
		row.add_child(ic)
	var texts := VBoxContainer.new()
	texts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	texts.add_theme_constant_override("separation", 0)
	row.add_child(texts)
	var dim := locked and not selected
	var nm := _mk_label(str(u.get("name", "")), 27 if _window_is_portrait() else 17, Color(0.5, 0.48, 0.46) if dim else Color(0.15, 0.1, 0.08))
	texts.add_child(nm)
	var ds := _mk_label(str(u.get("desc", "")), 21 if _window_is_portrait() else 13, Color(0.55, 0.52, 0.5) if dim else Color(0.32, 0.27, 0.23))
	ds.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ds.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.add_child(ds)
	var tag_text := "✓ 已选" if selected else ("槽已满" if locked else "可选")
	var tag_col := Color(0.2, 0.45, 0.22) if selected else Color(0.5, 0.47, 0.45)
	var tag := _mk_label(tag_text, 22 if _window_is_portrait() else 14, tag_col)
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tag.custom_minimum_size = Vector2(84 if _window_is_portrait() else 52, 0)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(tag)
	return btn

func _deck_is_fixed_pool() -> bool:
	return int(ConfigDB.deck.get("optionalSlotCount", 0)) <= 0 and _pool_size() == 0

func _fixed_deck_chip(u: Dictionary) -> PanelContainer:
	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override("panel", _chip_style(Color(0.86, 0.86, 0.9), Color(0.55, 0.52, 0.48)))
	chip.tooltip_text = str(u.get("desc", ""))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	chip.add_child(row)
	if u.has("icon"):
		var ic := TextureRect.new()
		ic.texture = _tex(str(u.icon))
		ic.custom_minimum_size = Vector2(22, 22)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(ic)
	var weight := int(round(float(u.get("weight", 1))))
	row.add_child(_mk_label("%s  权重 %d" % [str(u.get("name", "")), weight], 24 if _window_is_portrait() else 15, Color(0.18, 0.14, 0.12)))
	return chip

func _rebuild_fixed_deck_view() -> void:
	var portrait := _window_is_portrait()
	var ids: Array = ConfigDB.deck.get("baseUpgradeIds", [])
	extra_box.add_child(_section_label("固定 %d 张 · 三选一按权重抽取" % ids.size()))
	var flow := HFlowContainer.new()
	flow.alignment = FlowContainer.ALIGNMENT_CENTER
	flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 6)
	for raw in ids:
		var u := _upgrade_by_id(str(raw))
		if u.is_empty():
			continue
		flow.add_child(_fixed_deck_chip(u))
	extra_box.add_child(flow)
	var hint := _mk_label("移速软上限暂定：低于 270 给完整 +15；达到或超过 270 后，新拿到的只保留 30%。\n软上限还是硬上限，还没选定。\n同一张可以再次出现，这是沿用现在的做法，还没单独确认。\n再次出现时，暂定只提高仍是原幅度的基础卡。", 23 if portrait else 14, Color(0.4, 0.35, 0.32))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	extra_box.add_child(hint)

func _pool_size() -> int:
	var n := 0
	for raw in ConfigDB.deck.get("optionalPoolIds", []):
		if not _upgrade_by_id(str(raw)).is_empty():
			n += 1
	return n

func _rebuild_deck_editor() -> void:
	_clear_extra()
	extra_box.visible = true
	if _deck_is_fixed_pool():
		_rebuild_fixed_deck_view()
		return
	var portrait := _window_is_portrait()
	var cap := int(ConfigDB.deck.get("optionalSlotCount", 3))
	var pool_n := _pool_size()
	extra_box.add_child(_section_label("固定基础牌 %d 张（每局都带上）" % ConfigDB.deck.get("baseUpgradeIds", []).size()))
	if portrait:
		var base_grid := GridContainer.new()
		base_grid.columns = 2
		base_grid.add_theme_constant_override("h_separation", 8)
		base_grid.add_theme_constant_override("v_separation", 6)
		base_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for raw in ConfigDB.deck.get("baseUpgradeIds", []):
			var u := _upgrade_by_id(str(raw))
			if u.is_empty():
				continue
			var chip := _deck_base_chip(u)
			chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			base_grid.add_child(chip)
		extra_box.add_child(base_grid)
	else:
		var base_row := HBoxContainer.new()
		base_row.alignment = BoxContainer.ALIGNMENT_CENTER
		base_row.add_theme_constant_override("separation", 6)
		base_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for raw in ConfigDB.deck.get("baseUpgradeIds", []):
			var u2 := _upgrade_by_id(str(raw))
			if u2.is_empty():
				continue
			base_row.add_child(_deck_base_chip(u2))
		extra_box.add_child(base_row)

	var sel_n := deck_draft_ids.size()
	extra_box.add_child(_section_label("自选槽 · 已选 %d / %d" % [sel_n, cap]))
	var slots = VBoxContainer.new() if portrait else HBoxContainer.new()
	slots.add_theme_constant_override("separation", 8)
	slots.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i in range(cap):
		var su := {}
		if i < sel_n:
			su = _upgrade_by_id(str(deck_draft_ids[i]))
		slots.add_child(_slot_chip(su, i))
	extra_box.add_child(slots)

	extra_box.add_child(_section_label("可选池 %d 张（暂定）· 从中挑最多 %d 张" % [pool_n, cap]))
	var hint_text := deck_notice
	if hint_text == "":
		if sel_n >= cap:
			hint_text = "自选槽已满：点已选的牌可以取消，再换别的"
		else:
			hint_text = "点可选池里的牌加入，点已选的牌取消。可以不选满，甚至不选"
	var hint := _mk_label(hint_text, 23 if portrait else 14, Color(0.6, 0.3, 0.12) if deck_notice != "" else Color(0.4, 0.35, 0.32))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	extra_box.add_child(hint)

	var grid := GridContainer.new()
	grid.columns = 1 if portrait else 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8 if portrait else 6)
	var locked := sel_n >= cap
	for raw in ConfigDB.deck.get("optionalPoolIds", []):
		var uid := str(raw)
		var u3 := _upgrade_by_id(uid)
		if u3.is_empty():
			continue
		var selected := deck_draft_ids.has(uid)
		var btn := _pool_card(u3, selected, locked)
		if portrait:
			btn.custom_minimum_size = Vector2(0, 92)
		var picked_id := uid
		btn.pressed.connect(func(): _toggle_optional(picked_id))
		grid.add_child(btn)
	extra_box.add_child(grid)

func _toggle_optional(id: String) -> void:
	if state != State.DECK:
		return
	var pool: Array = []
	for raw in ConfigDB.deck.get("optionalPoolIds", []):
		pool.append(str(raw))
	if not pool.has(id):
		return
	var cap := int(ConfigDB.deck.get("optionalSlotCount", 3))
	var allow_dup := bool(ConfigDB.deck.get("allowDuplicateOptional", false))
	deck_notice = ""
	if deck_draft_ids.has(id):
		deck_draft_ids.erase(id)
	else:
		if deck_draft_ids.size() >= cap:
			deck_notice = "自选槽已满（%d / %d）：先点一张已选的牌取消，再选这张" % [deck_draft_ids.size(), cap]
			Sfx.play("ui_click")
			_rebuild_deck_editor()
			_sync_panel_bg()
			return
		if not allow_dup and deck_draft_ids.has(id):
			return
		deck_draft_ids.append(id)
	Sfx.play("ui_click")
	_rebuild_deck_editor()
	_sync_panel_bg()

func _on_collection_pressed() -> void:
	if state != State.HOME:
		return
	Sfx.play("ui_click")
	_show_collection()

## 第 5 轮：局外收藏雏形（暂定）。只展示当前已拥有的牌，并说明各张在本局牌组里的位置。
## 只读：不写存档，不改 saved_optional_ids，不影响 _build_run_deck。
func _collection_card(u: Dictionary, where: String, where_col: Color) -> PanelContainer:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 84 if _window_is_portrait() else 42)
	var csb := _flat_choice_style(Color(0.9, 0.9, 0.92), Color(0.55, 0.52, 0.5))
	csb.content_margin_top = 4
	csb.content_margin_bottom = 4
	card.add_theme_stylebox_override("panel", csb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)
	if u.has("icon"):
		var ic := TextureRect.new()
		ic.texture = _tex(str(u.icon))
		ic.custom_minimum_size = Vector2(28, 28)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(ic)
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	texts.add_theme_constant_override("separation", 0)
	row.add_child(texts)
	texts.add_child(_mk_label(str(u.get("name", "")), 27 if _window_is_portrait() else 17, Color(0.15, 0.1, 0.08)))
	var ds := _mk_label(str(u.get("desc", "")), 21 if _window_is_portrait() else 13, Color(0.32, 0.27, 0.23))
	ds.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ds.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.add_child(ds)
	var tag := _mk_label(where, 22 if _window_is_portrait() else 14, where_col)
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tag.custom_minimum_size = Vector2(150 if _window_is_portrait() else 72, 0)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(tag)
	return card

func _show_collection() -> void:
	state = State.COLLECTION
	_hide_more_popup()
	_reset_joystick()
	_update_joystick_visibility()
	_set_menu_backdrop(true)
	_set_panel_compact(true)
	overlay.visible = true
	_panel_colors(Color(0.16, 0.12, 0.1))
	var portrait := _window_is_portrait()
	_menu_was_portrait = portrait
	title_label.text = "局外收藏（暂定）"
	title_label.add_theme_font_size_override("font_size", 50 if portrait else 28)
	if _deck_is_fixed_pool():
		body_label.text = "收藏只做展示，不会改变本局牌组。\n这一版本局牌组就是下面这些固定牌，层间三选一按权重抽取，没有自选槽。"
	else:
		body_label.text = "收藏只做展示，不会改变本局牌组。\n本局牌组仍 = 固定基础牌 + 最多 %d 张自选牌，自选只从可选池里挑。" % int(ConfigDB.deck.get("optionalSlotCount", 3))
	body_label.add_theme_font_size_override("font_size", 25 if portrait else 15)
	_clear_extra()
	extra_box.visible = true

	var base_ids: Array = []
	for raw in ConfigDB.deck.get("baseUpgradeIds", []):
		base_ids.append(str(raw))
	var pool_ids: Array = []
	for raw in ConfigDB.deck.get("optionalPoolIds", []):
		pool_ids.append(str(raw))
	var owned: Array = []
	var groups := {"base": 0, "pool": 0, "other": 0}
	for u in ConfigDB.upgrades:
		var uid := str(u.get("id", ""))
		owned.append(u)
		if base_ids.has(uid):
			groups.base += 1
		elif pool_ids.has(uid):
			groups.pool += 1
		else:
			groups.other += 1
	var summary := "已拥有 %d 张：固定基础牌 %d 张 · 可选池 %d 张" % [owned.size(), groups.base, groups.pool]
	if _deck_is_fixed_pool():
		summary = "已拥有 %d 张，全部在本局牌组里" % owned.size()
	if groups.other > 0:
		summary += " · 暂未放入配卡 %d 张" % groups.other
	extra_box.add_child(_section_label(summary))

	var grid := GridContainer.new()
	grid.columns = 1 if portrait else 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6 if portrait else 4)
	for u in owned:
		var uid := str(u.get("id", ""))
		if base_ids.has(uid):
			grid.add_child(_collection_card(u, "基础牌", Color(0.2, 0.32, 0.5)))
		elif pool_ids.has(uid):
			var picked := saved_optional_ids.has(uid)
			grid.add_child(_collection_card(u, "可选池 · 已选" if picked else "可选池", Color(0.2, 0.45, 0.22) if picked else Color(0.45, 0.4, 0.36)))
		else:
			grid.add_child(_collection_card(u, "暂未放入", Color(0.5, 0.47, 0.45)))
	extra_box.add_child(grid)
	note_label.text = "暂定雏形：以后局外解锁只扩充收藏，不往本局牌组加牌，无付费。"
	note_label.add_theme_font_size_override("font_size", 21 if portrait else 13)
	choices_box.visible = false
	_apply_menu_chrome_for_window()
	_set_buttons("返回主页")
	_sync_panel_bg()

func _show_deck() -> void:
	state = State.DECK
	_hide_more_popup()
	_reset_joystick()
	_update_joystick_visibility()
	deck_draft_ids = saved_optional_ids.duplicate()
	deck_notice = ""
	overlay.visible = true
	_set_menu_backdrop(true)
	_set_panel_compact(true)
	_panel_colors(Color(0.16, 0.12, 0.1))
	var portrait := _window_is_portrait()
	_menu_was_portrait = portrait
	title_label.text = "局外配卡"
	title_label.add_theme_font_size_override("font_size", 50 if portrait else 30)
	var cap := int(ConfigDB.deck.get("optionalSlotCount", 3))
	if _deck_is_fixed_pool():
		body_label.text = "本局牌组就是下面这些固定牌。\n清完一层后三选一按出现权重抽取，最后一层不再给。不会在局内加入别的牌。"
	else:
		# 第 4 轮：在句号后手动换行。网页版原来会在「最多 3」之后断开，把「3 张」拆到两行（试过不换行空格，Godot 仍会在那里断开）。
		body_label.text = "本局牌组 = 固定基础牌 + 最多 %d 张自选牌。\n层间三选一只从本局牌组出现，不会额外加入池外的牌。（暂定）" % cap
	body_label.add_theme_font_size_override("font_size", 25 if portrait else 15)
	_rebuild_deck_editor()
	if _deck_is_fixed_pool():
		note_label.text = "没有付费。局外解锁以后只扩充收藏，不往本局牌组加牌。"
	else:
		note_label.text = "暂定规则：可选池、自选槽数量以后可能调整。局外解锁用于扩充收藏，不会一直往本局牌组里加牌。"
	note_label.add_theme_font_size_override("font_size", 21 if portrait else 13)
	choices_box.visible = false
	_apply_menu_chrome_for_window()
	if _deck_is_fixed_pool():
		_set_buttons("返回主页")
	else:
		_set_buttons("确认返回", "恢复默认")
	_sync_panel_bg()

func _confirm_deck() -> void:
	saved_optional_ids = _sanitize_optional_ids(deck_draft_ids)
	_save_deck_selection()
	Sfx.play("ui_click")
	_show_home()

func _restore_default_deck() -> void:
	deck_draft_ids = _sanitize_optional_ids(ConfigDB.deck.get("defaultOptionalIds", []))
	Sfx.play("ui_click")
	_rebuild_deck_editor()
	_sync_panel_bg()

func _on_secondary_pressed() -> void:
	if state == State.HOME:
		Sfx.play("ui_click")
		_show_deck()
	elif state == State.DECK:
		_restore_default_deck()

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
	primary_btn.add_theme_font_size_override("font_size", 22)
	primary_btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	primary_btn.icon = null
	primary_btn.focus_mode = Control.FOCUS_NONE
	primary_btn.custom_minimum_size = Vector2(200, 56)
	_build_button_row()
	# 面板底
	var panel_parent := overlay
	if panel_parent.get_node_or_null("PanelBg") == null:
		var bg := PanelContainer.new()
		bg.name = "PanelBg"
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.add_theme_stylebox_override("panel", _sb("res://assets/ui/panel_grey.png", 28.0, 30.0, Color(0.94, 0.94, 0.96)))
		panel_parent.add_child(bg)
		panel_parent.move_child(bg, 0)
		panel_bg = bg
	overlay.color = Color(0.04, 0.04, 0.06, 0.66)

var panel_bg: PanelContainer

## 竖屏 / 窄屏时放大局外页面（主页、局外配卡、局外收藏）：
## 窗口比 960x600 更「高」时，局外页面改用 expand 拉伸，让画面占满窗口高度方向多出来的空间，
## 再把面板连同底图按可用空间等比放大；战斗、强化三选一、结算仍用原来的 keep 拉伸，布局不变。
## 窗口宽高比不小于 1.45 时（常见横屏窗口）完全不改。
const MENU_ZOOM_MAX := 2.0
## 只在窗口宽高比小于 1.45 时启用（例如 4:3、竖屏）。常见的横屏窗口如 1000x660、1280x800 比例约 1.5～1.6，保持原样。
const MENU_ZOOM_MAX_WINDOW_RATIO := 1.45
const MENU_ZOOM_MARGIN := 8.0
var menu_zoom := 1.0


func _is_menu_state() -> bool:
	return state == State.HOME or state == State.DECK or state == State.COLLECTION

func _window_aspect() -> float:
	var ws := Vector2(DisplayServer.window_get_size())
	if ws.x <= 0.0 or ws.y <= 0.0:
		return 1.6
	return ws.x / ws.y

func _window_is_portrait() -> bool:
	# 宽高比明显小于 1：手机竖屏（如 420x760）。窄方窗 600x640 也会进来，单独排版；横屏 1000x660 不进。
	return _window_aspect() < PORTRAIT_RATIO

func _window_is_taller_than_base() -> bool:
	var ws := Vector2(DisplayServer.window_get_size())
	if ws.x <= 0.0 or ws.y <= 0.0:
		return false
	return ws.x / ws.y < MENU_ZOOM_MAX_WINDOW_RATIO

func _apply_menu_chrome_for_window() -> void:
	var portrait := _window_is_portrait() and _is_menu_state()
	# 竖屏宽度交给 _portrait_fill_panel_height（接近满宽）；这里只恢复横屏最小宽
	if not portrait:
		panel.custom_minimum_size = Vector2(PANEL_MIN_WIDTH_LAND, 0)
		panel.clip_contents = false
	# 600x640 这类偏方窗口画布高度只有约 1024，三个竖排大按钮放不下，改为底部一排三个，字号仍用竖屏大字号
	_ensure_button_row_axis(portrait and not _portrait_short_canvas())
	if portrait and _portrait_short_canvas():
		_portrait_short_button_row()

func _ensure_button_row_axis(vertical: bool) -> void:
	if button_row == null:
		return
	var is_vbox := button_row is VBoxContainer
	if vertical == is_vbox:
		button_row.alignment = BoxContainer.ALIGNMENT_CENTER
		button_row.add_theme_constant_override("separation", 22 if vertical else 18)
		for c in button_row.get_children():
			if c is Button:
				var b := c as Button
				b.size_flags_horizontal = Control.SIZE_EXPAND_FILL if vertical else Control.SIZE_SHRINK_CENTER
				b.custom_minimum_size = Vector2(0, _portrait_button_height()) if vertical else Vector2(200, 56)
				b.add_theme_font_size_override("font_size", 36 if vertical else 22)
		return
	var kids: Array = []
	for c in button_row.get_children():
		kids.append(c)
	for c in kids:
		button_row.remove_child(c)
	var parent := button_row.get_parent()
	var idx := button_row.get_index()
	parent.remove_child(button_row)
	button_row.free()
	button_row = VBoxContainer.new() if vertical else HBoxContainer.new()
	button_row.name = "ButtonRow"
	button_row.alignment = BoxContainer.ALIGNMENT_CENTER
	button_row.add_theme_constant_override("separation", 22 if vertical else 18)
	button_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for c in kids:
		button_row.add_child(c)
		if c is Button:
			var b2 := c as Button
			b2.size_flags_horizontal = Control.SIZE_EXPAND_FILL if vertical else Control.SIZE_SHRINK_CENTER
			b2.custom_minimum_size = Vector2(0, _portrait_button_height()) if vertical else Vector2(200, 56)
			b2.add_theme_font_size_override("font_size", 36 if vertical else 22)
	parent.add_child(button_row)
	parent.move_child(button_row, idx)

func _clear_portrait_spacer() -> void:
	var holders: Array = [panel]
	if extra_box:
		holders.append(extra_box)
	for h in holders:
		for c in (h as Node).get_children():
			if c.has_meta("portrait_spacer"):
				(h as Node).remove_child(c)
				c.free()

func _portrait_short_canvas() -> bool:
	return get_viewport().get_visible_rect().size.y < 1300.0

func _portrait_short_button_row() -> void:
	if button_row == null or button_row is VBoxContainer:
		return
	button_row.add_theme_constant_override("separation", 14)
	for c in button_row.get_children():
		if c is Button:
			var b := c as Button
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.custom_minimum_size = Vector2(0, 84)
			b.add_theme_font_size_override("font_size", 36)

func _portrait_button_height() -> float:
	# 600x640 这类偏方窗口可视高度（画布单位）较小，按钮略矮但仍明显高于文字；420x760 用更高的按钮
	var vp := get_viewport().get_visible_rect().size
	return 68.0 if vp.y < 1300.0 else 112.0

func _portrait_spacer(tag: String) -> Control:
	var sp := Control.new()
	sp.name = "PortraitSpacer" + tag
	sp.set_meta("portrait_spacer", true)
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sp.custom_minimum_size = Vector2(0, 0)
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.size_flags_vertical = Control.SIZE_FILL
	return sp

var _portrait_fill_running: bool = false
var _portrait_fill_again: bool = false
var _portrait_pending_sep: float = 0.0

func _portrait_avail_height() -> float:
	var vp := get_viewport().get_visible_rect().size
	var host := overlay.get_node_or_null("Center")
	var m_t := 12
	var m_b := 16
	if host is MarginContainer:
		m_t = int(host.get_theme_constant("margin_top"))
		m_b = int(host.get_theme_constant("margin_bottom"))
	return vp.y - float(m_t + m_b)

func _portrait_pending_separations() -> float:
	return _portrait_pending_sep

func _portrait_panel_used_height() -> float:
	var used := 0.0
	var count := 0
	for c in panel.get_children():
		var ctl := c as Control
		if ctl == null or not ctl.visible:
			continue
		used += ctl.get_combined_minimum_size().y
		count += 1
	used += float(panel.get_theme_constant("separation")) * float(maxi(count - 1, 0))
	return used

# 竖屏主页：把多余高度按权重分给几处固定间距，而不是只堆在按钮上方。
# 固定最小高度在 ScrollContainer 里也生效；内容本身超过可视高度时（600x640）间距为 0，可以滚动。
func _portrait_distribute_home_space() -> void:
	if state != State.HOME or extra_box == null:
		return
	await get_tree().process_frame
	await get_tree().process_frame
	var slots: Array = []
	_portrait_pending_sep = 0.0
	var kids: Array = extra_box.get_children()
	var n := 0
	for c in kids:
		if c is HSeparator:
			var sp := _portrait_spacer("Info%d" % n)
			extra_box.add_child(sp)
			extra_box.move_child(sp, c.get_index() + 1)
			slots.append([sp, 1.0])
			_portrait_pending_sep += float(extra_box.get_theme_constant("separation"))
			n += 1
		elif c is GridContainer:
			var sp2 := _portrait_spacer("Grid%d" % n)
			extra_box.add_child(sp2)
			extra_box.move_child(sp2, c.get_index())
			slots.append([sp2, 1.2])
			_portrait_pending_sep += float(extra_box.get_theme_constant("separation"))
			n += 1
	if note_label.get_parent() == panel:
		var sp3 := _portrait_spacer("Note")
		panel.add_child(sp3)
		panel.move_child(sp3, note_label.get_index())
		slots.append([sp3, 1.0])
		_portrait_pending_sep += float(panel.get_theme_constant("separation"))
	if button_row != null and button_row.get_parent() == panel:
		var sp4 := _portrait_spacer("Btn")
		panel.add_child(sp4)
		panel.move_child(sp4, button_row.get_index())
		slots.append([sp4, 1.6])
		_portrait_pending_sep += float(panel.get_theme_constant("separation"))
	await get_tree().process_frame
	# 以可用高度为准（面板可能已被上一轮间距撑高），并预留以后还会插入的间距所占的 separation
	var free_h := _portrait_avail_height() - _portrait_panel_used_height() - _portrait_pending_separations()
	if free_h <= 4.0 or slots.is_empty():
		return
	var total_w := 0.0
	for s in slots:
		total_w += float(s[1])
	for s in slots:
		var h := floorf(free_h * float(s[1]) / total_w)
		(s[0] as Control).custom_minimum_size = Vector2(0, h)

func _portrait_cover_bg(vp: Vector2) -> void:
	# 铺满浅色底，消除深色 letterbox
	if panel_bg == null:
		return
	panel_bg.visible = overlay.visible
	panel_bg.position = Vector2.ZERO
	panel_bg.size = vp

func _portrait_scroll_wrap(enable: bool) -> void:
	# 竖屏：面板放进 ScrollContainer。600x640 这类偏方的窗口可视高度不够时可以上下滚动，按钮仍能点到。
	var host := overlay.get_node_or_null("Center")
	if host == null:
		return
	var par := panel.get_parent()
	if enable and par == host:
		var sc := ScrollContainer.new()
		sc.name = "PortraitScroll"
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
		host.remove_child(panel)
		host.add_child(sc)
		sc.add_child(panel)
	elif (not enable) and par is ScrollContainer:
		var sc2 := par as ScrollContainer
		sc2.remove_child(panel)
		host.add_child(panel)
		host.remove_child(sc2)
		sc2.free()

func _portrait_top_align_host(portrait: bool) -> void:
	# 竖屏把 CenterContainer 换成顶对齐 MarginContainer，避免内容垂悬在正中留下大块空白
	var host := overlay.get_node_or_null("Center")
	if host == null:
		return
	if portrait and host is CenterContainer:
		var kids: Array = host.get_children()
		for c in kids:
			host.remove_child(c)
		var idx := host.get_index()
		overlay.remove_child(host)
		host.free()
		var margin := MarginContainer.new()
		margin.name = "Center"
		margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		margin.add_theme_constant_override("margin_left", 10)
		margin.add_theme_constant_override("margin_right", 10)
		margin.add_theme_constant_override("margin_top", 10)
		margin.add_theme_constant_override("margin_bottom", 14)
		overlay.add_child(margin)
		overlay.move_child(margin, idx)
		for c in kids:
			margin.add_child(c)
	elif (not portrait) and host is MarginContainer:
		var kids2: Array = host.get_children()
		for c in kids2:
			host.remove_child(c)
		var idx2 := host.get_index()
		overlay.remove_child(host)
		host.free()
		var center := CenterContainer.new()
		center.name = "Center"
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		overlay.add_child(center)
		overlay.move_child(center, idx2)
		for c in kids2:
			center.add_child(c)

func _portrait_fill_panel_height() -> void:
	# 竖屏局外页：expand 后 vp 约 960x1737。
	# 面板接近满宽；面板拉满可用高度；按钮上方用可伸缩 Spacer，把主操作贴到底部。
	_clear_portrait_spacer()
	if panel_bg == null:
		return
	if not (_window_is_portrait() and _is_menu_state()):
		panel.custom_minimum_size = Vector2(PANEL_MIN_WIDTH_LAND, 0)
		panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		panel.clip_contents = false
		_portrait_scroll_wrap(false)
		_portrait_top_align_host(false)
		return
	_apply_stretch_for_state()
	await get_tree().process_frame
	await get_tree().process_frame
	var vp := get_viewport().get_visible_rect().size
	if vp.x <= 1.0 or vp.y <= 1.0:
		return
	# 先换成顶对齐 Margin，再设面板尺寸（依赖 host 边距）
	_portrait_top_align_host(true)
	_portrait_scroll_wrap(true)
	var host := overlay.get_node_or_null("Center")
	var m_l := 10
	var m_r := 10
	var m_t := 12
	var m_b := 16
	if host is MarginContainer:
		m_l = int(host.get_theme_constant("margin_left"))
		m_r = int(host.get_theme_constant("margin_right"))
		m_t = int(host.get_theme_constant("margin_top"))
		m_b = int(host.get_theme_constant("margin_bottom"))
	var max_panel_w := maxf(300.0, vp.x - float(m_l + m_r))
	# 面板至少占满可视高度；内容更高时（如 600x640 的配卡、收藏）由 ScrollContainer 滚动
	var avail_h := maxf(200.0, vp.y - float(m_t + m_b))
	panel.custom_minimum_size = Vector2(max_panel_w, avail_h)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if host:
		host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.clip_contents = false
	# 加大现有内容之间的间距，不用填充卡片
	panel.add_theme_constant_override("separation", 18 if panel_compact else 30)
	if extra_box:
		extra_box.add_theme_constant_override("separation", 14 if panel_compact else 22)
	await get_tree().process_frame
	if state == State.HOME:
		await _portrait_distribute_home_space()
	elif button_row != null and button_row.get_parent() == panel:
		# 配卡、收藏：内容本身较多，剩余高度放在按钮上方，按钮靠下
		var sp2 := _portrait_spacer("Btn")
		_portrait_pending_sep = float(panel.get_theme_constant("separation"))
		var btn_idx := button_row.get_index()
		panel.add_child(sp2)
		panel.move_child(sp2, btn_idx)
		await get_tree().process_frame
		await get_tree().process_frame
		var free2 := _portrait_avail_height() - _portrait_panel_used_height() - _portrait_pending_separations()
		if free2 > 4.0:
			sp2.custom_minimum_size = Vector2(0, floorf(free2))
	_portrait_cover_bg(vp)

func _maybe_rebuild_menu_for_orientation() -> bool:
	if _ignore_portrait_rebuild or not _is_menu_state():
		return false
	var now := _window_is_portrait()
	if now == _menu_was_portrait:
		return false
	_menu_was_portrait = now
	_ignore_portrait_rebuild = true
	match state:
		State.HOME:
			_show_home()
		State.DECK:
			_show_deck()
		State.COLLECTION:
			_show_collection()
	_ignore_portrait_rebuild = false
	return true

func _apply_stretch_for_state() -> void:
	var win := get_window()
	# 竖屏战斗也用 expand：画布变高但不变形，多出的高度给 HUD 和摇杆
	var want := Window.CONTENT_SCALE_ASPECT_KEEP
	if _window_is_portrait() or (_is_menu_state() and _window_is_taller_than_base()):
		want = Window.CONTENT_SCALE_ASPECT_EXPAND
	if win.content_scale_aspect != want:
		win.content_scale_aspect = want

func _menu_zoom_nodes() -> Array:
	var nodes: Array = []
	var center := overlay.get_node_or_null("Center")
	if center:
		nodes.append(center)
	if panel_bg:
		nodes.append(panel_bg)
	return nodes

func _reset_menu_zoom() -> void:
	menu_zoom = 1.0
	for n in _menu_zoom_nodes():
		(n as Control).scale = Vector2.ONE

func _apply_menu_zoom() -> void:
	_apply_stretch_for_state()
	# 拉伸方式改变后画面大小要等之后的画面更新才变，等两次画面更新再算放大倍数
	await get_tree().process_frame
	await get_tree().process_frame
	if panel_bg == null or not overlay.visible or not _is_menu_state():
		_reset_menu_zoom()
		return
	_reset_menu_zoom()
	# 第 9 轮：竖屏已单独排版并拉高面板，不再做横屏那套等比 scale，避免左右裁切
	if _window_is_portrait():
		return
	if not _window_is_taller_than_base():
		return
	var vp := get_viewport().get_visible_rect().size
	var bg := panel_bg.size
	if bg.x <= 0.0 or bg.y <= 0.0:
		return
	var z := minf((vp.x - MENU_ZOOM_MARGIN * 2.0) / bg.x, (vp.y - MENU_ZOOM_MARGIN * 2.0) / bg.y)
	z = clampf(z, 1.0, MENU_ZOOM_MAX)
	if z <= 1.001:
		return
	menu_zoom = z
	var pivot := vp * 0.5
	for n in _menu_zoom_nodes():
		var c := n as Control
		c.pivot_offset = pivot - c.position
		c.scale = Vector2(z, z)

func _on_viewport_size_changed() -> void:
	# 第 8 轮：面板显示时不在这里直接改拉伸方式。网页版在窗口大小变化的同时改拉伸方式，
	# 画面会按变化前的比例画出，竖屏 / 窄窗口的局外页面会被上下压小（例如横屏切回竖屏后的主页）。
	# 面板显示时交给 _sync_panel_bg，等之后的画面更新再改；没有面板时（战斗中）仍直接改回 keep。
	if overlay.visible and panel_bg != null:
		_sync_panel_bg()
	else:
		_apply_stretch_for_state()

func _sync_panel_bg() -> void:
	if panel_bg == null:
		return
	await get_tree().process_frame
	await get_tree().process_frame
	if _maybe_rebuild_menu_for_orientation():
		return
	_apply_menu_chrome_for_window()
	panel_bg.visible = overlay.visible
	_reset_menu_zoom()
	await _portrait_fill_panel_height()
	await get_tree().process_frame
	await get_tree().process_frame
	if _window_is_portrait() and _is_menu_state():
		# 竖屏：衬底已在 fill 里铺满；给内容面板加内边距感，不再用小灰底框
		pass
	else:
		var pad := Vector2(34, 14) if panel_compact else Vector2(34, 26)
		panel_bg.position = panel.global_position - pad
		panel_bg.size = panel.size + pad * 2.0
	_apply_menu_zoom()

# —— 第 9 轮：虚拟摇杆（仅触屏 / 曾出现触屏事件时显示；键盘 WASD 仍可用）——
func _build_joystick() -> void:
	var hud: CanvasLayer = get_node("HUD")
	joy_root = Control.new()
	joy_root.name = "VirtualJoystick"
	joy_root.visible = false
	joy_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	joy_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	joy_root.z_index = 30
	hud.add_child(joy_root)
	joy_base = _make_joy_disc(JOY_RADIUS, Color(0.12, 0.12, 0.16, 0.42), Color(1, 1, 1, 0.38))
	joy_knob = _make_joy_disc(JOY_KNOB_RADIUS, Color(0.9, 0.9, 0.94, 0.72), Color(1, 1, 1, 0.55))
	joy_root.add_child(joy_base)
	joy_root.add_child(joy_knob)
	_layout_joystick()

func _make_joy_disc(radius: float, fill: Color, border: Color) -> Panel:
	var p := Panel.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.custom_minimum_size = Vector2(radius * 2.0, radius * 2.0)
	p.size = p.custom_minimum_size
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(int(radius))
	p.add_theme_stylebox_override("panel", sb)
	return p

func _view_size() -> Vector2:
	var vs := get_viewport().get_visible_rect().size
	if vs.x <= 1.0 or vs.y <= 1.0:
		return canvas_size
	return vs

func _portrait_combat_layout() -> bool:
	return _window_is_portrait() and not _is_menu_state()

var _joy_layout_key: String = ""   # 上次布局时的画布尺寸与朝向；没变就不重排，避免按住时摇杆头被拉回中心

func _layout_joystick(force: bool = false) -> void:
	if joy_base == null or joy_knob == null:
		return
	# 只在画布尺寸或朝向变化时重算位置
	var key := "%s|%s" % [str(_view_size()), str(_portrait_combat_layout())]
	if not force and key == _joy_layout_key and joy_origin != Vector2.ZERO:
		return
	_joy_layout_key = key
	if _portrait_combat_layout():
		# 竖屏战斗：摇杆放在竞技场下方的空区，靠下、偏左，拇指容易够到，也不挡角色和怪物
		var vp := _view_size()
		var r := JOY_RADIUS * 1.25
		joy_origin = Vector2(JOY_PAD + r + 30.0, vp.y - JOY_PAD - r - 60.0)
	else:
		joy_origin = Vector2(JOY_PAD + JOY_RADIUS, canvas_size.y - JOY_PAD - JOY_RADIUS)
	joy_base.position = joy_origin - Vector2(JOY_RADIUS, JOY_RADIUS)
	# 重排后若仍在按住，按当前 joy_vector 恢复摇杆头偏移；否则回到中心
	if joy_touch_index >= 0:
		var knob_delta := joy_vector * (JOY_RADIUS - 4.0)
		joy_knob.position = joy_origin + knob_delta - Vector2(JOY_KNOB_RADIUS, JOY_KNOB_RADIUS)
	else:
		joy_knob.position = joy_origin - Vector2(JOY_KNOB_RADIUS, JOY_KNOB_RADIUS)

func _should_show_joystick() -> bool:
	if state != State.PLAYING:
		return false
	if DisplayServer.is_touchscreen_available():
		return true
	if OS.has_feature("mobile"):
		return true
	if OS.has_feature("web") and (_window_is_portrait() or _touch_input_seen):
		return true
	return _touch_input_seen

func _update_joystick_visibility() -> void:
	if joy_root == null:
		return
	var want := _should_show_joystick()
	joy_root.visible = want
	if want:
		_layout_joystick()
	else:
		_reset_joystick()

func _joy_hit(pos: Vector2) -> bool:
	# 左下角大热区，避免字母盒/缩放后点不准
	if _portrait_combat_layout():
		# 只在竞技场下方的空区响应，竞技场内的触摸不触发摇杆
		var vp := _view_size()
		return pos.y >= canvas_size.y + 8.0 and pos.y <= vp.y and pos.x <= vp.x * 0.7
	if pos.x <= canvas_size.x * 0.5 and pos.y >= canvas_size.y * 0.55:
		return true
	return pos.distance_to(joy_origin) <= JOY_RADIUS * 1.8

func _joy_set_from_pos(pos: Vector2) -> void:
	var delta := pos - joy_origin
	var max_len := JOY_RADIUS - 4.0
	if delta.length() > max_len:
		delta = delta.normalized() * max_len
	joy_knob.position = joy_origin + delta - Vector2(JOY_KNOB_RADIUS, JOY_KNOB_RADIUS)
	joy_vector = delta / max_len
	if joy_vector.length() > 0.001:
		joy_vector = joy_vector.normalized() * clampf(joy_vector.length(), 0.0, 1.0)

func _reset_joystick() -> void:
	joy_touch_index = -1
	joy_vector = Vector2.ZERO
	if joy_knob != null and joy_origin != Vector2.ZERO:
		joy_knob.position = joy_origin - Vector2(JOY_KNOB_RADIUS, JOY_KNOB_RADIUS)

# 当前属性 → 选了这个强化之后的属性（只用于显示）
func _upgrade_preview(u: Dictionary) -> String:
	return str(UpgradeRulesLib.preview_text(player, u))

func _show_upgrade() -> void:
	_reset_joystick()
	_update_joystick_visibility()
	current_choices = pick_choices()
	_set_menu_backdrop(false)
	overlay.visible = true
	_panel_colors(Color(0.16, 0.12, 0.1))
	title_label.text = "%s 已清除" % str(ConfigDB.floors[floor_index].name)
	title_label.add_theme_font_size_override("font_size", 32)
	var nxt: Dictionary = ConfigDB.floors[mini(floor_index + 1, ConfigDB.floors.size() - 1)]
	body_label.text = "选择一个强化，然后进入%s" % str(nxt.name)
	body_label.add_theme_font_size_override("font_size", 17)
	_clear_extra()
	extra_box.visible = true
	var block := VBoxContainer.new()
	block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	block.add_theme_constant_override("separation", 4)
	var cap := _mk_label("已选强化", 15, Color(0.4, 0.35, 0.32))
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	block.add_child(cap)
	block.add_child(_upgrade_icons_row(picked_upgrades))
	extra_box.add_child(block)
	note_label.text = "点击选项卡，或按数字键 1 / 2 / 3。建议数值仍是暂定。\n移速低于 270 给完整 +15；达到或超过后，新拿到的只保留 30%。"
	note_label.add_theme_font_size_override("font_size", 13)
	_set_buttons("")
	choices_box.visible = true
	choices_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for c in choices_box.get_children():
		c.queue_free()
	for i in range(current_choices.size()):
		var u: Dictionary = current_choices[i]
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 108)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.focus_mode = Control.FOCUS_NONE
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
		row.add_theme_constant_override("separation", 16)
		btn.add_child(row)

		var key_panel := PanelContainer.new()
		key_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		key_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		key_panel.custom_minimum_size = Vector2(40, 40)
		var ksb := StyleBoxFlat.new()
		ksb.bg_color = Color(0.25, 0.22, 0.28)
		ksb.set_corner_radius_all(6)
		key_panel.add_theme_stylebox_override("panel", ksb)
		var key := _mk_label(str(i + 1), 24, Color.WHITE)
		key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		key_panel.add_child(key)
		row.add_child(key_panel)

		var icon := TextureRect.new()
		if u.has("icon"):
			icon.texture = _tex(str(u.icon))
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
		var name_row := HBoxContainer.new()
		name_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		name_row.add_theme_constant_override("separation", 10)
		texts.add_child(name_row)
		var nm := _mk_label(str(u.name), 22, Color(0.15, 0.1, 0.08))
		name_row.add_child(nm)
		if u.has("category"):
			var cat := PanelContainer.new()
			cat.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cat.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			cat.add_theme_stylebox_override("panel", _chip_style(Color(0.3, 0.42, 0.6), Color(0.25, 0.35, 0.52)))
			cat.add_child(_mk_label(str(u.category), 13, Color.WHITE))
			name_row.add_child(cat)
		if u.has("weight"):
			name_row.add_child(_mk_label("权重 %d" % int(round(float(u.weight))), 13, Color(0.45, 0.38, 0.3)))
		var owned := 0
		for pu in picked_upgrades:
			if str(pu.id) == str(u.id):
				owned += 1
		if owned > 0:
			name_row.add_child(_mk_label("已选 ×%d" % owned, 14, Color(0.55, 0.4, 0.2)))
		var desc_l := _mk_label(str(u.desc), 16, Color(0.3, 0.25, 0.21))
		desc_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.add_child(desc_l)
		var prev := _upgrade_preview(u)
		if prev != "":
			var pv := _mk_label(prev, 15, Color(0.12, 0.42, 0.2))
			pv.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			pv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			texts.add_child(pv)

		choices_box.add_child(btn)
	_sync_panel_bg()

func _fmt_time(t: float) -> String:
	var s := int(t)
	return "%d 分 %02d 秒" % [s / 60, s % 60] if s >= 60 else "%d 秒" % s

func _show_end(win: bool) -> void:
	_reset_joystick()
	_update_joystick_visibility()
	_set_menu_backdrop(false)
	overlay.visible = true
	_panel_colors(Color(0.55, 0.38, 0.08) if win else Color(0.6, 0.15, 0.12))
	title_label.text = "通关！" if win else "本局失败"
	title_label.add_theme_font_size_override("font_size", 40)
	body_label.text = ("你打上了第 %d 层，完成了爬塔。" % ConfigDB.floors.size()) if win else ("你倒在了%s。" % str(ConfigDB.floors[floor_index].name))
	body_label.add_theme_font_size_override("font_size", 17)
	_clear_extra()
	extra_box.visible = true
	extra_box.add_child(HSeparator.new())
	var reached := ConfigDB.floors.size() if win else floor_index + 1
	var lines: Array = [
		"到达：第 %d / %d 层" % [reached, ConfigDB.floors.size()],
		"击败：%d" % kills,
		"用时：%s" % _fmt_time(run_time),
	]
	if win:
		lines.append("剩余生命：%d" % maxi(0, int(ceil(player.hp))))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 6)
	for line in lines:
		var lab := _mk_label(str(line), 16, Color(0.22, 0.18, 0.16))
		lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(lab)
	extra_box.add_child(grid)
	var block := VBoxContainer.new()
	block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	block.add_theme_constant_override("separation", 4)
	var cap := _mk_label("本局强化", 15, Color(0.4, 0.35, 0.32))
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	block.add_child(cap)
	block.add_child(_upgrade_icons_row(picked_upgrades))
	extra_box.add_child(block)
	note_label.text = "按 返回主页 或 Enter 回到主页"
	note_label.add_theme_font_size_override("font_size", 13)
	choices_box.visible = false
	_set_buttons("返回主页")
	_sync_panel_bg()

func _on_primary_pressed() -> void:
	match state:
		State.HOME:
			start_run()
		State.DECK:
			_confirm_deck()
		State.COLLECTION:
			Sfx.play("ui_click")
			_show_home()
		State.GAMEOVER, State.VICTORY:
			Sfx.play("ui_click")
			_show_home()
		_:
			start_run()

# 截图验证用：-- --goto-floor=3 直接跳到指定层（只影响带该参数启动的情况）
func _check_debug_args() -> void:
	if _debug_checked:
		return
	_debug_checked = true
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--goto-floor="):
			var n := int(arg.get_slice("=", 1))
			if player.is_empty():
				start_run()
			start_floor(clampi(n - 1, 0, ConfigDB.floors.size() - 1))

func get_debug_state() -> Dictionary:
	var state_name := "UNKNOWN"
	match state:
		State.HOME: state_name = "HOME"
		State.DECK: state_name = "DECK"
		State.COLLECTION: state_name = "COLLECTION"
		State.PLAYING: state_name = "PLAYING"
		State.UPGRADE: state_name = "UPGRADE"
		State.GAMEOVER: state_name = "GAMEOVER"
		State.VICTORY: state_name = "VICTORY"
	var deck_ids: Array = []
	for u in run_deck:
		deck_ids.append(str(u.get("id", "")))
	return {
		"state": state_name,
		"floor": floor_index + 1,
		"totalFloors": ConfigDB.floors.size(),
		"remaining": remaining_monsters() if not player.is_empty() else null,
		"hp": player.get("hp", null),
		"maxHp": player.get("max_hp", null),
		"optionalIds": saved_optional_ids.duplicate(),
		"runDeck": deck_ids,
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
	elif state == State.HOME and autoplay_timer > 0.5:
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

func _shot_title() -> void:
	await get_tree().create_timer(0.8).timeout
	await _maybe_shot("00_title")

func _debug_hurt() -> void:
	# 截图验证用：跳到 Boss 层并把生命降到低血量，观察低血量提示
	await get_tree().create_timer(0.6).timeout
	if player.is_empty():
		start_run()
	start_floor(2)
	player.hp = player.max_hp * 0.25
