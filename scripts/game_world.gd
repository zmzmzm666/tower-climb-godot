extends Node2D
## 俯视角爬塔：玩法对齐 HTML 白模。配置来自 ConfigDB（data/*.json）。

const UpgradeRulesLib = preload("res://scripts/core/upgrade_rules.gd")
const FloorRulesLib = preload("res://scripts/core/floor_rules.gd")
const RewardRulesLib = preload("res://scripts/core/reward_rules.gd")
const TowerUI = preload("res://scripts/ui/skin.gd")
const CardFace = preload("res://scripts/ui/card_face.gd")
const TowerView = preload("res://scripts/ui/tower_view.gd")
var tower_view: Control

enum State { HOME, DECK, COLLECTION, PLAYING, UPGRADE, GAMEOVER, VICTORY, PAUSED, CHALLENGE }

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
const JOY_RADIUS := 120.0
const JOY_KNOB_RADIUS := 52.0
const JOY_DEADZONE := 0.18
const JOY_PAD := 26.0
var pause_btn: Button
var settings_btn: Button
var settings_root: Control
var pick_root: Control
var pause_root: Control
const PLAY_SAVE_PATH := "user://play_settings.json"
const PLAY_SAVE_VERSION := 2
var fire_mode: String = "manual"
var fire_trigger: String = "hold"
var fire_toggle_on: bool = false
var fire_hold_armed: bool = false
var skill_binds: Dictionary = {"charge": "auto", "flow": "auto"}
var debug_aim_angle = null
var debug_force_fire: bool = false
var pending_pick: int = -1
var rest_bought: bool = false
var upgrade_notice: String = ""
var choice_buttons: Array = []
var upgrade_boss_mul: float = 1.0
var _next_eid: int = 1
var _charge_overlaps: Dictionary = {}
var floor_spawns: Array = []
var reward_misses: int = 0
var reward_pity_pending: bool = false
var reward_this_floor: bool = false
var challenge_time: bool = false
var challenge_nodamage: bool = false
var challenge_time_on: bool = false
var challenge_hp_on: bool = false
var challenge_hurt: bool = false
var challenge_timeout: bool = false
var reward_picks_left: int = 0
var reward_pick_index: int = 0
var reward_pick_total: int = 0
var challenge_root: Control
var reward_debug: int = -1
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
	# 场地比窗口大。镜头只露出一块，不把地图外的空白画进来。
	var aw := float(ConfigDB.settings.get("arenaWidth", 0))
	var ah := float(ConfigDB.settings.get("arenaHeight", 0))
	if aw > 0.0 and ah > 0.0:
		arena_size = Vector2(aw, ah)
	else:
		arena_size = Vector2(canvas_size.x, canvas_size.y - hud_height)
	_build_ui_styles()
	_build_hud()
	_build_extra_box()
	_build_joystick()
	_build_pause_button()
	_load_play_settings()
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
	# 摇杆跟着手指出现：按下的位置就是摇杆中心。默认开启触摸模拟鼠标时只处理鼠标事件。
	if state != State.PLAYING:
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_touch_input_seen = true
	var emulate := bool(ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true))
	if event is InputEventScreenTouch:
		if emulate:
			return
		var st := event as InputEventScreenTouch
		if st.pressed:
			if joy_touch_index < 0:
				_begin_float_joy(st.position, st.index)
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
		var from_touch := mb.device == InputEvent.DEVICE_ID_EMULATION
		if from_touch:
			if mb.pressed:
				if joy_touch_index < 0:
					_begin_float_joy(mb.position, 1000)
			elif joy_touch_index == 1000:
				_reset_joystick()
				get_viewport().set_input_as_handled()
		elif _using_manual_fire():
			if _pointer_over_ui_at(mb.position):
				if not mb.pressed:
					fire_hold_armed = false
				return
			_handle_manual_fire_button(mb.pressed)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and joy_touch_index == 1000 and (event as InputEventMouseMotion).device == InputEvent.DEVICE_ID_EMULATION:
		var mm := event as InputEventMouseMotion
		if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_joy_set_from_pos(mm.position)
			get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k: int = event.keycode
		if state == State.UPGRADE and k >= KEY_1 and k <= KEY_9:
			choose_upgrade(k - KEY_1)
		elif state == State.UPGRADE and (k == KEY_ENTER or k == KEY_KP_ENTER):
			confirm_next_floor()
		elif state == State.CHALLENGE and (k == KEY_ENTER or k == KEY_KP_ENTER or k == KEY_SPACE):
			confirm_challenge()
		elif state == State.PLAYING and (k == KEY_P or k == KEY_ESCAPE):
			_open_pause()
		elif state == State.PLAYING and (k == KEY_SHIFT or k == KEY_SPACE):
			_try_bound_skills(k)
		elif state == State.PAUSED and (k == KEY_P or k == KEY_ESCAPE or k == KEY_ENTER):
			_close_pause()
		elif k == KEY_M:
			_toggle_mute()
		elif (k == KEY_ENTER or k == KEY_SPACE or k == KEY_KP_ENTER) and (state == State.HOME or state == State.DECK or state == State.COLLECTION or state == State.GAMEOVER or state == State.VICTORY):
			if settings_root != null and settings_root.visible:
				_close_settings()
			else:
				_on_primary_pressed()

# 地图比窗口大。横屏镜头保持原来整屏能看到的那一块世界（缩放 1），跟随角色。
# 竖屏不再额外拉近，能塞进屏幕的地图尽量都显示。两种朝向都夹在地图内，不露出地图外。
const PORTRAIT_CAM_ZOOM := 1.0
var _cam_follow: bool = false
var _cam_scale: float = 1.0
var _cam_pos: Vector2 = Vector2.ZERO   # 镜头左上角对应的竞技场坐标（竞技场坐标从 HUD 下方开始）

func _inner_rect() -> Rect2:
	# 外圈一格墙的内侧。角色、怪物和子弹都停在这条边上。
	return Rect2(TILE, TILE, arena_size.x - TILE * 2.0, arena_size.y - TILE * 2.0)

func _clamp_center(pos: Vector2, radius: float) -> Vector2:
	var area := _inner_rect()
	return Vector2(
		clampf(pos.x, area.position.x + radius, area.end.x - radius),
		clampf(pos.y, area.position.y + radius, area.end.y - radius)
	)

func _player_move_limits() -> Rect2:
	var rad: float = float(player.get("radius", 16.0))
	var area := _inner_rect()
	var lo := area.position + Vector2(rad, rad)
	var hi := area.end - Vector2(rad, rad)
	return Rect2(lo, hi - lo)

func _update_portrait_camera() -> void:
	_cam_follow = false
	_cam_scale = 1.0
	_cam_pos = Vector2.ZERO
	if player.is_empty():
		return
	var vp := _view_size()
	var area := Vector2(vp.x, maxf(1.0, vp.y - hud_height))
	if area.x <= 1.0 or arena_size.x <= 1.0 or arena_size.y <= 1.0:
		return
	var s := 1.0
	if _portrait_combat_layout():
		s = maxf(area.x / arena_size.x, area.y / arena_size.y) * PORTRAIT_CAM_ZOOM
	var vis := area / s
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

func _screen_to_world(p: Vector2) -> Vector2:
	if _cam_follow:
		return (p - Vector2(0, hud_height)) / maxf(_cam_scale, 0.001) + _cam_pos
	return p - Vector2(0, hud_height)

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
	_draw_card_auras()
	# attack range：自动开火时画出索敌圈；手动开火瞄准鼠标，不画这个圈。
	if (state == State.PLAYING or state == State.UPGRADE) and not _using_manual_fire():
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
			var tint: Color = fx.get("color", Color(1, 0.45, 0.35))
			tint.a = a
			draw_circle(fx.pos, fx.radius, tint)
			var progress: float = 1.0 - fx.time / fx.max_time
			draw_arc(fx.pos, fx.radius * (1.0 + 0.15 * progress), 0, TAU, 48, Color(1, 0.95, 0.75, a + 0.35), 4.0)
			# 只有子弹爆破带有独立色，保留 Boss 震击的轮廓。
			if fx.has("color"):
				var front: float = fx.radius * sqrt(progress)
				draw_arc(fx.pos, front, 0, TAU, 32, Color(TowerUI.GOLD, a), 6.0)
				for i in 12:
					var ray := Vector2.from_angle(i * TAU / 12.0 + 0.2)
					draw_line(fx.pos + ray * front * 0.76, fx.pos + ray * (front + 5 + i % 3 * 4), Color(TowerUI.TEXT, a * 1.7), 2)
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
	# projectiles: player bolts are gold, enemy bolts are blue, both fly straight
	for p in projectiles:
		var dir: Vector2 = p.vel.normalized()
		var tail: Vector2 = p.pos - dir * 22.0
		var enemy_shot := str(p.get("team", "player")) == "enemy"
		var tail_col := Color(0.35, 0.75, 1.0, 0.55) if enemy_shot else Color(1.0, 0.75, 0.2, 0.55)
		var core_col := Color(0.75, 0.95, 1.0, 0.95) if enemy_shot else Color(1.0, 0.95, 0.55, 0.95)
		var head_col := Color(0.85, 0.95, 1.0) if enemy_shot else Color(1.0, 0.98, 0.85)
		if not enemy_shot:
			if p.get("pierce", false):
				tail -= dir * 16.0
				tail_col = Color("#d875ffad")
				core_col = Color("#ffe4fa")
			elif int(p.get("max_bounces", 0)) > 0:
				tail_col = Color("#ff8c44bc")
				draw_arc(p.pos, 9.0, dir.angle() - 1.4, dir.angle() + 1.4, 12, TowerUI.GOLD, 2)
			if int(p.get("splits_left", 0)) > 0:
				for side in [-1, 1]:
					draw_line(p.pos, tail + dir.orthogonal() * side * 8.0, Color(TowerUI.MINT, 0.7), 2)
		draw_line(tail, p.pos, tail_col, 6.0)
		draw_line(tail + dir * 6.0, p.pos, core_col, 4.0)
		draw_circle(p.pos, 5.0, head_col)
		draw_arc(p.pos, 6.0, 0, TAU, 16, Color(0.2, 0.45, 0.85) if enemy_shot else Color(0.85, 0.5, 0.1), 1.5)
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
		if float(player.get("charge_t", 0.0)) > 0.0:
			var cdir := Vector2.from_angle(float(player.charge_dir))
			draw_line(player.pos + cdir * 16.0, player.pos + cdir * 42.0, TowerUI.GOLD, 5.0)
			draw_arc(player.pos, 33.0, cdir.angle() - 1.2, cdir.angle() + 1.2, 20, TowerUI.TEXT, 3.0)
			draw_arc(player.pos, float(player.radius) + 10.0, 0, TAU, 24, Color(1.0, 0.65, 0.15, 0.9), 3.0)
		if float(player.get("fate_freeze", 0.0)) > 0.0:
			var banner_text := "将大局逆转吧"
			var banner_pos: Vector2 = player.pos + Vector2(-78, -float(player.radius) - 36)
			draw_string_outline(_ui_font, banner_pos, banner_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, 6, Color(0.05, 0.04, 0.08, 0.9))
			draw_string(_ui_font, banner_pos, banner_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(1.0, 0.92, 0.45))
		_draw_charge_bar()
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

## 只读现有倒计时，暂停时光效也停下，不消耗战斗随机数。
func _draw_card_auras() -> void:
	var center: Vector2 = player.pos
	var flow := float(player.get("flow_t", 0.0))
	if flow > 0.0:
		var fade := minf(1.0, flow * 4.0)
		draw_rect(Rect2(Vector2.ZERO, arena_size), Color(0.18, 0.45, 1.0, 0.18 * fade))
		draw_arc(center, 62, 0, TAU, 64, Color("#77d7ff", 0.46 * fade), 2)
		for i in 12:
			var ray := Vector2.from_angle(i * TAU / 12.0)
			draw_line(center + ray * (50 if i % 3 == 0 else 56), center + ray * 61, Color("#9deaff", 0.85 * fade), 2)
		draw_arc(center, 66, -flow * PI, -flow * PI + 1.2, 24, Color("#dcffff", fade), 3)
	var charge := float(player.get("charge_t", 0.0))
	if charge > 0.0:
		var dir := Vector2.from_angle(float(player.charge_dir))
		for i in range(-3, 4):
			var origin := center + dir.orthogonal() * i * 7.0
			var length := 78.0 - absf(i) * 11.0 + sin(charge * 28 + i * 7) * 9.0
			draw_line(origin, origin - dir * length, Color("#ff761852"), 6)
			draw_line(origin, origin - dir * length * 0.85, Color("#ffde83cf"), 2)
	var freeze := float(player.get("fate_freeze", 0.0))
	var fortune := freeze + float(player.get("fate_buff_t", 0.0))
	if fortune > 0.0:
		var radius := 42.0 + 3.0 * sin(fortune * 8)
		draw_circle(center, radius, Color("#bd58ff42"))
		for i in 6:
			var angle := fortune * 1.8 + i * TAU / 6.0
			draw_arc(center, radius, angle, angle + 0.78, 12, Color("#eaa1ff"), 3)
			draw_circle(center + Vector2.from_angle(angle) * radius, 3, TowerUI.GOLD)
		if freeze > 0.0:
			draw_texture_rect(_tex("res://assets/cards/fate.svg"), Rect2(center - Vector2(32, 132), Vector2(64, 64)), false)

func _draw_banner() -> void:
	var mt: float = float(banner.get("max_time", 2.4))
	var t: float = float(banner.time)
	var a: float = min(1.0, t / 0.5) * min(1.0, (mt - t) / 0.25)
	var cx: float = arena_size.x * 0.5
	var bt := ("第 %d 层" % (floor_index + 1)) + ("  ·  " + str(banner.text) if str(banner.text) != "" else "")
	var hint := str(banner.get("hint", ""))
	var comp: Array = banner.get("comp", [])
	var bw: float = _ui_font.get_string_size(bt, HORIZONTAL_ALIGNMENT_LEFT, -1, 38).x
	var hw: float = _ui_font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x if hint != "" else 0.0
	var cw: float = 0.0
	for c in comp:
		cw += 34.0 + _ui_font.get_string_size(str(c.text), HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 18.0
	var box_w: float = maxf(maxf(bw, hw), cw) + 64.0
	var box_h: float = 118.0 if hint != "" or not comp.is_empty() else 64.0
	var top: float = 12.0 - (1.0 - a) * 8.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(TowerUI.INK, 0.88 * a)
	sb.border_color = Color(TowerUI.GOLD, 0.85 * a)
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
	var cfg: Dictionary = e.get("slam_cfg", {})
	if cfg.is_empty():
		cfg = ConfigDB.boss.slam
	var center: Vector2 = e.pos
	if bool(e.slam.get("locked", false)):
		center = Vector2(float(e.slam.x), float(e.slam.y))
	var total: float = maxf(0.01, float(cfg.telegraphTime))
	var prog: float = clampf(1.0 - float(e.slam.timer) / total, 0.0, 1.0)
	var r: float = float(cfg.radius)
	var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() / (90.0 if prog > 0.7 else 160.0))
	draw_circle(center, r, Color(1, 0.2, 0.15, 0.16 + 0.2 * prog))
	# 由内向外填充的圆，表示离震击还有多久
	draw_circle(center, r * prog, Color(1, 0.3, 0.2, 0.22 + 0.12 * pulse))
	draw_arc(center, r, 0, TAU, 72, Color(1, 0.15, 0.1, 0.85 + 0.15 * pulse), 5.0)
	# 外圈倒计时弧
	draw_arc(center, r + 8.0, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - prog), 72, Color(1, 0.9, 0.5, 0.95), 4.0)
	# 斜纹提示
	for i in range(8):
		var ang: float = TAU * i / 8.0 + PI / 8.0
		var p1: Vector2 = center + Vector2.from_angle(ang) * (r - 14.0)
		var p2: Vector2 = center + Vector2.from_angle(ang) * (r - 2.0)
		draw_line(p1, p2, Color(1, 0.85, 0.6, 0.8), 3.0)
	var inside: bool = player.pos.distance_to(center) <= r + player.radius
	var warn := str(cfg.get("warningText", "震击"))
	var txt := warn + " %.1f" % maxf(0.0, float(e.slam.timer))
	var fs := 22
	var tw: float = _ui_font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var tp := Vector2(center.x - tw * 0.5, center.y - r - 16.0)
	if tp.y < 26.0:
		tp.y = center.y + r + 30.0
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
		var boss_base: Dictionary = _kind_base(str(e.kind))
		return _col(boss_base.get("markerColor", "#f23333"), Color(0.95, 0.2, 0.2))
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
	# 边界：一圈石墙。移动和子弹都停在这圈墙的内侧。
	for cx in range(cols):
		for cy in range(rows):
			if cx == 0 or cy == 0 or cx == cols - 1 or cy == rows - 1:
				var wt: Texture2D = wall_tex_alt if ((cx + cy) % 4 == 0) else wall_tex
				draw_texture_rect(wt, Rect2(cx * TILE, cy * TILE, TILE, TILE), false, wtint)
	# 房间内侧阴影，强调边界
	var inner := Rect2(TILE, TILE, arena_size.x - TILE * 2.0, arena_size.y - TILE * 2.0)
	draw_rect(inner, Color(0, 0, 0, 0.35), false, 3.0)

func _kind_base(kind: String) -> Dictionary:
	if kind == "boss":
		return ConfigDB.boss
	if kind == "boss_ranged":
		return ConfigDB.boss_ranged
	return ConfigDB.enemies.get(kind, {})

func _floor_composition(f: Dictionary) -> Array:
	var out: Array = []
	var spawns: Array = floor_spawns if not floor_spawns.is_empty() else f.spawns
	for s in spawns:
		var kind := str(s.type)
		var base: Dictionary = _kind_base(kind)
		out.append({"sprite": str(base.get("sprite", "")), "text": "%s ×%d" % [str(base.get("name", kind)), int(s.count)], "color": _col(base.get("markerColor", "#ffffff"), Color.WHITE).lightened(0.2)})
	return out

func _tex(path: String) -> Texture2D:
	if _tex_cache.has(path):
		return _tex_cache[path]
	var t: Texture2D = load(path)
	_tex_cache[path] = t
	return t

func start_run() -> void:
	_close_settings()
	player = _new_player()
	picked_upgrades.clear()
	_reset_skill_binds()
	_clear_fire_state()
	run_deck = _build_run_deck()
	floor_index = 0
	run_time = 0.0
	kills = 0
	reward_misses = 0
	reward_pity_pending = false
	reward_this_floor = false
	_reset_challenge_flags()
	reward_picks_left = 0
	reward_pick_index = 0
	reward_pick_total = 0
	floor_spawns = []
	Sfx.play("ui_click")
	prepare_floor(0)

func prepare_floor(idx: int) -> void:
	floor_index = idx
	var f: Dictionary = ConfigDB.floors[floor_index]
	floor_spawns = FloorRulesLib.roll_spawns(f, ConfigDB.enemies, ConfigDB.settings)
	var is_boss := bool(f.get("isBoss", false))
	var unit := randf()
	if reward_debug == 0:
		unit = 1.0
	elif reward_debug == 1 and not is_boss:
		unit = 0.0
	var rolled: Dictionary = RewardRulesLib.roll_floor(is_boss, reward_misses, reward_pity_pending, ConfigDB.settings, unit)
	reward_misses = int(rolled.misses)
	reward_pity_pending = bool(rolled.pity_pending)
	reward_this_floor = bool(rolled.appeared)
	_reset_challenge_flags()
	if reward_this_floor:
		_present_challenge()
	else:
		start_floor(idx)

func start_floor(idx: int) -> void:
	_set_menu_backdrop(false)
	_set_panel_compact(false)
	var reuse := (not floor_spawns.is_empty()) and floor_index == idx
	floor_index = idx
	if not reuse:
		floor_spawns = FloorRulesLib.roll_spawns(ConfigDB.floors[floor_index], ConfigDB.enemies, ConfigDB.settings)
		reward_this_floor = false
		_reset_challenge_flags()
	enemies.clear()
	projectiles.clear()
	effects.clear()
	spawn_markers.clear()
	floor_time = 0.0
	var f: Dictionary = ConfigDB.floors[floor_index]
	var bosses: Array = []
	var normal: Array = []
	for s in floor_spawns:
		for _i in range(int(s.count)):
			var kind := str(s.type)
			if kind == "boss" or kind == "boss_ranged":
				bosses.append(kind)
			else:
				normal.append(kind)
	normal.shuffle()
	spawn_queue = bosses.duplicate()
	spawn_queue.append_array(normal)
	total_this_floor = spawn_queue.size()
	player.boss_kills_floor = 0
	spawn_timer = 0.6
	var bt := float(ConfigDB.settings.get("floorBannerTime", 2.4))
	var banner_title := "Boss" if bool(f.get("isBoss", false)) else ""
	banner = {"text": banner_title, "hint": str(f.get("hint", "")), "comp": _floor_composition(f), "time": bt, "max_time": bt}
	_arm_floor_charge()
	_arm_floor_flow()
	_hide_pick_screen()
	_hide_challenge_screen()
	_close_pause()
	_clear_fire_state()
	_drop_unheld_binds()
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
		"slots": [],
		"cores": int(ConfigDB.settings.get("coreStart", 0)),
		"boss_kills_floor": 0,
		"spec_max_times": int(ConfigDB.settings.get("specMaxTimes", 2)),
		"charge_t": 0.0,
		"charge_cd": 0.0,
		"charge_dir": 0.0,
		"charge_speed": 0.0,
		"charge_accel": 0.0,
		"flow_t": 0.0,
		"flow_cd": 0.0,
		"fate_freeze": 0.0,
		"fate_buff_t": 0.0,
		"temp_hp": 0.0,
	}

func remaining_monsters() -> int:
	return spawn_queue.size() + enemies.size()

func _update_playing(dt: float) -> void:
	if float(player.get("fate_freeze", 0.0)) > 0.0:
		player.fate_freeze = float(player.fate_freeze) - dt
		if float(player.fate_freeze) <= 0.0:
			_revive_from_fate()
		return
	_update_player(dt)
	_update_spawning(dt)
	_update_enemies(dt)
	_update_projectiles(dt)
	if not banner.is_empty():
		banner.time -= dt
		if banner.time <= 0.0:
			banner = {}
	if player.hp <= 0.0:
		if _begin_fate():
			return
		_on_player_dead()
		return
	_update_challenge_timeout()
	if spawn_queue.is_empty() and enemies.is_empty():
		_on_floor_cleared()

func _move_input() -> Vector2:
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
	if autoplay and state == State.PLAYING and not enemies.is_empty():
		var nearest = enemies[0]
		var best: float = player.pos.distance_to(nearest.pos)
		for e in enemies:
			if e.hp <= 0.0:
				continue
			var d: float = player.pos.distance_to(e.pos)
			if d < best:
				best = d
				nearest = e
		var away: Vector2 = player.pos - nearest.pos
		if away.length() > 1.0:
			away = away.normalized()
			dx = away.x
			dy = away.y
		var inner := _inner_rect()
		if player.pos.x < inner.position.x + 90.0:
			dx = 1.0
		if player.pos.x > inner.end.x - 90.0:
			dx = -1.0
		if player.pos.y < inner.position.y + 90.0:
			dy = 1.0
		if player.pos.y > inner.end.y - 90.0:
			dy = -1.0
	return Vector2(dx, dy)

func _effect_stacks(id: String) -> int:
	if player.is_empty() or not (player.get("slots") is Array):
		return 0
	for s in player.slots:
		if str(s.get("id", "")) == id and str(s.get("card_type", "")) == "effect":
			return int(s.get("stacks", 1))
	return 0

func _charge_stat(key: String, fallback: float) -> float:
	var card := _upgrade_by_id("charge")
	var raw = card.get(key, fallback)
	if raw is Array:
		var stacks := maxi(1, _effect_stacks("charge"))
		var idx := clampi(stacks - 1, 0, raw.size() - 1)
		return float(raw[idx])
	return float(raw)

func _arm_floor_charge() -> void:
	if player.is_empty() or _effect_stacks("charge") <= 0:
		return
	player.charge_t = 0.0
	player.charge_cd = _scaled_cd(_charge_stat("cooldown", 12.0))
	player.charge_accel = 0.0
	_charge_overlaps.clear()

func _try_start_charge() -> void:
	if state != State.PLAYING or _effect_stacks("charge") <= 0:
		return
	if float(player.get("charge_t", 0.0)) > 0.0 or float(player.get("charge_cd", 0.0)) > 0.0:
		return
	var card := _upgrade_by_id("charge")
	player.charge_t = _charge_stat("duration", 3.0)
	player.charge_cd = _scaled_cd(_charge_stat("cooldown", 12.0))
	player.charge_speed = UpgradeRulesLib.charge_start_speed(float(player.move_speed), float(card.get("speedSub", 100.0)), float(card.get("minSpeed", 100.0)))
	player.charge_dir = float(player.facing)
	player.charge_accel = 0.0
	_charge_overlaps.clear()
	Sfx.play("attack")

func _update_charge(dt: float, wish: Vector2) -> void:
	var card := _upgrade_by_id("charge")
	var turn := deg_to_rad(_charge_stat("turnRate", 90.0)) * dt
	if wish.length() > 0.2:
		var diff := wrapf(wish.angle() - float(player.charge_dir), -PI, PI)
		player.charge_dir = float(player.charge_dir) + clampf(diff, -turn, turn)
	player.facing = float(player.charge_dir)
	player.face_left = cos(float(player.facing)) < -0.05
	player.charge_accel = float(player.charge_accel) + dt
	var step := _charge_stat("accelInterval", 0.2)
	var mul := _charge_stat("speedMul", 1.1)
	while float(player.charge_accel) >= step:
		player.charge_accel = float(player.charge_accel) - step
		player.charge_speed = float(player.charge_speed) * mul
	var dir := Vector2.from_angle(float(player.charge_dir))
	var rad := float(player.radius)
	var area := _inner_rect()
	var next: Vector2 = player.pos + dir * float(player.charge_speed) * dt
	var hit_x := next.x < area.position.x + rad or next.x > area.end.x - rad
	var hit_y := next.y < area.position.y + rad or next.y > area.end.y - rad
	if hit_x:
		dir.x = -dir.x
	if hit_y:
		dir.y = -dir.y
	if hit_x or hit_y:
		player.charge_dir = dir.angle()
		player.facing = float(player.charge_dir)
		player.face_left = cos(float(player.facing)) < -0.05
		next = player.pos + dir * float(player.charge_speed) * dt
	player.pos = _clamp_center(next, rad)
	_resolve_charge_hits(card)
	player.charge_t = float(player.charge_t) - dt
	if float(player.charge_t) <= 0.0:
		player.charge_t = 0.0
		_end_charge(card)

func _resolve_charge_hits(card: Dictionary) -> void:
	var now := {}
	for e in enemies:
		if e.hp <= 0.0:
			continue
		if player.pos.distance_to(e.pos) > float(player.radius) + float(e.radius):
			continue
		now[int(e.eid)] = true
		if _charge_overlaps.has(int(e.eid)):
			continue
		e.contact_timer = float(e.contact_interval)
		var killed := _apply_charge_damage(e)
		if not killed:
			player.charge_dir = float(player.charge_dir) + PI
			var away := Vector2.from_angle(float(player.charge_dir))
			player.pos = e.pos + away * (float(e.radius) + float(player.radius) + 4.0)
			player.pos = _clamp_center(player.pos, float(player.radius))
			player.facing = float(player.charge_dir)
		Sfx.play("hit")
	_charge_overlaps = now

func _apply_charge_damage(e: Dictionary) -> bool:
	var ratio := _charge_stat("hitDamageRatio", 0.6)
	if float(player.hp) > float(e.hp):
		e.hp = 0.0
		effects.append({"type": "text", "pos": e.pos + Vector2(-8, -float(e.radius) - 12), "text": "击杀", "color": Color(1, 0.85, 0.4), "time": 0.6, "size": 18})
		return true
	var dmg := float(player.hp) * ratio
	e.hp -= dmg
	e.flash = float(ConfigDB.settings.get("hitFlashTime", 0.12))
	effects.append({"type": "text", "pos": e.pos + Vector2(-8, -float(e.radius) - 12), "text": str(int(round(dmg))), "color": Color(1, 0.7, 0.35), "time": 0.6, "size": 16})
	return false

func _end_charge(card: Dictionary) -> void:
	var radius := _charge_stat("endRadius", 250.0)
	_charge_overlaps.clear()
	for e in enemies:
		if e.hp <= 0.0:
			continue
		var delta: Vector2 = e.pos - player.pos
		if delta.length() > radius:
			continue
		_apply_charge_damage(e)
		if e.hp <= 0.0:
			continue
		if delta.length() < 1.0:
			delta = Vector2.RIGHT
		e.pos = _clamp_center(e.pos + delta.normalized() * _charge_stat("knockDistance", 150.0), float(e.radius))
	effects.append({"type": "ring", "pos": player.pos, "radius": radius, "time": 0.28, "max_time": 0.28})

func _cycle_ratio() -> float:
	var stacks := _effect_stacks("cycle")
	if stacks <= 0:
		return 0.0
	var card := _upgrade_by_id("cycle")
	var ratios: Array = card.get("ratios", [0.15, 0.3, 0.45])
	return float(ratios[clampi(stacks - 1, 0, ratios.size() - 1)])

func _scaled_cd(base: float) -> float:
	return base * (1.0 - _cycle_ratio())

func _move_card_count() -> int:
	var n := 0
	if player.is_empty() or not (player.get("slots") is Array):
		return 0
	for s in player.slots:
		if str(s.get("id", "")) == "move_boost":
			n += 1
	return n

func _arm_floor_flow() -> void:
	if player.is_empty() or _effect_stacks("flow") <= 0:
		return
	player.flow_t = 0.0
	var card := _upgrade_by_id("flow")
	player.flow_cd = _scaled_cd(float(card.get("cooldown", 20.0)))

func _try_start_flow() -> void:
	if state != State.PLAYING or _effect_stacks("flow") <= 0:
		return
	if float(player.get("flow_t", 0.0)) > 0.0 or float(player.get("flow_cd", 0.0)) > 0.0:
		return
	var card := _upgrade_by_id("flow")
	var dur := float(card.get("baseDuration", 1.5)) + float(card.get("perMove", 0.5)) * float(_move_card_count())
	player.flow_t = dur
	player.flow_dur = dur
	player.flow_cd = _scaled_cd(float(card.get("cooldown", 20.0)))
	Sfx.play("floor_start")

func _outgoing_attack() -> float:
	var d := float(player.attack_damage)
	if float(player.get("fate_buff_t", 0.0)) > 0.0:
		d *= 1.0 + float(_upgrade_by_id("fate").get("damageBonus", 0.3))
	if float(player.get("flow_t", 0.0)) > 0.0:
		d *= float(_upgrade_by_id("flow").get("damageMul", 1.3))
	return d

func _attack_gap() -> float:
	var gap := float(player.attack_interval)
	if float(player.get("fate_buff_t", 0.0)) > 0.0:
		gap /= 1.0 + float(_upgrade_by_id("fate").get("speedBonus", 0.25))
	if float(player.get("flow_t", 0.0)) > 0.0:
		gap /= float(_upgrade_by_id("flow").get("intervalDiv", 1.5))
	return gap

func _enemy_time_scale() -> float:
	if float(player.get("flow_t", 0.0)) > 0.0:
		return float(_upgrade_by_id("flow").get("slow", 0.2))
	return 1.0

func _update_player(dt: float) -> void:
	if float(player.get("charge_cd", 0.0)) > 0.0:
		player.charge_cd = maxf(0.0, float(player.charge_cd) - dt)
	if float(player.get("flow_cd", 0.0)) > 0.0:
		player.flow_cd = maxf(0.0, float(player.flow_cd) - dt)
	if float(player.get("flow_t", 0.0)) > 0.0:
		player.flow_t = maxf(0.0, float(player.flow_t) - dt)
	if float(player.get("fate_buff_t", 0.0)) > 0.0:
		player.fate_buff_t = maxf(0.0, float(player.fate_buff_t) - dt)
		if float(player.fate_buff_t) <= 0.0:
			player.temp_hp = 0.0
	var wish := _move_input()
	if float(player.get("charge_t", 0.0)) > 0.0:
		_update_charge(dt, wish)
	elif wish.length() > 0.0:
		var v := wish.normalized()
		player.pos += v * float(player.move_speed) * dt
		if not _using_manual_fire():
			player.facing = v.angle()
			if absf(v.x) > 0.05:
				player.face_left = v.x < 0.0
		var lim := _player_move_limits()
		player.pos.x = clampf(player.pos.x, lim.position.x, lim.end.x)
		player.pos.y = clampf(player.pos.y, lim.position.y, lim.end.y)
	else:
		var lim2 := _player_move_limits()
		player.pos.x = clampf(player.pos.x, lim2.position.x, lim2.end.x)
		player.pos.y = clampf(player.pos.y, lim2.position.y, lim2.end.y)
		if _skill_is_auto("charge") and _effect_stacks("charge") > 0 and float(player.get("charge_cd", 0.0)) <= 0.0:
			_try_start_charge()
	if _using_manual_fire() and float(player.get("charge_t", 0.0)) <= 0.0:
		_aim_player_at_mouse()
	if _skill_is_auto("flow") and _effect_stacks("flow") > 0 and float(player.get("flow_cd", 0.0)) <= 0.0 and float(player.get("flow_t", 0.0)) <= 0.0:
		_try_start_flow()
	if player.hurt_flash > 0.0:
		player.hurt_flash -= dt
	if player.invincible > 0.0:
		player.invincible -= dt
	if float(player.get("charge_t", 0.0)) > 0.0:
		return
	player.attack_timer -= dt
	if player.attack_timer <= 0.0:
		_try_player_attack()

func _try_player_attack() -> void:
	if _using_manual_fire():
		_try_manual_attack()
		return
	var targets: Array = []
	for e in enemies:
		if e.hp <= 0.0:
			continue
		if player.pos.distance_to(e.pos) - float(e.radius) <= float(player.attack_range):
			targets.append(e)
	if targets.is_empty():
		return
	targets.sort_custom(func(a, b): return player.pos.distance_squared_to(a.pos) < player.pos.distance_squared_to(b.pos))
	var n := 1 + _effect_stacks("multishot")
	var floor_ratio := float(ConfigDB.settings.get("bulletDamageFloor", 0.2))
	var dmg := UpgradeRulesLib.shot_damage(_outgoing_attack(), n, floor_ratio)
	var split_n := _effect_stacks("split")
	var bounce_n := _effect_stacks("bounce")
	var do_pierce := _effect_stacks("pierce") > 0
	if do_pierce:
		bounce_n = 0
	var retain := 0.7
	var falloff := 0.3
	var bounce_card := _upgrade_by_id("bounce")
	if not bounce_card.is_empty():
		retain = float(bounce_card.get("retain", 0.7))
	var pierce_card := _upgrade_by_id("pierce")
	if not pierce_card.is_empty():
		falloff = float(pierce_card.get("falloff", 0.3))
	var speed := float(ConfigDB.player.projectileSpeed)
	for i in n:
		var tgt: Dictionary = targets[i % targets.size()]
		var aim: float = (tgt.pos - player.pos).angle()
		var used := 0
		for j in i:
			var prev: Dictionary = targets[j % targets.size()]
			if int(prev.eid) == int(tgt.eid):
				used += 1
		var side := 0.0
		if used > 0:
			var step_n := float((used + 1) / 2)
			side = 14.0 * step_n if used % 2 == 1 else -14.0 * step_n
		var offset := Vector2.from_angle(aim + PI * 0.5) * side
		_spawn_player_bullet(player.pos + offset, aim, speed, dmg, dmg, split_n, bounce_n, do_pierce, retain, falloff)
	player.attack_timer = _attack_gap()
	var face: float = (targets[0].pos - player.pos).angle()
	player.facing = face
	if absf(cos(face)) > 0.05:
		player.face_left = cos(face) < 0.0
	Sfx.play("attack")
	effects.append({"type": "muzzle", "pos": player.pos + Vector2.from_angle(face) * (float(player.radius) + 8.0), "angle": face, "time": 0.09, "max_time": 0.09})

func _try_manual_attack() -> void:
	if not _wants_manual_fire():
		return
	_aim_player_at_mouse()
	var n := 1 + _effect_stacks("multishot")
	var floor_ratio := float(ConfigDB.settings.get("bulletDamageFloor", 0.2))
	var dmg := UpgradeRulesLib.shot_damage(_outgoing_attack(), n, floor_ratio)
	var split_n := _effect_stacks("split")
	var bounce_n := _effect_stacks("bounce")
	var do_pierce := _effect_stacks("pierce") > 0
	if do_pierce:
		bounce_n = 0
	var retain := 0.7
	var falloff := 0.3
	var bounce_card := _upgrade_by_id("bounce")
	if not bounce_card.is_empty():
		retain = float(bounce_card.get("retain", 0.7))
	var pierce_card := _upgrade_by_id("pierce")
	if not pierce_card.is_empty():
		falloff = float(pierce_card.get("falloff", 0.3))
	var speed := float(ConfigDB.player.projectileSpeed)
	var aim := float(player.facing)
	for i in n:
		var side := 0.0
		if i > 0:
			var step_n := float((i + 1) / 2)
			side = 14.0 * step_n if i % 2 == 1 else -14.0 * step_n
		var offset := Vector2.from_angle(aim + PI * 0.5) * side
		_spawn_player_bullet(player.pos + offset, aim, speed, dmg, dmg, split_n, bounce_n, do_pierce, retain, falloff)
	player.attack_timer = _attack_gap()
	Sfx.play("attack")
	effects.append({"type": "muzzle", "pos": player.pos + Vector2.from_angle(aim) * (float(player.radius) + 8.0), "angle": aim, "time": 0.09, "max_time": 0.09})

func _spawn_player_bullet(pos: Vector2, aim: float, speed: float, damage: float, split_basis: float, splits_left: int, bounces_left: int, pierce: bool, retain: float, falloff: float) -> void:
	projectiles.append({
		"pos": pos,
		"vel": Vector2.from_angle(aim) * speed,
		"radius": float(ConfigDB.player.projectileRadius),
		"damage": damage,
		"split_basis": split_basis,
		"life": 4.5,
		"team": "player",
		"hit_ids": {},
		"bounces_left": bounces_left,
		"max_bounces": bounces_left,
		"armed": false,
		"pierce": pierce,
		"splits_left": splits_left,
		"has_split": false,
		"retain": retain,
		"falloff": falloff,
	})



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
	var is_boss := kind == "boss" or kind == "boss_ranged"
	var base: Dictionary = _kind_base(kind)
	var pos: Vector2 = at_pos if at_pos != null else _find_spawn_pos(float(base.radius))
	pos = _clamp_center(pos, float(base.radius))
	var hp_mul := float(f.get("hpMultiplier", 1.0))
	var dmg_mul := float(f.get("damageMultiplier", 1.0))
	var slam_cfg: Dictionary = {}
	if base.has("slam") and base.slam is Dictionary:
		slam_cfg = (base.slam as Dictionary).duplicate(true)
	var e := {
		"eid": _next_eid,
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
		"ai": str(base.get("ai", "chase")),
		"aggro_range": float(base.get("aggroRange", 0.0)),
		"projectile_damage": float(base.get("projectileDamage", 0.0)) * dmg_mul,
		"projectile_speed": float(base.get("projectileSpeed", 0.0)),
		"projectile_radius": float(base.get("projectileRadius", 5.0)),
		"attack_interval": float(base.get("attackInterval", 1.0)),
		"attack_timer": randf() * 0.35,
		"prefer_distance": float(base.get("preferDistance", 220.0)),
		"slam_cfg": slam_cfg,
		"slam": {"phase": "cooldown", "timer": _slam_start_timer(kind, slam_cfg), "x": 0.0, "y": 0.0, "locked": false},
		"spawn_age": 0.0,
	}
	_next_eid += 1
	enemies.append(e)
	if is_boss:
		Sfx.play("boss_appear")
	if autoplay and is_boss:
		call_deferred("_shot_boss_when_visible")

func _find_spawn_pos(radius: float) -> Vector2:
	var area := _inner_rect()
	var margin := float(ConfigDB.settings.get("spawnMargin", 24))
	var min_d := float(ConfigDB.settings.get("minSpawnDistanceFromPlayer", 220))
	var lo := area.position + Vector2(margin + radius, margin + radius)
	var hi := area.end - Vector2(margin + radius, margin + radius)
	if hi.x <= lo.x or hi.y <= lo.y:
		return _clamp_center(area.get_center(), radius)
	for _i in range(24):
		var side := randi() % 4
		var p := Vector2.ZERO
		match side:
			0: p = Vector2(randf_range(lo.x, hi.x), lo.y)
			1: p = Vector2(randf_range(lo.x, hi.x), hi.y)
			2: p = Vector2(lo.x, randf_range(lo.y, hi.y))
			_: p = Vector2(hi.x, randf_range(lo.y, hi.y))
		if player.is_empty() or p.distance_to(player.pos) >= min_d:
			return p
	return _clamp_center(area.get_center(), radius)

func _hurt_player(dmg: float) -> void:
	if player.invincible > 0.0 or player.hp <= 0.0:
		return
	if preview_god:
		return
	if float(player.get("charge_t", 0.0)) > 0.0 or float(player.get("fate_freeze", 0.0)) > 0.0:
		return
	if dmg > 0.0:
		challenge_hurt = true
	if float(player.get("temp_hp", 0.0)) > 0.0:
		var absorb: float = minf(dmg, float(player.temp_hp))
		player.temp_hp = float(player.temp_hp) - absorb
		dmg -= absorb
		if dmg <= 0.0:
			player.hurt_flash = 0.18
			_hurt_flash_screen = 0.12
			Sfx.play("player_hurt")
			return
	player.hp -= dmg
	player.invincible = float(ConfigDB.player.invincibleTime)
	player.hurt_flash = 0.18
	_hurt_flash_screen = 0.25
	Sfx.play("player_hurt")
	effects.append({"type": "text", "pos": player.pos + Vector2(-8, -player.radius - 22), "text": "-%d" % int(round(dmg)), "color": Color(1, 0.45, 0.4), "time": 0.8, "size": 20})

func _update_enemies(dt: float) -> void:
	dt *= _enemy_time_scale()
	for e in enemies:
		if e.hp <= 0.0:
			continue
		if e.flash > 0.0:
			e.flash -= dt
		e.spawn_age = float(e.get("spawn_age", 1.0)) + dt
		if e.contact_timer > 0.0:
			e.contact_timer -= dt
		e.anim += dt
		var delta: Vector2 = player.pos - e.pos
		var dist := delta.length()
		var ai := str(e.get("ai", "chase"))
		e.moving = false
		if ai == "ranged":
			if dist <= float(e.aggro_range):
				_enemy_try_shoot(e, dt)
			elif dist > 1.0:
				e.pos += delta / dist * float(e.move_speed) * dt
				e.moving = true
		elif ai == "ranged_boss":
			var prefer := float(e.get("prefer_distance", 220.0))
			if dist < prefer - 36.0 and dist > 1.0:
				e.pos -= delta / dist * float(e.move_speed) * dt
				e.moving = true
			elif dist > prefer + 48.0 and dist > 1.0:
				e.pos += delta / dist * float(e.move_speed) * dt
				e.moving = true
			if dist <= float(e.aggro_range):
				_enemy_try_shoot(e, dt)
		elif dist > 1.0:
			e.pos += delta / dist * float(e.move_speed) * dt
			e.moving = true
		e.pos = _clamp_center(e.pos, float(e.radius))
		if e.pos.distance_to(player.pos) <= float(e.radius) + float(player.radius) and e.contact_timer <= 0.0:
			_hurt_player(float(e.contact_damage))
			e.contact_timer = float(e.contact_interval)
		if e.is_boss:
			_update_boss_slam(e, dt)

func _enemy_try_shoot(e: Dictionary, dt: float) -> void:
	e.attack_timer = float(e.get("attack_timer", 0.0)) - dt
	if float(e.attack_timer) > 0.0:
		return
	e.attack_timer = float(e.attack_interval)
	var aim: float = (player.pos - e.pos).angle()
	projectiles.append({
		"pos": e.pos,
		"vel": Vector2.from_angle(aim) * float(e.projectile_speed),
		"radius": float(e.projectile_radius),
		"damage": float(e.projectile_damage),
		"life": 6.0,
		"team": "enemy",
	})

func _update_boss_slam(b: Dictionary, dt: float) -> void:
	var cfg: Dictionary = b.get("slam_cfg", {})
	if cfg.is_empty():
		return
	var s: Dictionary = b.slam
	s.timer = float(s.timer) - dt
	if s.phase == "cooldown":
		if s.timer <= 0.0:
			s.phase = "telegraph"
			s.timer = float(cfg.telegraphTime)
			s.locked = str(cfg.get("aim", "self")) == "player"
			if bool(s.locked):
				s.x = player.pos.x
				s.y = player.pos.y
			else:
				s.x = b.pos.x
				s.y = b.pos.y
			Sfx.play("boss_telegraph")
	elif s.phase == "telegraph":
		if not bool(s.get("locked", false)):
			s.x = b.pos.x
			s.y = b.pos.y
		if s.timer <= 0.0:
			var center := Vector2(float(s.x), float(s.y))
			var dmg := float(cfg.damage) * float(ConfigDB.floors[floor_index].get("damageMultiplier", 1.0))
			if player.pos.distance_to(center) <= float(cfg.radius) + float(player.radius):
				_hurt_player(dmg)
			effects.append({"type": "ring", "pos": center, "radius": float(cfg.radius), "time": 0.35, "max_time": 0.35})
			Sfx.play("boss_slam")
			s.phase = "cooldown"
			s.timer = float(cfg.cooldown)

func _outside_inner(pos: Vector2, area: Rect2) -> bool:
	return pos.x < area.position.x or pos.y < area.position.y or pos.x > area.end.x or pos.y > area.end.y

func _reflect_wall(p: Dictionary, area: Rect2) -> void:
	if p.pos.x < area.position.x:
		p.pos.x = area.position.x
		p.vel.x = absf(float(p.vel.x))
	elif p.pos.x > area.end.x:
		p.pos.x = area.end.x
		p.vel.x = -absf(float(p.vel.x))
	if p.pos.y < area.position.y:
		p.pos.y = area.position.y
		p.vel.y = absf(float(p.vel.y))
	elif p.pos.y > area.end.y:
		p.pos.y = area.end.y
		p.vel.y = -absf(float(p.vel.y))

func _reflect_off_enemy(p: Dictionary, e: Dictionary) -> void:
	var n: Vector2 = p.pos - e.pos
	if n.length() < 0.001:
		n = -p.vel
	n = n.normalized()
	if p.vel.dot(n) < 0.0:
		p.vel = p.vel.bounce(n)
	p.pos = e.pos + n * (float(e.radius) + float(p.radius) + 1.0)

func _try_split(p: Dictionary, hit: Dictionary, spawned: Array) -> void:
	if bool(p.get("has_split", false)) or int(p.get("splits_left", 0)) <= 0:
		return
	var others: Array = []
	for o in enemies:
		if o.hp <= 0.0 or int(o.eid) == int(hit.eid):
			continue
		others.append(o)
	if others.is_empty():
		return
	others.sort_custom(func(a, b): return p.pos.distance_squared_to(a.pos) < p.pos.distance_squared_to(b.pos))
	var angles: Array = []
	if others.size() == 1:
		var base_ang: float = (others[0].pos - p.pos).angle()
		angles = [base_ang - 0.28, base_ang + 0.28]
	else:
		angles = [(others[0].pos - p.pos).angle(), (others[1].pos - p.pos).angle()]
	var floor_ratio := float(ConfigDB.settings.get("bulletDamageFloor", 0.2))
	var child_dmg := UpgradeRulesLib.split_child_damage(float(p.split_basis), _outgoing_attack(), floor_ratio)
	var speed: float = p.vel.length()
	var ignore := {int(hit.eid): true}
	for ang in angles:
		spawned.append({
			"pos": p.pos,
			"vel": Vector2.from_angle(float(ang)) * speed,
			"radius": float(p.radius),
			"damage": child_dmg,
			"split_basis": child_dmg,
			"life": 4.5,
			"team": "player",
			"hit_ids": ignore.duplicate(),
			"bounces_left": int(p.max_bounces),
			"max_bounces": int(p.max_bounces),
			"armed": false,
			"pierce": bool(p.pierce),
			"splits_left": int(p.splits_left) - 1,
			"has_split": false,
			"retain": float(p.retain),
			"falloff": float(p.falloff),
		})
	p.has_split = true

func _try_blast(p: Dictionary, hit: Dictionary, dealt: float) -> void:
	if _effect_stacks("blast") <= 0 or bool(p.get("from_blast", false)):
		return
	var card := _upgrade_by_id("blast")
	var radius := float(card.get("radius", 100.0))
	var splash := UpgradeRulesLib.floor_damage(dealt * float(card.get("ratio", 0.35)), _outgoing_attack(), float(ConfigDB.settings.get("bulletDamageFloor", 0.2)))
	var center: Vector2 = p.pos
	effects.append({"type": "ring", "pos": center, "radius": radius, "time": 0.28, "max_time": 0.28, "color": Color(1.0, 0.55, 0.15, 0.9)})
	for other in enemies:
		if other == hit or float(other.hp) <= 0.0:
			continue
		if center.distance_to(other.pos) > radius + float(other.radius):
			continue
		other.hp -= splash
		other.flash = float(ConfigDB.settings.get("hitFlashTime", 0.12))
		effects.append({"type": "text", "pos": other.pos + Vector2(-6, -float(other.radius) - 8), "text": str(int(round(splash))), "color": Color(1, 0.62, 0.28), "time": 0.5, "size": 14})

func _begin_fate() -> bool:
	if _effect_stacks("fate") <= 0:
		return false
	var card := _upgrade_by_id("fate")
	var need := int(card.get("coreNeed", 10))
	if int(player.get("cores", 0)) < need:
		return false
	player.cores = int(player.cores) - int(card.get("coreCost", need))
	player.fate_freeze = float(card.get("freeze", 3.0))
	player.hp = maxf(0.1, float(player.hp))
	Sfx.play("floor_clear")
	return true

func _revive_from_fate() -> void:
	var card := _upgrade_by_id("fate")
	player.fate_freeze = 0.0
	player.hp = float(card.get("reviveHp", 10.0))
	player.temp_hp = float(card.get("tempHp", 200.0))
	player.fate_buff_t = float(card.get("buffTime", 3.0))
	player.invincible = 0.0
	var radius := float(card.get("knockRadius", 350.0))
	var push := float(card.get("knockDistance", 150.0))
	for e in enemies:
		if float(e.hp) <= 0.0:
			continue
		var delta: Vector2 = e.pos - player.pos
		if delta.length() > radius:
			continue
		if delta.length() < 1.0:
			delta = Vector2.RIGHT
		e.pos = _clamp_center(e.pos + delta.normalized() * push, float(e.radius))
	Sfx.play("floor_start")

func _hit_enemy_with_bullet(p: Dictionary, e: Dictionary, hit_flash: float, spawned: Array) -> void:
	var dealt := UpgradeRulesLib.floor_damage(float(p.damage), _outgoing_attack(), float(ConfigDB.settings.get("bulletDamageFloor", 0.2)))
	e.hp -= dealt
	e.flash = hit_flash
	effects.append({"type": "text", "pos": p.pos + Vector2(-6, -float(e.radius) - 10), "text": str(int(round(dealt))), "color": Color(1, 0.96, 0.62), "time": 0.6, "size": 16})
	effects.append({"type": "spark", "pos": p.pos, "time": 0.22, "max_time": 0.22})
	Sfx.play("hit")
	_try_blast(p, e, dealt)
	_try_split(p, e, spawned)
	if bool(p.get("pierce", false)):
		var nxt := UpgradeRulesLib.pierce_next(float(p.damage), float(p.falloff), _outgoing_attack(), float(ConfigDB.settings.get("bulletDamageFloor", 0.2)))
		p.damage = nxt
		p.split_basis = nxt
		p.hit_ids[int(e.eid)] = true
		return
	if int(p.get("bounces_left", 0)) > 0:
		_reflect_off_enemy(p, e)
		p.damage = UpgradeRulesLib.bounce_damage(float(p.damage), float(p.retain), _outgoing_attack(), float(ConfigDB.settings.get("bulletDamageFloor", 0.2)))
		p.bounces_left = int(p.bounces_left) - 1
		p.hit_ids[int(e.eid)] = true
		return
	p.life = 0.0

func _update_projectiles(dt: float) -> void:
	var hit_flash := float(ConfigDB.settings.get("hitFlashTime", 0.12))
	var area := _inner_rect()
	var spawned: Array = []
	var slow := _enemy_time_scale()
	for p in projectiles:
		var step_dt := dt
		if str(p.get("team", "player")) == "enemy":
			step_dt = dt * slow
		p.pos += p.vel * step_dt
		p.life -= step_dt
		if str(p.get("team", "player")) == "enemy":
			if _outside_inner(p.pos, area):
				p.life = 0.0
			elif player.pos.distance_to(p.pos) <= float(p.radius) + float(player.radius):
				_hurt_player(float(p.damage))
				effects.append({"type": "spark", "pos": p.pos, "time": 0.22, "max_time": 0.22})
				Sfx.play("hit")
				p.life = 0.0
			continue
		for e in enemies:
			if p.life <= 0.0 or e.hp <= 0.0:
				continue
			if p.hit_ids.has(int(e.eid)):
				continue
			if p.pos.distance_to(e.pos) <= float(p.radius) + float(e.radius):
				_hit_enemy_with_bullet(p, e, hit_flash, spawned)
				break
		if p.life <= 0.0:
			continue
		if _outside_inner(p.pos, area):
			if int(p.get("bounces_left", 0)) > 0 and not bool(p.get("pierce", false)):
				_reflect_wall(p, area)
				p.damage = UpgradeRulesLib.bounce_damage(float(p.damage), float(p.retain), float(player.attack_damage), float(ConfigDB.settings.get("bulletDamageFloor", 0.2)))
				p.bounces_left = int(p.bounces_left) - 1
				p.hit_ids = {}
			else:
				p.life = 0.0
	for extra in spawned:
		projectiles.append(extra)
	projectiles = projectiles.filter(func(p): return p.life > 0.0)
	for e in enemies:
		if e.hp <= 0.0:
			if e.is_boss:
				player.boss_kills_floor = int(player.get("boss_kills_floor", 0)) + 1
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
	_clear_fire_state()
	var per_floor := int(ConfigDB.settings.get("corePerFloor", 1))
	var per_boss := int(ConfigDB.settings.get("corePerBoss", 1))
	var bosses := int(player.get("boss_kills_floor", 0))
	var rewards := _challenge_reward_count()
	var extra := RewardRulesLib.extra_cores(rewards, ConfigDB.settings)
	player.cores = int(player.get("cores", 0)) + per_floor + bosses * per_boss + extra
	player.boss_kills_floor = 0
	if floor_index >= ConfigDB.floors.size() - 1:
		state = State.VICTORY
		_show_end(true)
		Sfx.play("victory")
		if autoplay:
			call_deferred("_maybe_shot", "04_victory")
		return
	reward_picks_left = rewards
	reward_pick_total = rewards
	reward_pick_index = 1 if rewards > 0 else 0
	if rewards > 0:
		_begin_reward_pick()
	else:
		state = State.UPGRADE
		pending_pick = -1
		rest_bought = false
		upgrade_notice = ""
		upgrade_boss_mul = float(ConfigDB.settings.get("bossEffectWeightMul", 1.5)) if bool(ConfigDB.floors[floor_index].get("isBoss", false)) else 1.0
		current_choices = pick_choices()
		_present_upgrade()
	Sfx.play("floor_clear")
	if autoplay:
		autoplay_timer = 0.0
		call_deferred("_maybe_shot", "02_upgrade", 0.3)

func _on_player_dead() -> void:
	_clear_fire_state()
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
	var pool: Array = UpgradeRulesLib.adjusted_cards(run_deck, player, upgrade_boss_mul)
	var n: int = mini(int(ConfigDB.settings.get("upgradeChoices", 3)), pool.size())
	return UpgradeRulesLib.weighted_sample(pool, n)

func pick_reward_choices() -> Array:
	if run_deck.is_empty():
		run_deck = _build_run_deck()
	var pool: Array = UpgradeRulesLib.adjusted_cards(run_deck, player, 1.0)
	var total := int(ConfigDB.settings.get("rewardPickCount", 5))
	var effect_n := int(ConfigDB.settings.get("rewardEffectSlots", 2))
	var normal_n := maxi(0, total - effect_n)
	return UpgradeRulesLib.reward_sample(pool, normal_n, effect_n)

func apply_upgrade(u: Dictionary) -> void:
	UpgradeRulesLib.apply(player, u)
	picked_upgrades.append(u)

func choose_upgrade(i: int) -> bool:
	if state != State.UPGRADE:
		return false
	if i < 0 or i >= current_choices.size():
		return false
	var card: Dictionary = current_choices[i]
	if UpgradeRulesLib.exclusive_blocked(player, card):
		return false
	if pending_pick == i:
		pending_pick = -1
	else:
		pending_pick = i
	_drop_unheld_binds()
	upgrade_notice = ""
	Sfx.play("ui_click")
	_present_upgrade(i)
	return true

func confirm_next_floor() -> void:
	if state != State.UPGRADE:
		return
	if pending_pick >= 0 and pending_pick < current_choices.size():
		var card: Dictionary = current_choices[pending_pick]
		var reason := UpgradeRulesLib.can_take(player, card, int(ConfigDB.settings.get("slotCount", 10)))
		if reason != "":
			_set_upgrade_notice(_take_reason_text(reason))
			_present_upgrade()
			return
		apply_upgrade(card)
		Sfx.play("upgrade_pick")
	else:
		Sfx.play("ui_click")
	_drop_unheld_binds()
	_hide_pick_screen()
	_clear_fire_state()
	if reward_picks_left > 1:
		reward_picks_left -= 1
		reward_pick_index += 1
		_begin_reward_pick()
		return
	reward_picks_left = 0
	reward_pick_total = 0
	reward_pick_index = 0
	prepare_floor(floor_index + 1)

func skip_upgrade() -> void:
	pending_pick = -1
	confirm_next_floor()

func _take_reason_text(reason: String) -> String:
	match reason:
		"full":
			return "槽位已满"
		"exclusive":
			return "先移除互斥的卡"
		"capped":
			return "这张已经满了"
		_:
			return "现在不能选"

func _set_upgrade_notice(msg: String) -> void:
	upgrade_notice = msg

func _shake_control(c: Control) -> void:
	if c == null or not is_instance_valid(c):
		return
	c.pivot_offset = c.size * 0.5
	var tw := create_tween()
	tw.tween_property(c, "rotation", deg_to_rad(3.0), 0.04)
	tw.tween_property(c, "rotation", deg_to_rad(-3.0), 0.05)
	tw.tween_property(c, "rotation", deg_to_rad(2.0), 0.04)
	tw.tween_property(c, "rotation", 0.0, 0.04)

func reroll_choice(i: int) -> void:
	if state != State.UPGRADE:
		return
	if i < 0 or i >= current_choices.size():
		return
	var cost := int(ConfigDB.settings.get("rerollCost", 1))
	if int(player.get("cores", 0)) < cost:
		_set_upgrade_notice("核心不足")
		_present_upgrade()
		return
	var banned: Array = []
	for j in current_choices.size():
		if j != i:
			banned.append(str(current_choices[j].get("id", "")))
	var current_id := str(current_choices[i].get("id", ""))
	var pool: Array = UpgradeRulesLib.adjusted_cards(run_deck, player, upgrade_boss_mul)
	var effect_only := reward_pick_total > 0 and i >= current_choices.size() - int(ConfigDB.settings.get("rewardEffectSlots", 2))
	var fresh: Array = []
	var fallback: Array = []
	for c in pool:
		var cid := str(c.get("id", ""))
		if banned.has(cid):
			continue
		if effect_only and str(c.get("cardType", "")) != "effect":
			continue
		fallback.append(c)
		if cid != current_id:
			fresh.append(c)
	var picked: Array = UpgradeRulesLib.weighted_sample(fresh if not fresh.is_empty() else fallback, 1)
	if picked.is_empty():
		_set_upgrade_notice("没有别的卡")
		return
	player.cores = int(player.cores) - cost
	current_choices[i] = picked[0]
	if pending_pick == i:
		pending_pick = -1
	upgrade_notice = ""
	Sfx.play("ui_click")
	_present_upgrade(i)

func discard_slot_at(index: int) -> void:
	if state != State.UPGRADE:
		return
	var cost := int(ConfigDB.settings.get("discardCost", 1))
	if int(player.get("cores", 0)) < cost:
		_set_upgrade_notice("核心不足")
		_present_upgrade()
		return
	if index < 0 or index >= player.slots.size():
		return
	var discarded_id := str(player.slots[index].get("id", ""))
	UpgradeRulesLib.discard_slot(player, index)
	if discarded_id == "charge" or discarded_id == "flow":
		skill_binds[discarded_id] = "auto"
	player.cores = int(player.cores) - cost
	upgrade_notice = ""
	_buff_signature = ""
	Sfx.play("ui_click")
	_present_upgrade()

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
	hsb.bg_color = TowerUI.INK
	hsb.border_color = TowerUI.EDGE
	hsb.border_width_bottom = 2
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
	row.add_theme_constant_override("separation", 8)
	margin.add_child(row)

	# 层数 + 楼层进度点
	var floor_box := VBoxContainer.new()
	floor_box.add_theme_constant_override("separation", 2)
	floor_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(floor_box)
	var fl := _mk_label("", 18, TowerUI.GOLD)
	floor_box.add_child(fl)
	hud_nodes.floor = fl
	var dots := HBoxContainer.new()
	dots.add_theme_constant_override("separation", 2)
	floor_box.add_child(dots)
	hud_nodes.dots = dots

	row.add_child(VSeparator.new())

	# 剩余怪物 + 本层进度
	var rem_box := VBoxContainer.new()
	rem_box.add_theme_constant_override("separation", 1)
	rem_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# 为双挑战倒计时保留空间。
	rem_box.custom_minimum_size = Vector2(148, 0)
	row.add_child(rem_box)
	var rem := _mk_label("剩余怪物：0", 16)
	rem_box.add_child(rem)
	hud_nodes.remain = rem
	var fbar := ProgressBar.new()
	fbar.custom_minimum_size = Vector2(148, 5)
	fbar.show_percentage = false
	fbar.max_value = 1
	fbar.value = 0
	var fbg := StyleBoxFlat.new()
	fbg.bg_color = Color(0.2, 0.19, 0.22)
	fbg.set_corner_radius_all(3)
	var ffg := StyleBoxFlat.new()
	ffg.bg_color = Color("#58dcca")
	ffg.set_corner_radius_all(3)
	fbar.add_theme_stylebox_override("background", fbg)
	fbar.add_theme_stylebox_override("fill", ffg)
	rem_box.add_child(fbar)
	hud_nodes.floor_bar = fbar
	var challenge_lab := _mk_label("", 13, Color(1, 0.86, 0.45))
	challenge_lab.visible = false
	rem_box.add_child(challenge_lab)
	hud_nodes.challenge = challenge_lab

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
	hud_nodes.hp_fill_normal = _hp_fill(Color("#ff5878"))
	hud_nodes.hp_fill_low = _hp_fill(Color(1.0, 0.55, 0.15))
	hud_nodes.hp_fill_temp = _hp_fill(Color(0.95, 0.82, 0.2))
	hbar.add_theme_stylebox_override("fill", hud_nodes.hp_fill_normal)

	row.add_child(VSeparator.new())

	# 已选强化
	var buff_box := HBoxContainer.new()
	buff_box.add_theme_constant_override("separation", 6)
	buff_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buff_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(buff_box)
	var bl := _mk_label("强化", 16, TowerUI.MUTED)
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
	TowerUI.button(mute)
	mute.pressed.connect(_toggle_mute)
	row.add_child(mute)
	hud_nodes.mute = mute
	_refresh_mute_button()

	# 楼层进度点
	for i in range(ConfigDB.floors.size()):
		var d := Panel.new()
		d.custom_minimum_size = Vector2(5, 7)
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
	_layout_pause_button()
	if player.is_empty() or state == State.HOME or state == State.DECK or state == State.UPGRADE or state == State.CHALLENGE:
		hud_nodes.floor.text = ""
		hud_nodes.remain.text = "剩余怪物：—"
		hud_nodes.hp.text = "生命：—"
		hud_nodes.hp_bar.value = 0
		hud_nodes.floor_bar.value = 0
		if hud_nodes.has("challenge"):
			hud_nodes.challenge.visible = false
		_update_buff_chips()
		return
	hud_nodes.floor.text = "第 %d / %d 层" % [floor_index + 1, total]
	var rem := remaining_monsters() + spawn_markers.size()
	hud_nodes.remain.text = "剩余怪物：%d / %d" % [rem, total_this_floor]
	hud_nodes.floor_bar.max_value = max(1, total_this_floor)
	hud_nodes.floor_bar.value = max(0, total_this_floor - rem)
	_update_challenge_hud()
	var temp_hp := float(player.get("temp_hp", 0.0))
	if temp_hp > 0.0:
		hud_nodes.hp.text = "生命：%d / %d  +%d" % [maxi(0, int(ceil(player.hp))), int(round(player.max_hp)), int(round(temp_hp))]
		hud_nodes.hp_bar.max_value = maxf(1.0, float(player.max_hp) + temp_hp)
		hud_nodes.hp_bar.value = maxf(0.0, float(player.hp) + temp_hp)
		hud_nodes.hp_bar.add_theme_stylebox_override("fill", hud_nodes.hp_fill_temp)
		hud_nodes.hp.add_theme_color_override("font_color", Color(0.98, 0.86, 0.28))
	else:
		hud_nodes.hp.text = "生命：%d / %d" % [maxi(0, int(ceil(player.hp))), int(round(player.max_hp))]
		hud_nodes.hp_bar.max_value = player.max_hp
		hud_nodes.hp_bar.value = max(0.0, player.hp)
		var low: bool = player.hp / player.max_hp <= float(ConfigDB.settings.get("lowHpRatio", 0.3))
		hud_nodes.hp_bar.add_theme_stylebox_override("fill", hud_nodes.hp_fill_low if low else hud_nodes.hp_fill_normal)
		hud_nodes.hp.add_theme_color_override("font_color", Color(1, 0.6, 0.35) if low else Color(0.95, 0.93, 0.9))
	_update_buff_chips()

func _update_challenge_hud() -> void:
	if not hud_nodes.has("challenge"):
		return
	var lab: Label = hud_nodes.challenge
	if state != State.PLAYING or (not challenge_time_on and not challenge_hp_on):
		lab.visible = false
		lab.text = ""
		return
	var parts: Array = []
	var failed := false
	if challenge_time_on:
		if challenge_timeout:
			parts.append("超时")
			failed = true
		else:
			var left := maxf(0.0, float(ConfigDB.settings.get("rewardTimeLimit", 30)) - floor_time)
			parts.append("限时 %d秒" % int(ceil(left)))
	if challenge_hp_on:
		if challenge_hurt:
			parts.append("受伤")
			failed = true
		else:
			parts.append("无伤")
	lab.text = "  ".join(parts)
	lab.visible = true
	lab.add_theme_color_override("font_color", Color(1, 0.45, 0.38) if failed else Color(1, 0.86, 0.45))

func _hud_card_list() -> Array:
	var list: Array = []
	if player.is_empty() or not (player.get("slots") is Array):
		return list
	for s in player.slots:
		var u: Dictionary = _upgrade_by_id(str(s.get("id", ""))).duplicate(true)
		if u.is_empty():
			continue
		u.name = UpgradeRulesLib.slot_label(s)
		u.id = u.name
		list.append(u)
	return list

func _update_buff_chips() -> void:
	var shown_cards := _hud_card_list()
	var sig := "%d:%s:" % [floor_index, float(player.get("temp_hp", 0.0)) > 0]
	for u in shown_cards:
		sig += str(u.name) + ","
	if sig == _buff_signature and hud_nodes.has("chips_built"):
		return
	_buff_signature = sig
	hud_nodes.chips_built = true
	_hide_more_popup()
	var chips: HBoxContainer = hud_nodes.chips
	for c in chips.get_children():
		chips.remove_child(c)
		c.queue_free()
	hud_nodes.buff_none.visible = shown_cards.is_empty()
	var order: Array = []
	var counts: Dictionary = {}
	for u in shown_cards:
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
	var csb := TowerUI.box(TowerUI.PANEL, TowerUI.EDGE, 6, 1, 3)
	chip.add_theme_stylebox_override("panel", csb)
	chip.mouse_filter = Control.MOUSE_FILTER_STOP
	chip.tooltip_text = "%s：%s" % [str(u.name), str(u.desc)]
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 4)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(hb)
	if u.has("icon"):
		hb.add_child(TowerUI.icon(_tex(str(u.icon)), 30))
	var marks := "+".repeat(str(u.name).count("+"))
	if n > 1 or marks != "":
		hb.add_child(_mk_label(marks + ("×%d" % n if n > 1 else ""), 14, TowerUI.GOLD))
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
	while _hud_bar_min_width() > canvas_size.x - 20 and guard < 10:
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
	var k := _mk_label(key, 32 if _window_is_portrait() else 17, TowerUI.GOLD)
	k.custom_minimum_size = Vector2(100 if _window_is_portrait() else 58, 0)
	hb.add_child(k)
	var v := _mk_label(value, 32 if _window_is_portrait() else 17, TowerUI.TEXT)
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
		hb.add_child(_mk_label("无", 16, TowerUI.MUTED))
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
		chip.add_theme_stylebox_override("panel", _chip_style(TowerUI.INK, TowerUI.EDGE))
		chip.tooltip_text = "%s：%s" % [str(u.name), str(u.desc)]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		chip.add_child(row)
		if u.has("icon"):
			row.add_child(TowerUI.icon(_tex(str(u.icon)), 26))
		var n := int(counts[str(u.id)])
		row.add_child(_mk_label(str(u.name) + (" ×%d" % n if n > 1 else ""), 15, TowerUI.TEXT))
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
	settings_btn = Button.new()
	settings_btn.name = "SettingsBtn"
	settings_btn.custom_minimum_size = Vector2(200, 56)
	settings_btn.focus_mode = Control.FOCUS_NONE
	for st2 in ["normal", "hover", "pressed", "focus"]:
		settings_btn.add_theme_stylebox_override(st2, secondary_btn.get_theme_stylebox(st2))
	for ck2 in ["font_color", "font_hover_color", "font_pressed_color"]:
		settings_btn.add_theme_color_override(ck2, Color(0.16, 0.12, 0.1))
	settings_btn.add_theme_font_size_override("font_size", 22)
	settings_btn.text = "设置"
	settings_btn.visible = false
	settings_btn.pressed.connect(_open_settings)
	button_row.add_child(settings_btn)
	parent.add_child(button_row)
	parent.move_child(button_row, idx)

func _set_buttons(primary_text: String, secondary_text: String = "") -> void:
	if collection_btn:
		collection_btn.visible = false
	if settings_btn:
		settings_btn.visible = false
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
	_reset_skill_binds()
	current_choices.clear()
	floor_spawns.clear()
	_hide_challenge_screen()
	_reset_challenge_flags()
	reward_this_floor = false
	reward_picks_left = 0
	_buff_signature = ""
	floor_index = 0

## 主页 / 局外配卡：用不透明底遮住战斗场地，并隐藏战斗 HUD（含右上角静音按钮）。
## 强化三选一和结算仍属于本局，保留半透明遮罩和 HUD。
func _set_panel_compact(compact: bool) -> void:
	panel.add_theme_constant_override("separation", 6 if compact else 12)
	extra_box.add_theme_constant_override("separation", 5 if compact else 8)
	panel_compact = compact

func _set_menu_backdrop(menu: bool) -> void:
	tower_view.visible = menu and state == State.HOME
	var center: Control = overlay.get_node("Center")
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	title_label.remove_theme_constant_override("outline_size")
	if menu and not tower_view.visible:
		panel_bg.add_theme_stylebox_override("panel", _sb("res://assets/ui/panel_grey.png", 28.0, 30.0, Color(0.94, 0.94, 0.96)))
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
	_panel_colors(TowerUI.GOLD)
	title_label.add_theme_constant_override("outline_size", 5)
	title_label.add_theme_color_override("font_outline_color", TowerUI.INK)
	body_label.add_theme_color_override("font_color", TowerUI.TEXT)
	note_label.add_theme_color_override("font_color", TowerUI.MUTED)
	var portrait := _window_is_portrait()
	_menu_was_portrait = portrait
	title_label.text = "逆转之塔"
	title_label.add_theme_font_size_override("font_size", 98 if portrait else 64)
	body_label.text = "—  %d 层挑战   ·   %d 张强化卡  —" % [ConfigDB.floors.size(), ConfigDB.upgrades.size()]
	body_label.add_theme_font_size_override("font_size", 35 if portrait else 20)
	_clear_extra()
	extra_box.visible = true
	var icons := HBoxContainer.new()
	icons.alignment = BoxContainer.ALIGNMENT_CENTER
	icons.add_theme_constant_override("separation", 20)
	for id in ["atk_boost", "flow", "hp_spec"]:
		icons.add_child(TowerUI.icon(_tex(str(_upgrade_by_id(id).icon)), 88 if portrait else 50))
	extra_box.add_child(icons)
	extra_box.add_child(_info_row("操作", _home_controls_summary()))
	extra_box.add_child(_info_row("选卡", "清层后选一张卡，也可以跳过"))
	note_label.text = "战斗中可在右上角静音" if portrait else "Enter 开始   ·   P 暂停   ·   M 静音"
	note_label.add_theme_font_size_override("font_size", 28 if portrait else 15)
	choices_box.visible = false
	_apply_menu_chrome_for_window()
	_set_buttons("开始爬塔")
	collection_btn.visible = false
	if settings_btn:
		settings_btn.visible = true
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
	var hint := _mk_label("移速强化每张 +15，最多 4 张，每张占一个槽。拿满后不再出现。", 23 if portrait else 14, Color(0.4, 0.35, 0.32))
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

func _build_ui_styles() -> void:
	TowerUI.button(primary_btn, true)
	primary_btn.add_theme_font_size_override("font_size", 22)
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
	tower_view = TowerView.new()
	overlay.add_child(tower_view)
	overlay.move_child(tower_view, 0)
	overlay.color = Color(0.04, 0.04, 0.06, 0.66)

var panel_bg: PanelContainer

## 竖屏 / 窄屏时放大局外页面（主页、局外配卡、局外收藏）：
## 窗口比 960x600 更「高」时，局外页面改用 expand 拉伸，让画面占满窗口高度方向多出来的空间，
## 再把面板连同底图按可用空间等比放大；竖屏结算也按可用宽度缩放。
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
	if state == State.UPGRADE:
		var w := minf(900.0, _view_size().x - 24.0)
		panel.custom_minimum_size = Vector2(w, 0)
		panel.clip_contents = false
		return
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
	if panel_bg == null or not overlay.visible:
		_reset_menu_zoom()
		return
	_reset_menu_zoom()
	var tall_result := _window_is_portrait() and state in [State.GAMEOVER, State.VICTORY]
	if not _is_menu_state() and not tall_result:
		return
	# 第 9 轮：竖屏已单独排版并拉高面板，不再做横屏那套等比 scale，避免左右裁切
	if _window_is_portrait() and not tall_result:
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
		if state == State.UPGRADE and pick_root and pick_root.visible:
			_present_upgrade()
		elif state == State.CHALLENGE and challenge_root and challenge_root.visible:
			_present_challenge()
		elif state == State.PAUSED:
			_show_pause_panel()
		elif settings_root != null and settings_root.visible:
			_open_settings()

func _sync_panel_bg() -> void:
	if panel_bg == null:
		return
	if state == State.HOME:
		panel_bg.visible = false
		_reset_menu_zoom()
		_apply_stretch_for_state()
		await get_tree().process_frame
		if state != State.HOME or _maybe_rebuild_menu_for_orientation():
			return
		var tall := _window_is_portrait()
		var host: Control = overlay.get_node("Center")
		host.anchor_right = 1.0 if tall else 0.53
		host.anchor_top = minf(0.39, maxf(0.0, 1.0 - 760.0 / _view_size().y)) if tall else 0.0
		panel.custom_minimum_size = Vector2(740 if tall else 384, 0)
		primary_btn.custom_minimum_size = Vector2(540, 104) if tall else Vector2(268, 58)
		primary_btn.add_theme_font_size_override("font_size", 40 if tall else 23)
		panel.add_theme_constant_override("separation", 26 if tall else 14)
		extra_box.add_theme_constant_override("separation", 13 if tall else 9)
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

# 虚拟摇杆跟着手指出现，不固定在角落。键盘 WASD 仍然可用。
func _build_joystick() -> void:
	var hud: CanvasLayer = get_node("HUD")
	joy_root = Control.new()
	joy_root.name = "VirtualJoystick"
	joy_root.visible = false
	joy_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	joy_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	joy_root.z_index = 30
	hud.add_child(joy_root)
	joy_base = _make_joy_disc(JOY_RADIUS, Color(0.12, 0.12, 0.16, 0.45), Color(1, 1, 1, 0.55))
	joy_knob = _make_joy_disc(JOY_KNOB_RADIUS, Color(0.95, 0.95, 0.98, 0.88), Color(1, 1, 1, 0.7))
	joy_root.add_child(joy_base)
	joy_root.add_child(joy_knob)

func _make_joy_disc(radius: float, fill: Color, border: Color) -> Panel:
	var p := Panel.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.custom_minimum_size = Vector2(radius * 2.0, radius * 2.0)
	p.size = p.custom_minimum_size
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(4)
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

func _joystick_allowed() -> bool:
	if DisplayServer.is_touchscreen_available():
		return true
	if OS.has_feature("mobile") or OS.has_feature("web"):
		return true
	return _touch_input_seen

func _begin_float_joy(pos: Vector2, index: int) -> void:
	if not _joystick_allowed():
		return
	if pos.y < hud_height + 4.0:
		return
	if _over_charge_button(pos):
		return
	var vp := _view_size()
	joy_origin = Vector2(
		clampf(pos.x, JOY_RADIUS + 8.0, vp.x - JOY_RADIUS - 8.0),
		clampf(pos.y, hud_height + JOY_RADIUS + 8.0, vp.y - JOY_RADIUS - 8.0)
	)
	joy_touch_index = index
	joy_vector = Vector2.ZERO
	joy_root.visible = true
	_place_joy_widgets()
	get_viewport().set_input_as_handled()

func _place_joy_widgets() -> void:
	if joy_base == null or joy_knob == null:
		return
	joy_base.position = joy_origin - Vector2(JOY_RADIUS, JOY_RADIUS)
	var max_len := JOY_RADIUS - 8.0
	var delta := joy_vector * max_len
	joy_knob.position = joy_origin + delta - Vector2(JOY_KNOB_RADIUS, JOY_KNOB_RADIUS)

func _layout_joystick(force: bool = false) -> void:
	if joy_touch_index >= 0:
		_place_joy_widgets()

func _should_show_joystick() -> bool:
	return state == State.PLAYING and joy_touch_index >= 0

func _update_joystick_visibility() -> void:
	if joy_root == null:
		return
	if state != State.PLAYING:
		_reset_joystick()

func _joy_set_from_pos(pos: Vector2) -> void:
	var delta := pos - joy_origin
	var max_len := JOY_RADIUS - 8.0
	if delta.length() > max_len:
		delta = delta.normalized() * max_len
	joy_vector = delta / max_len
	_place_joy_widgets()

func _reset_joystick() -> void:
	joy_touch_index = -1
	joy_vector = Vector2.ZERO
	if joy_root != null:
		joy_root.visible = false

func _upgrade_preview(u: Dictionary) -> String:
	return str(UpgradeRulesLib.preview_text(player, u))

func _build_pause_button() -> void:
	pause_btn = Button.new()
	pause_btn.name = "PauseButton"
	pause_btn.text = "暂停"
	pause_btn.focus_mode = Control.FOCUS_NONE
	pause_btn.custom_minimum_size = Vector2(72, 36)
	pause_btn.add_theme_font_size_override("font_size", 18)
	TowerUI.button(pause_btn, true)
	pause_btn.pressed.connect(_open_pause)
	var mute: Button = hud_nodes.mute
	mute.get_parent().add_child(pause_btn)
	mute.get_parent().move_child(pause_btn, mute.get_index())

func _layout_pause_button() -> void:
	if pause_btn == null:
		return
	pause_btn.visible = state == State.PLAYING

func _over_charge_button(pos: Vector2) -> bool:
	if pause_btn == null or not pause_btn.visible:
		return false
	return pause_btn.get_global_rect().grow(6.0).has_point(pos)

func _draw_charge_bar() -> void:
	if player.is_empty():
		return
	if state != State.PLAYING and state != State.PAUSED:
		return
	var bar_w := 52.0
	var bar_h := 8.0
	var origin: Vector2 = player.pos + Vector2(-bar_w * 0.5, float(player.radius) + 16.0)
	if _effect_stacks("charge") > 0:
		var ratio := 0.0
		var fill := Color(0.95, 0.75, 0.25)
		if float(player.get("charge_t", 0.0)) > 0.0:
			var dur := maxf(0.01, _charge_stat("duration", 3.0))
			ratio = clampf(float(player.charge_t) / dur, 0.0, 1.0)
			fill = Color(1.0, 0.45, 0.15)
		else:
			var total := maxf(0.01, _scaled_cd(_charge_stat("cooldown", 12.0)))
			ratio = clampf(1.0 - float(player.get("charge_cd", 0.0)) / total, 0.0, 1.0)
		draw_rect(Rect2(origin - Vector2(1, 1), Vector2(bar_w + 2, bar_h + 2)), Color(0.08, 0.06, 0.05, 0.9), true)
		draw_rect(Rect2(origin, Vector2(bar_w * ratio, bar_h)), fill, true)
		_draw_skill_bind_label("charge", origin, bar_w, float(player.get("charge_cd", 0.0)) <= 0.0 and float(player.get("charge_t", 0.0)) <= 0.0)
		origin.y += bar_h + 4.0
	_draw_flow_bar(origin, bar_w, bar_h)

func _draw_skill_bind_label(id: String, origin: Vector2, bar_w: float, ready: bool) -> void:
	var bind := str(skill_binds.get(id, "auto"))
	var tag := "自动"
	if bind == "shift":
		tag = "Shift"
	elif bind == "space":
		tag = "空格"
	if ready:
		tag += " 就绪"
	var col := TowerUI.MINT if ready else TowerUI.MUTED
	var pos := _world_to_screen(origin + Vector2(bar_w + 6.0, 8.0))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_string_outline(_ui_font, pos, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color(0.04, 0.04, 0.08, 0.9))
	draw_string(_ui_font, pos, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
	_world_base_transform()

func _draw_flow_bar(origin: Vector2, bar_w: float, bar_h: float) -> void:
	if _effect_stacks("flow") <= 0:
		return
	if state != State.PLAYING and state != State.PAUSED:
		return
	var ratio := 0.0
	var fill := Color(0.45, 0.78, 1.0)
	if float(player.get("flow_t", 0.0)) > 0.0:
		var dur := maxf(0.01, float(player.get("flow_dur", 1.5)))
		ratio = clampf(float(player.flow_t) / dur, 0.0, 1.0)
		fill = Color(0.25, 0.55, 1.0)
	else:
		var total := maxf(0.01, _scaled_cd(float(_upgrade_by_id("flow").get("cooldown", 20.0))))
		ratio = clampf(1.0 - float(player.get("flow_cd", 0.0)) / total, 0.0, 1.0)
	draw_rect(Rect2(origin - Vector2(1, 1), Vector2(bar_w + 2, bar_h + 2)), Color(0.05, 0.08, 0.12, 0.9), true)
	draw_rect(Rect2(origin, Vector2(bar_w * ratio, bar_h)), fill, true)
	_draw_skill_bind_label("flow", origin, bar_w, float(player.get("flow_cd", 0.0)) <= 0.0 and float(player.get("flow_t", 0.0)) <= 0.0)

func _hide_pick_screen() -> void:
	if pick_root != null:
		pick_root.visible = false

func _reset_challenge_flags() -> void:
	challenge_time = false
	challenge_nodamage = false
	challenge_time_on = false
	challenge_hp_on = false
	challenge_hurt = false
	challenge_timeout = false

func _update_challenge_timeout() -> void:
	if not challenge_time_on or challenge_timeout:
		return
	if floor_time > float(ConfigDB.settings.get("rewardTimeLimit", 30)):
		challenge_timeout = true

func _challenge_reward_count() -> int:
	if not reward_this_floor:
		return 0
	var time_ok := (not challenge_time_on) or ((not challenge_timeout) and floor_time <= float(ConfigDB.settings.get("rewardTimeLimit", 30)))
	var hp_ok := (not challenge_hp_on) or (not challenge_hurt)
	return RewardRulesLib.reward_count(challenge_time_on, challenge_hp_on, time_ok, hp_ok)

func _begin_reward_pick() -> void:
	state = State.UPGRADE
	pending_pick = -1
	rest_bought = false
	upgrade_notice = ""
	upgrade_boss_mul = 1.0
	current_choices = pick_reward_choices()
	_present_upgrade()
	Sfx.play("floor_clear")

func _hide_challenge_screen() -> void:
	if challenge_root != null:
		challenge_root.visible = false

func _present_challenge() -> void:
	state = State.CHALLENGE
	_reset_joystick()
	_clear_fire_state()
	_hide_pick_screen()
	_close_pause()
	_hide_overlay()
	var hud_bar := get_node_or_null("HUD/HudBar")
	if hud_bar:
		hud_bar.visible = false
	var hud: CanvasLayer = get_node("HUD")
	if challenge_root == null:
		challenge_root = Control.new()
		challenge_root.name = "ChallengeScreen"
		challenge_root.set_anchors_preset(Control.PRESET_FULL_RECT)
		challenge_root.mouse_filter = Control.MOUSE_FILTER_STOP
		challenge_root.z_index = 46
		hud.add_child(challenge_root)
	for c in challenge_root.get_children():
		challenge_root.remove_child(c)
		c.queue_free()
	challenge_root.visible = true
	var portrait := _window_is_portrait()
	var bg := ColorRect.new()
	bg.color = TowerUI.INK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	challenge_root.add_child(bg)
	challenge_root.add_child(TowerView.new())
	var shade := ColorRect.new()
	shade.color = Color(TowerUI.INK, 0.38)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	challenge_root.add_child(shade)
	var host := CenterContainer.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	challenge_root.add_child(host)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(760 if portrait else 520, 0)
	card.add_theme_stylebox_override("panel", TowerUI.box(TowerUI.PANEL, TowerUI.GOLD, 15, 2, 26))
	host.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16 if portrait else 12)
	card.add_child(box)
	var gem := TowerUI.icon(TowerUI.CORE, 128 if portrait else 72)
	gem.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(gem)
	var title := _mk_label("第 %d 层  ·  奖励关" % (floor_index + 1), 46 if portrait else 32, TowerUI.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var hint := _mk_label("可选挑战。成功后五选一，其中两张是效果卡。两个挑战可同时选，任一失败则没有挑战奖励。", 30 if portrait else 17, TowerUI.MUTED)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(hint)
	box.add_child(_challenge_toggle("30秒通关", challenge_time, true))
	box.add_child(_challenge_toggle("无伤通关", challenge_nodamage, false))
	var start := Button.new()
	start.text = "开始"
	start.custom_minimum_size = Vector2(0, 96 if portrait else 56)
	start.focus_mode = Control.FOCUS_NONE
	start.add_theme_font_size_override("font_size", 36 if portrait else 22)
	TowerUI.button(start, true)
	start.pressed.connect(confirm_challenge)
	box.add_child(start)
	_apply_stretch_for_state()

func _challenge_toggle(text: String, on: bool, is_time: bool) -> Button:
	var portrait := _window_is_portrait()
	var btn := Button.new()
	btn.text = ("✓ 已选    " if on else "未选    ") + text
	btn.icon = _tex(str(_upgrade_by_id("flow" if is_time else "hp_boost").icon))
	btn.expand_icon = true
	btn.add_theme_constant_override("icon_max_width", 72 if portrait else 44)
	btn.custom_minimum_size = Vector2(0, 96 if portrait else 58)
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 32 if portrait else 20)
	TowerUI.button(btn)
	if on:
		for key in ["normal", "hover", "pressed"]:
			btn.add_theme_stylebox_override(key, TowerUI.box(Color("#204952") if key == "hover" else Color("#16383f"), TowerUI.MINT, 7, 2, 3))
	btn.pressed.connect(func(): _toggle_challenge(is_time))
	return btn

func _toggle_challenge(is_time: bool) -> void:
	if state != State.CHALLENGE:
		return
	if is_time:
		challenge_time = not challenge_time
	else:
		challenge_nodamage = not challenge_nodamage
	Sfx.play("ui_click")
	_present_challenge()

func confirm_challenge() -> void:
	if state != State.CHALLENGE:
		return
	challenge_time_on = challenge_time
	challenge_hp_on = challenge_nodamage
	challenge_hurt = false
	challenge_timeout = false
	Sfx.play("ui_click")
	_hide_challenge_screen()
	start_floor(floor_index)

func _open_pause() -> void:
	if state != State.PLAYING:
		return
	_clear_fire_state()
	state = State.PAUSED
	_reset_joystick()
	_show_pause_panel()

func _close_pause() -> void:
	if pause_root != null:
		pause_root.visible = false
	if state == State.PAUSED:
		state = State.PLAYING

func _show_pause_panel() -> void:
	var hud: CanvasLayer = get_node("HUD")
	if pause_root == null:
		pause_root = Control.new()
		pause_root.set_anchors_preset(Control.PRESET_FULL_RECT)
		pause_root.mouse_filter = Control.MOUSE_FILTER_STOP
		pause_root.z_index = 60
		hud.add_child(pause_root)
	for c in pause_root.get_children():
		pause_root.remove_child(c)
		c.queue_free()
	pause_root.visible = true
	var dim := ColorRect.new()
	dim.color = Color(TowerUI.INK, 0.76)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	pause_root.add_child(dim)
	var portrait := _window_is_portrait()
	var host := CenterContainer.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_root.add_child(host)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(868 if portrait else 782, 0)
	card.add_theme_stylebox_override("panel", TowerUI.box(TowerUI.PANEL, TowerUI.GOLD, 14, 2, 22))
	host.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14 if portrait else 10)
	card.add_child(box)
	var title := _mk_label("暂停   ·   第 %d 层" % (floor_index + 1), 44 if portrait else 29, TowerUI.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var stats := [
		"生命  %d / %d" % [maxi(0, int(ceil(player.hp))), int(round(player.max_hp))],
		"攻击  %s" % _num_text(float(player.attack_damage)),
		"攻击间隔  %s 秒" % _num_text(float(player.attack_interval)),
		"移速  %s" % _num_text(float(player.move_speed)),
	]
	var stat_grid := GridContainer.new()
	stat_grid.columns = 2
	box.add_child(stat_grid)
	var ids := ["hp_boost", "atk_boost", "aspd_boost", "move_boost"]
	for i in stats.size():
		var line := HBoxContainer.new()
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_theme_constant_override("separation", 10)
		line.add_child(TowerUI.icon(_tex(str(_upgrade_by_id(ids[i]).icon)), 50 if portrait else 32))
		line.add_child(_mk_label(str(stats[i]), 30 if portrait else 18, TowerUI.TEXT))
		stat_grid.add_child(line)
	var cap := _mk_label("卡槽", 30 if portrait else 17, TowerUI.MUTED)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(cap)
	var grid := GridContainer.new()
	grid.columns = 2 if portrait else 5
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	var slot_n := int(ConfigDB.settings.get("slotCount", 10))
	for i in slot_n:
		grid.add_child(_readonly_slot(i, 29 if portrait else 16))
	box.add_child(grid)
	var back := Button.new()
	back.text = "继续"
	back.custom_minimum_size = Vector2(0, 72 if portrait else 52)
	back.focus_mode = Control.FOCUS_NONE
	back.add_theme_font_size_override("font_size", 26 if portrait else 20)
	TowerUI.button(back, true)
	back.pressed.connect(_close_pause)
	box.add_child(back)

func _readonly_slot(index: int, font_size: int) -> Control:
	var chip := PanelContainer.new()
	chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chip.custom_minimum_size = Vector2(0, 84 if _window_is_portrait() else 54)
	var filled: bool = index < player.slots.size()
	chip.add_theme_stylebox_override("panel", TowerUI.box(TowerUI.INK, TowerUI.EDGE, 7, 1, 5))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	chip.add_child(row)
	var text := "—  %02d  —" % (index + 1)
	if filled:
		text = UpgradeRulesLib.slot_label(player.slots[index])
		var u := _upgrade_by_id(str(player.slots[index].id))
		row.add_child(TowerUI.icon(_tex(str(u.icon)), 55 if _window_is_portrait() else 32))
	row.add_child(_mk_label(text, font_size, TowerUI.TEXT if filled else TowerUI.MUTED))
	return chip

func _num_text(x: float) -> String:
	if absf(x - roundf(x)) < 0.05:
		return str(int(roundf(x)))
	return "%.2f" % x

func _show_upgrade() -> void:
	current_choices = pick_choices()
	pending_pick = -1
	rest_bought = false
	_present_upgrade()

func _present_upgrade(changed: int = -1) -> void:
	_reset_joystick()
	_clear_fire_state()
	_hide_overlay()
	var hud_bar := get_node_or_null("HUD/HudBar")
	if hud_bar:
		hud_bar.visible = false
	var hud: CanvasLayer = get_node("HUD")
	if pick_root == null:
		pick_root = Control.new()
		pick_root.name = "PickScreen"
		pick_root.set_anchors_preset(Control.PRESET_FULL_RECT)
		pick_root.mouse_filter = Control.MOUSE_FILTER_STOP
		pick_root.z_index = 45
		hud.add_child(pick_root)
	var dealing := not pick_root.visible or pick_root.get_child_count() == 0
	var old_scroll := pick_root.find_child("Offers", true, false) as ScrollContainer
	var scroll_y := old_scroll.scroll_vertical if old_scroll and not dealing else 0
	for c in pick_root.get_children():
		pick_root.remove_child(c)
		c.queue_free()
	pick_root.visible = true
	choice_buttons.clear()
	var portrait := _window_is_portrait()
	var bg := ColorRect.new()
	bg.color = TowerUI.INK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pick_root.add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	var pad := 24 if portrait else 16
	margin.add_theme_constant_override("margin_left", pad)
	margin.add_theme_constant_override("margin_right", pad)
	margin.add_theme_constant_override("margin_top", pad)
	margin.add_theme_constant_override("margin_bottom", pad)
	pick_root.add_child(margin)
	var outer := VBoxContainer.new()
	outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_theme_constant_override("separation", 20 if portrait else 8)
	margin.add_child(outer)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 16)
	outer.add_child(top)
	var heading := _mk_label("第 %d 层  ·  选择强化" % (floor_index + 1), 35 if portrait else 25, TowerUI.GOLD)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(heading)
	top.add_child(TowerUI.icon(TowerUI.CORE, 48 if portrait else 32))
	var core := _mk_label("逆转核心  %d" % int(player.get("cores", 0)), 30 if portrait else 18, TowerUI.TEXT)
	top.add_child(core)
	var next_btn := Button.new()
	next_btn.text = "继续  →" if reward_picks_left > 1 else "下一层  →"
	next_btn.custom_minimum_size = Vector2(250 if portrait else 168, 90 if portrait else 48)
	next_btn.focus_mode = Control.FOCUS_NONE
	next_btn.add_theme_font_size_override("font_size", 36 if portrait else 21)
	TowerUI.button(next_btn, true)
	next_btn.pressed.connect(confirm_next_floor)
	top.add_child(next_btn)
	var hint_text := "点一张卡，再点下一层。不选也可以进入下一层。"
	if reward_pick_total > 0:
		heading.text = "挑战奖励  %d / %d" % [reward_pick_index, reward_pick_total]
		hint_text = "点一张卡，再点继续。" if reward_picks_left > 1 else "点一张卡，再点下一层。"
	elif bool(ConfigDB.floors[floor_index].get("isBoss", false)):
		hint_text = "点一张卡，再点下一层。效果卡出现概率提高。"
	var hint_color := TowerUI.MUTED
	if pending_pick >= 0 and pending_pick < current_choices.size():
		var picked: Dictionary = current_choices[pending_pick]
		hint_text = "已选  %s  ·  再点一次取消" % str(picked.name)
		hint_color = TowerUI.MINT
		if _is_spec_card(picked) and _spec_target_count(picked) == 0:
			hint_text = "无可强化的卡，此卡无任何效果"
			hint_color = TowerUI.RED
	if upgrade_notice != "":
		hint_text = upgrade_notice
		hint_color = TowerUI.RED
	var notice := _mk_label(hint_text, 29 if portrait else 16, hint_color)
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.add_child(notice)
	var bind_box := _skill_bind_panel()
	if bind_box != null:
		outer.add_child(bind_box)
	var scroll := ScrollContainer.new()
	scroll.name = "Offers"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 24 if portrait else 9)
	scroll.add_child(body)
	var many := current_choices.size() >= 5
	var columns := 3 if many and portrait else maxi(1, current_choices.size())
	var cards: HBoxContainer
	for i in range(current_choices.size()):
		if i % columns == 0:
			cards = HBoxContainer.new()
			cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cards.add_theme_constant_override("separation", 10 if many else 16)
			body.add_child(cards)
		cards.add_child(_offer_column(i, i * 0.06 if dealing else 0.0 if changed == i else -1.0))
	if bool(ConfigDB.floors[floor_index].get("isBoss", false)):
		body.add_child(_rest_card())
	var cap_n := int(ConfigDB.settings.get("slotCount", 10))
	var slot_header := HBoxContainer.new()
	var slot_cap := _mk_label("卡槽   %d / %d" % [player.slots.size(), cap_n], 32 if portrait else 17, TowerUI.GOLD)
	slot_cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot_header.add_child(slot_cap)
	slot_header.add_child(_mk_label("丢弃消耗 %d 个逆转核心" % int(ConfigDB.settings.get("discardCost", 1)), 26 if portrait else 14, TowerUI.MUTED))
	body.add_child(slot_header)
	var grid := GridContainer.new()
	grid.columns = 2 if portrait else 5
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	for i in cap_n:
		grid.add_child(_slot_panel(i))
	body.add_child(grid)
	if scroll_y > 0:
		scroll.set_deferred("scroll_vertical", scroll_y)

func _offer_column(i: int, deal_delay: float) -> Control:
	var u: Dictionary = current_choices[i]
	var selected: bool = pending_pick == i
	var portrait := _window_is_portrait()
	var compact := current_choices.size() >= 5
	var blocked := UpgradeRulesLib.exclusive_blocked(player, u)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 8)
	var any_blocked := false
	for choice in current_choices:
		if UpgradeRulesLib.exclusive_blocked(player, choice):
			any_blocked = true
			break
	if blocked:
		var conflict := _upgrade_by_id(UpgradeRulesLib.exclusive_conflict_id(player, u))
		var warn := _mk_label("请先移除持有的%s" % str(conflict.get("name", "")), 22 if portrait else 13, TowerUI.RED)
		warn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(warn)
	elif any_blocked:
		var spacer := _mk_label(" ", 22 if portrait else 13, TowerUI.RED)
		spacer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(spacer)
	var btn := Button.new()
	var base_h := 580.0 if portrait else 286.0
	if compact:
		base_h = 500.0 if portrait else 336.0
	btn.custom_minimum_size = Vector2(0, base_h)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if not blocked else Control.CURSOR_ARROW
	btn.disabled = blocked
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		btn.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	if blocked:
		btn.modulate = Color(0.48, 0.50, 0.54)
	elif not selected and pending_pick >= 0:
		btn.modulate = Color(0.81, 0.83, 0.88)
	var art := CardFace.new()
	btn.add_child(art)
	art.setup(btn, u, selected, portrait, _tex(str(u.get("icon", "res://assets/cards/core.svg"))))
	if portrait and compact:
		art.art_height = 132.0
	if deal_delay >= 0.0:
		art.ready.connect(art.deal.bind(deal_delay), CONNECT_ONE_SHOT)
	var badge := _mk_label(" %d " % (i + 1), 26 if portrait else 16, TowerUI.TEXT)
	badge.add_theme_stylebox_override("normal", TowerUI.box(TowerUI.INK, TowerUI.EDGE, 5, 1, 2))
	badge.position = Vector2(12, 12)
	art.add_child(badge)
	var kind := "专精" if _is_spec_card(u) else "效果" if u.get("cardType") == "effect" else "属性"
	var tag := _mk_label("✓ 已选" if selected else kind, 23 if portrait else 14, TowerUI.GOLD if selected else TowerUI.accent(u))
	tag.add_theme_stylebox_override("normal", TowerUI.box(TowerUI.INK, Color.TRANSPARENT, 4, 0, 3))
	tag.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tag.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tag.offset_right = -12
	tag.offset_top = 12
	art.add_child(tag)
	var texts := VBoxContainer.new()
	art.add_child(texts)
	texts.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texts.offset_left = 13
	texts.offset_right = -13
	texts.offset_top = art.art_height + (18 if portrait else 10)
	texts.offset_bottom = -12 if portrait else -8
	texts.add_theme_constant_override("separation", 8 if portrait else 1)
	var face := _card_face(u, selected)
	var name_l := _mk_label(str(face.title), 35 if portrait else 21, TowerUI.GOLD if selected else TowerUI.TEXT)
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	texts.add_child(name_l)
	var desc_l := RichTextLabel.new()
	desc_l.bbcode_enabled = true
	desc_l.fit_content = true
	desc_l.scroll_active = false
	desc_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	desc_l.add_theme_font_size_override("normal_font_size", 27 if portrait else 16)
	desc_l.add_theme_color_override("default_color", TowerUI.MUTED)
	desc_l.text = "[center]%s[/center]" % str(face.body)
	desc_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.add_child(desc_l)
	var icons := _card_stat_icons(str(u.get("id", "")))
	if icons != null:
		texts.add_child(icons)
	var idx := i
	btn.pressed.connect(func(): choose_upgrade(idx))
	choice_buttons.append(btn)
	col.add_child(btn)
	var reroll := Button.new()
	reroll.text = "刷新  ×%d" % int(ConfigDB.settings.get("rerollCost", 1))
	reroll.icon = TowerUI.CORE
	reroll.expand_icon = true
	reroll.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	reroll.add_theme_constant_override("icon_max_width", 38 if portrait else 23)
	reroll.custom_minimum_size = Vector2(0, 80 if portrait else 39)
	reroll.focus_mode = Control.FOCUS_NONE
	reroll.add_theme_font_size_override("font_size", 30 if portrait else 16)
	TowerUI.button(reroll)
	reroll.pressed.connect(func(): reroll_choice(idx))
	col.add_child(reroll)
	return col

func _rest_card() -> Control:
	var portrait := _window_is_portrait()
	var btn := Button.new()
	btn.text = ""
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(0, 40)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.clip_contents = true
	var can_buy: bool = (not rest_bought) and int(player.get("cores", 0)) >= 2
	btn.custom_minimum_size.y = 76 if portrait else 40
	btn.add_theme_stylebox_override("normal", TowerUI.box(Color("#12323a"), Color("#34867d")))
	btn.add_theme_stylebox_override("hover", TowerUI.box(Color("#204952"), TowerUI.MINT))
	btn.add_theme_stylebox_override("pressed", TowerUI.box(Color("#132835"), TowerUI.MINT))
	btn.add_theme_stylebox_override("disabled", TowerUI.box(TowerUI.PANEL, TowerUI.EDGE))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.disabled = not can_buy
	if not can_buy and not rest_bought:
		btn.modulate = Color(0.7, 0.7, 0.7)
	var title := "休息" if not rest_bought else "已休息"
	var detail := "回复 40% 生命，花费 2 个逆转核心" if not rest_bought else "这一次已经休息过了"
	var line := _mk_label("%s    %s" % [title, detail], 29 if portrait else 16, TowerUI.MINT if can_buy else TowerUI.MUTED)
	line.set_anchors_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 12
	line.offset_right = -12
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	line.clip_text = true
	btn.add_child(line)
	btn.pressed.connect(_buy_rest)
	return btn

func _buy_rest() -> void:
	if state != State.UPGRADE or rest_bought:
		return
	if not bool(ConfigDB.floors[floor_index].get("isBoss", false)):
		return
	if int(player.get("cores", 0)) < 2:
		_set_upgrade_notice("核心不足")
		_present_upgrade()
		return
	player.cores = int(player.cores) - 2
	player.hp = minf(float(player.max_hp), float(player.hp) + float(player.max_hp) * 0.4)
	rest_bought = true
	Sfx.play("upgrade_pick")
	_present_upgrade()

func _card_face(card: Dictionary, selected: bool) -> Dictionary:
	var id := str(card.get("id", ""))
	var held := _effect_stacks(id)
	var cap := int(card.get("maxStacks", 0))
	var is_effect := str(card.get("cardType", "")) == "effect"
	var level := 1
	if is_effect:
		level = held + 1
		if cap > 0:
			level = mini(level, cap)
	var title := str(card.get("name", ""))
	if is_effect and held > 0:
		title = _plus_name(title, held)
	return {"title": title, "body": _card_body(id, level, true, str(card.get("desc", "")))}

func _plus_name(base: String, pluses: int) -> String:
	var out := base
	for _i in pluses:
		out += "+"
	return out

func _gnum(text: String, green: bool) -> String:
	if not green:
		return text
	return "[color=#70ffca]%s[/color]" % text

func _card_body(id: String, level: int, green: bool, fallback: String) -> String:
	if id == "multishot":
		var bullets: int = [2, 3, 4][clampi(level - 1, 0, 2)]
		var pct: int = [90, 80, 70][clampi(level - 1, 0, 2)]
		return "一次射出%s发子弹，每发伤害变为%s" % [_gnum(str(bullets), green), _gnum("%d%%" % pct, green)]
	if id == "split":
		if level <= 1:
			return "命中后分成2颗，伤害为50%%，可分裂%s次" % _gnum("1", green)
		return "命中后分成2颗，伤害为50%%，可分裂%s次" % _gnum("2", green)
	if id == "bounce":
		var times := "1" if level <= 1 else "2"
		return "命中后弹向其他敌人，可弹射%s次，每次伤害变为70%%" % _gnum(times, green)
	if id == "pierce":
		return "子弹穿透敌人，每穿过一个伤害降低30%"
	if id == "charge":
		var cds := [12.0, 10.0, 8.0]
		var durs := [3.0, 3.5, 4.0]
		var idx := clampi(level - 1, 0, 2)
		var dur := _pretty_num(durs[idx])
		var cd := _pretty_num(_preview_scaled_cd(float(cds[idx])))
		return "冲撞%s秒，撞杀生命比你低的敌人，否则造成当前生命60%%的伤害，结束时震开周围敌人。冷却%s秒" % [_gnum(dur, green), _gnum(cd, green)]
	if id == "blast":
		return "命中后爆炸，对周围敌人造成该子弹35%的伤害"
	if id == "cycle":
		var pcts := [15, 30, 45]
		var pct: int = pcts[clampi(level - 1, 0, 2)]
		return "所有技能冷却缩短%s" % _gnum("%d%%" % pct, green)
	if id == "flow":
		var dur := _pretty_num(_flow_duration_for_preview())
		var cd := _pretty_num(_preview_scaled_cd(float(_upgrade_by_id("flow").get("cooldown", 20.0))))
		return "敌人减速80%%，自身伤害+30%%，攻速+50%%，持续%s秒。冷却%s秒" % [_gnum(dur, green), _gnum(cd, green)]
	if id == "fate":
		return "濒死时消耗10核心复活，获得200临时生命，3秒内伤害+30%，攻速+25%"
	return fallback

func _is_spec_card(card: Dictionary) -> bool:
	return str(card.get("cardType", "")) == "spec" or str(card.get("effect", "")) == "specialize"

func _selected_spec_card() -> Dictionary:
	if pending_pick < 0 or pending_pick >= current_choices.size():
		return {}
	var card: Dictionary = current_choices[pending_pick]
	if _is_spec_card(card):
		return card
	return {}

func _spec_hits_slot(slot: Dictionary, card: Dictionary) -> bool:
	if card.is_empty():
		return false
	if str(slot.get("card_type", "")) == "effect":
		return false
	if str(slot.get("stat", "")) != str(card.get("stat", "")):
		return false
	var cap := int(player.get("spec_max_times", 2))
	return int(slot.get("spec_times", 0)) < cap

func _spec_target_count(card: Dictionary) -> int:
	var n := 0
	if player.is_empty() or not (player.get("slots") is Array):
		return 0
	for slot in player.slots:
		if _spec_hits_slot(slot, card):
			n += 1
	return n

func _slot_panel(index: int) -> Control:
	var portrait := _window_is_portrait()
	var panel_slot := PanelContainer.new()
	panel_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel_slot.custom_minimum_size = Vector2(0, 97 if portrait else 48)
	var filled: bool = index < player.slots.size()
	var target := filled and _spec_hits_slot(player.slots[index], _selected_spec_card())
	var border := TowerUI.MINT if target else TowerUI.EDGE if filled else Color("#2a3656")
	var fill := Color("#16383f") if target else TowerUI.PANEL if filled else Color("#10172d")
	panel_slot.add_theme_stylebox_override("panel", TowerUI.box(fill, border, 7, 2 if target else 1, 5))
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	panel_slot.add_child(box)
	if not filled:
		var empty := _mk_label("—  %02d  —" % (index + 1), 27 if portrait else 14, Color("#8191b2"))
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(empty)
		return panel_slot
	var slot: Dictionary = player.slots[index]
	var upgrade := _upgrade_by_id(str(slot.id))
	box.add_child(TowerUI.icon(_tex(str(upgrade.icon)), 55 if portrait else 28))
	var name_row := HBoxContainer.new()
	name_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_theme_constant_override("separation", 0)
	var name_l := _mk_label(UpgradeRulesLib.slot_label(slot), 29 if portrait else 14, TowerUI.MINT if target else TowerUI.TEXT)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_l.clip_text = true
	name_row.add_child(name_l)
	if target:
		var plus := _mk_label("+", 32 if portrait else 16, TowerUI.MINT)
		plus.custom_minimum_size = Vector2(14, 0)
		name_row.add_child(plus)
	box.add_child(name_row)
	var drop := Button.new()
	drop.text = "丢弃"
	drop.custom_minimum_size = Vector2(99 if portrait else 42, 68 if portrait else 32)
	drop.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	drop.focus_mode = Control.FOCUS_NONE
	drop.add_theme_font_size_override("font_size", 28 if portrait else 14)
	TowerUI.button(drop, false, true)
	var slot_i := index
	drop.pressed.connect(func(): discard_slot_at(slot_i))
	box.add_child(drop)
	return panel_slot

func _fmt_time(t: float) -> String:
	var s := int(t)
	return "%d 分 %02d 秒" % [s / 60, s % 60] if s >= 60 else "%d 秒" % s

func _show_end(win: bool) -> void:
	_clear_fire_state()
	_reset_joystick()
	_update_joystick_visibility()
	_hide_pick_screen()
	_hide_challenge_screen()
	_set_menu_backdrop(false)
	overlay.visible = true
	var accent := TowerUI.GOLD if win else TowerUI.RED
	panel_bg.add_theme_stylebox_override("panel", TowerUI.box(TowerUI.PANEL, accent, 15, 2))
	_panel_colors(accent)
	body_label.add_theme_color_override("font_color", TowerUI.TEXT)
	note_label.add_theme_color_override("font_color", TowerUI.MUTED)
	title_label.text = "通关！" if win else "本局失败"
	title_label.add_theme_font_size_override("font_size", 40)
	body_label.text = "你清完了塔里的怪物。" if win else "你倒在了第 %d 层。" % (floor_index + 1)
	body_label.add_theme_font_size_override("font_size", 17)
	_clear_extra()
	extra_box.visible = true
	extra_box.add_child(HSeparator.new())
	var lines: Array = [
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
		var lab := _mk_label(str(line), 18, TowerUI.TEXT)
		lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(lab)
	extra_box.add_child(grid)
	var block := VBoxContainer.new()
	block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	block.add_theme_constant_override("separation", 4)
	var cap := _mk_label("本局强化", 17, TowerUI.GOLD)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	block.add_child(cap)
	block.add_child(_upgrade_icons_row(_held_settlement_cards()))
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
			prepare_floor(clampi(n - 1, 0, ConfigDB.floors.size() - 1))

func get_debug_state() -> Dictionary:
	var state_name := "UNKNOWN"
	match state:
		State.HOME: state_name = "HOME"
		State.DECK: state_name = "DECK"
		State.COLLECTION: state_name = "COLLECTION"
		State.PLAYING: state_name = "PLAYING"
		State.UPGRADE: state_name = "UPGRADE"
		State.CHALLENGE: state_name = "CHALLENGE"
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
		"arena": [arena_size.x, arena_size.y],
		"camScale": _cam_scale,
		"camPos": [_cam_pos.x, _cam_pos.y],
		"view": [_view_size().x, _view_size().y],
		"cores": 0 if player.is_empty() else int(player.get("cores", 0)),
		"slots": _slot_labels(),
		"joyOrigin": [joy_origin.x, joy_origin.y],
		"joyRadius": JOY_RADIUS,
		"inner": [_inner_rect().position.x, _inner_rect().position.y, _inner_rect().end.x, _inner_rect().end.y],
	}

func _slot_labels() -> Array:
	var out: Array = []
	if player.is_empty() or not (player.get("slots") is Array):
		return out
	for s in player.slots:
		out.append(UpgradeRulesLib.slot_label(s))
	return out

func debug_pin_player_to_wall() -> void:
	if player.is_empty():
		return
	var lim := _player_move_limits()
	player.pos = Vector2(lim.end.x, lim.position.y + lim.size.y * 0.5)
	player.facing = 0.0

func debug_open_sample_upgrade() -> void:
	if player.is_empty():
		start_run()
	for id in ["atk_boost", "atk_boost", "aspd_boost", "split", "bounce"]:
		UpgradeRulesLib.apply(player, _upgrade_by_id(id))
	UpgradeRulesLib.apply(player, _upgrade_by_id("atk_spec"))
	player.cores = 2
	floor_index = 0
	state = State.UPGRADE
	upgrade_boss_mul = 1.0
	current_choices = [
		_upgrade_by_id("hp_boost"),
		_upgrade_by_id("multishot"),
		_upgrade_by_id("pierce"),
	]
	_present_upgrade()

func debug_begin_joystick(screen_pos: Vector2) -> void:
	_touch_input_seen = true
	state = State.PLAYING
	_begin_float_joy(screen_pos, 1000)
	_joy_set_from_pos(screen_pos + Vector2(70, -36))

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
	if state == State.CHALLENGE and autoplay_timer > 0.8:
		confirm_challenge()
		autoplay_timer = 0.0
	elif state == State.UPGRADE and autoplay_timer > 1.2:
		pending_pick = -1
		if not current_choices.is_empty():
			var offer: Dictionary = current_choices[0]
			if UpgradeRulesLib.can_take(player, offer, int(ConfigDB.settings.get("slotCount", 10))) == "":
				pending_pick = 0
		confirm_next_floor()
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

func _slam_start_timer(kind: String, slam_cfg: Dictionary) -> float:
	var cd := float(slam_cfg.get("cooldown", 3.5))
	if kind == "boss_ranged":
		return cd
	return cd * 0.5

func _force_auto_fire() -> bool:
	if OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios"):
		return true
	if OS.has_feature("web"):
		var ua = JavaScriptBridge.eval("navigator.userAgent", true)
		if ua != null and str(ua).to_lower().contains("android"):
			return true
		if ua != null:
			var text := str(ua).to_lower()
			if text.contains("iphone") or text.contains("ipad") or text.contains("ipod") or text.contains("mobile"):
				return true
	return false

func _using_manual_fire() -> bool:
	if autoplay or _force_auto_fire():
		return false
	return fire_mode == "manual"

func _home_controls_summary() -> String:
	# 触屏固定自动开火。按语义分行，避免「自动」「开火」被拆到下一行。
	if _force_auto_fire():
		return "拖动移动 · 自动瞄准开火"
	if _window_is_portrait():
		if fire_mode == "manual":
			return "WASD / 方向键移动\n鼠标瞄准，左键开火\n选卡界面可绑技能键"
		return "WASD / 方向键移动\n靠近后自动攻击\n选卡界面可绑技能键"
	if fire_mode == "manual":
		return "WASD / 方向键移动\n鼠标瞄准，左键开火（设置可切自动）\n主动技能可在选卡界面绑键"
	return "WASD / 方向键移动\n靠近敌人后自动攻击（设置可切手动）\n主动技能可在选卡界面绑键"

func _clear_fire_state() -> void:
	fire_toggle_on = false
	fire_hold_armed = false

func _pointer_over_ui() -> bool:
	return _pointer_over_ui_at(get_viewport().get_mouse_position())

func _pointer_over_ui_at(pos: Vector2) -> bool:
	if pause_btn != null and pause_btn.visible and pause_btn.get_global_rect().grow(4.0).has_point(pos):
		return true
	if hud_nodes.has("mute"):
		var mute: Control = hud_nodes.mute
		if mute.visible and mute.get_global_rect().grow(4.0).has_point(pos):
			return true
	if more_popup != null and more_popup.visible and more_popup.get_global_rect().has_point(pos):
		return true
	var hovered := get_viewport().gui_get_hovered_control()
	if hovered == null:
		return false
	if hovered.mouse_filter == Control.MOUSE_FILTER_IGNORE:
		return false
	return hovered.get_global_rect().has_point(pos) or hovered == pause_btn

func _handle_manual_fire_button(pressed: bool) -> void:
	if state != State.PLAYING:
		_clear_fire_state()
		return
	if pressed:
		if _pointer_over_ui_at(get_viewport().get_mouse_position()):
			return
		if fire_trigger == "toggle":
			fire_toggle_on = not fire_toggle_on
		else:
			fire_hold_armed = true
	else:
		fire_hold_armed = false

func _wants_manual_fire() -> bool:
	if fire_trigger == "toggle":
		return fire_toggle_on
	return debug_force_fire or fire_hold_armed

func _aim_player_at_mouse() -> void:
	if player.is_empty():
		return
	var aim := 0.0
	if debug_aim_angle != null:
		aim = float(debug_aim_angle)
	else:
		var world := _screen_to_world(get_viewport().get_mouse_position())
		var delta: Vector2 = world - player.pos
		if delta.length() < 1.0:
			return
		aim = delta.angle()
	player.facing = aim
	if absf(cos(aim)) > 0.05:
		player.face_left = cos(aim) < 0.0

func _skill_is_auto(id: String) -> bool:
	return str(skill_binds.get(id, "auto")) == "auto"

func _reset_skill_binds() -> void:
	skill_binds = {"charge": "auto", "flow": "auto"}

func _pending_card_id() -> String:
	if pending_pick < 0 or pending_pick >= current_choices.size():
		return ""
	return str(current_choices[pending_pick].get("id", ""))

func _drop_unheld_binds() -> void:
	for id in ["charge", "flow"]:
		if _effect_stacks(id) <= 0 and _pending_card_id() != id:
			skill_binds[id] = "auto"

func bind_skill(id: String, key: String) -> void:
	if id != "charge" and id != "flow":
		return
	if key != "auto" and key != "shift" and key != "space":
		return
	if _effect_stacks(id) <= 0 and _pending_card_id() != id:
		return
	if key != "auto":
		for other in ["charge", "flow"]:
			if other != id and str(skill_binds.get(other, "auto")) == key:
				skill_binds[other] = "auto"
	skill_binds[id] = key

func _try_bound_skills(keycode: int) -> void:
	var key := "shift" if keycode == KEY_SHIFT else "space"
	if str(skill_binds.get("charge", "auto")) == key:
		_try_start_charge()
	if str(skill_binds.get("flow", "auto")) == key:
		_try_start_flow()

func _pretty_num(x: float) -> String:
	if absf(x - roundf(x)) < 0.05:
		return str(int(roundf(x)))
	return "%.1f" % x

func _preview_scaled_cd(base: float) -> float:
	return base * (1.0 - _cycle_ratio())

func _flow_duration_for_preview() -> float:
	var card := _upgrade_by_id("flow")
	return float(card.get("baseDuration", 1.5)) + float(card.get("perMove", 0.5)) * float(_move_card_count())

func _card_stat_icons(id: String) -> Control:
	var ids: Array = []
	if id == "charge":
		ids = ["hp_boost", "move_boost"]
	elif id == "flow":
		ids = ["move_boost"]
	if ids.is_empty():
		return null
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var px := 32 if _window_is_portrait() else 20
	for icon_id in ids:
		row.add_child(TowerUI.icon(_tex(str(_upgrade_by_id(str(icon_id)).icon)), px))
	return row

func _skill_bind_panel() -> Control:
	var ids: Array = []
	for id in ["charge", "flow"]:
		if _effect_stacks(id) > 0 or _pending_card_id() == id:
			ids.append(id)
	if ids.is_empty():
		return null
	var portrait := _window_is_portrait()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	for id in ids:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		var name_l := _mk_label(str(_upgrade_by_id(id).get("name", id)), 26 if portrait else 15, TowerUI.GOLD)
		row.add_child(name_l)
		for pair in [["auto", "自动"], ["shift", "Shift"], ["space", "空格"]]:
			var btn := Button.new()
			btn.text = str(pair[1])
			btn.focus_mode = Control.FOCUS_NONE
			btn.custom_minimum_size = Vector2(88 if portrait else 64, 48 if portrait else 32)
			btn.add_theme_font_size_override("font_size", 24 if portrait else 14)
			var chosen := str(skill_binds.get(id, "auto")) == str(pair[0])
			TowerUI.button(btn, chosen)
			var skill_id := str(id)
			var bind_key := str(pair[0])
			btn.pressed.connect(func():
				bind_skill(skill_id, bind_key)
				Sfx.play("ui_click")
				_present_upgrade()
			)
			row.add_child(btn)
		box.add_child(row)
	return box

func _held_settlement_cards() -> Array:
	var list: Array = []
	var seen_spec := {}
	for u in picked_upgrades:
		if str(u.get("cardType", "")) == "spec" or str(u.get("effect", "")) == "specialize":
			list.append(u)
			seen_spec[str(u.get("id", ""))] = true
	if player.is_empty() or not (player.get("slots") is Array):
		return list
	for slot in player.slots:
		var card := _upgrade_by_id(str(slot.get("id", "")))
		if card.is_empty():
			continue
		var copies := 1
		if str(slot.get("card_type", "")) == "effect":
			copies = maxi(1, int(slot.get("stacks", 1)))
		for _i in copies:
			list.append(card)
	return list

func _default_fire_mode() -> String:
	# 触屏固定自动；PC 未保存偏好时默认手动开火。
	if _force_auto_fire():
		return "auto"
	return "manual"

func _load_play_settings() -> void:
	fire_mode = _default_fire_mode()
	fire_trigger = "hold"
	if not FileAccess.file_exists(PLAY_SAVE_PATH):
		return
	var f := FileAccess.open(PLAY_SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var data = JSON.parse_string(f.get_as_text())
	if not (data is Dictionary):
		return
	var saved_mode := str(data.get("fireMode", ""))
	var save_version := int(data.get("saveVersion", 1))
	if save_version < PLAY_SAVE_VERSION:
		# 旧档没有版本号。上一版默认自动，且只有改设置才会写入。
		# 旧默认「自动」视为尚未形成新偏好，PC 改用手动；已经选手动的保留。
		if saved_mode == "manual":
			fire_mode = "manual"
		else:
			fire_mode = _default_fire_mode()
	elif saved_mode == "manual" or saved_mode == "auto":
		fire_mode = saved_mode
	if str(data.get("fireTrigger", "hold")) == "toggle":
		fire_trigger = "toggle"

func _save_play_settings() -> void:
	var f := FileAccess.open(PLAY_SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"saveVersion": PLAY_SAVE_VERSION,
		"fireMode": fire_mode,
		"fireTrigger": fire_trigger,
	}, "\t"))

func _open_settings() -> void:
	if state != State.HOME:
		return
	if settings_root == null or not settings_root.visible:
		Sfx.play("ui_click")
	var hud: CanvasLayer = get_node("HUD")
	if settings_root == null:
		settings_root = Control.new()
		settings_root.name = "SettingsScreen"
		settings_root.set_anchors_preset(Control.PRESET_FULL_RECT)
		settings_root.mouse_filter = Control.MOUSE_FILTER_STOP
		settings_root.z_index = 70
		hud.add_child(settings_root)
	for c in settings_root.get_children():
		settings_root.remove_child(c)
		c.queue_free()
	settings_root.visible = true
	var dim := ColorRect.new()
	dim.color = Color(TowerUI.INK, 0.82)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	settings_root.add_child(dim)
	var portrait := _window_is_portrait()
	var host := CenterContainer.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	settings_root.add_child(host)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(760 if portrait else 520, 0)
	card.add_theme_stylebox_override("panel", TowerUI.box(TowerUI.PANEL, TowerUI.GOLD, 14, 2, 22))
	host.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14 if portrait else 10)
	card.add_child(box)
	var title := _mk_label("设置", 44 if portrait else 28, TowerUI.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var locked := _force_auto_fire()
	box.add_child(_settings_choice_row("开火", [["auto", "自动"], ["manual", "手动"]], fire_mode if not locked else "auto", locked, true))
	if fire_mode == "manual" and not locked:
		box.add_child(_settings_choice_row("方式", [["hold", "按住左键"], ["toggle", "左键开关"]], fire_trigger, false, false))
	var note := "触屏设备固定自动开火。"
	if locked:
		note = "当前是触屏设备，固定自动开火。"
	var note_l := _mk_label(note, 26 if portrait else 15, TowerUI.MUTED)
	note_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(note_l)
	var close := Button.new()
	close.text = "关闭"
	close.custom_minimum_size = Vector2(0, 72 if portrait else 48)
	close.focus_mode = Control.FOCUS_NONE
	close.add_theme_font_size_override("font_size", 26 if portrait else 18)
	TowerUI.button(close, true)
	close.pressed.connect(func():
		_close_settings()
		if state == State.HOME:
			_show_home()
	)
	box.add_child(close)

func _settings_choice_row(label: String, options: Array, current: String, locked: bool, is_mode: bool) -> Control:
	var portrait := _window_is_portrait()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(_mk_label(label, 28 if portrait else 16, TowerUI.TEXT))
	for pair in options:
		var btn := Button.new()
		btn.text = str(pair[1])
		btn.focus_mode = Control.FOCUS_NONE
		btn.disabled = locked
		btn.custom_minimum_size = Vector2(140 if portrait else 108, 56 if portrait else 36)
		btn.add_theme_font_size_override("font_size", 26 if portrait else 16)
		TowerUI.button(btn, str(pair[0]) == current)
		var value := str(pair[0])
		btn.pressed.connect(func():
			if is_mode:
				fire_mode = value
			else:
				fire_trigger = value
			_save_play_settings()
			_open_settings()
		)
		row.add_child(btn)
	return row

func _close_settings() -> void:
	if settings_root != null:
		settings_root.visible = false

