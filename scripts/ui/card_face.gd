extends Control
## The button owns input; only this non-interactive face moves.
const TowerUI = preload("res://scripts/ui/skin.gd")
var accent: Color
var selected: bool
var art_height: float
var art: Texture2D
var lift: Tween
var hover := 0.0
var reveal := 1.0
var spec: bool

func setup(button: Button, card: Dictionary, chosen: bool, tall: bool, texture: Texture2D) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	accent = TowerUI.accent(card)
	art = texture
	art_height = 220.0 if tall else 112.0
	selected = chosen
	spec = card.get("cardType") == "spec"
	button.mouse_entered.connect(_lift.bind(1.0))
	button.mouse_exited.connect(_lift.bind(0.0))
	button.button_down.connect(_lift.bind(-0.4))
	button.button_up.connect(_lift.bind(0.0))

func _lift(target: float) -> void:
	if lift:
		lift.kill()
	lift = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	lift.tween_method(_set_hover, hover, target, 0.12)

func _set_hover(value: float) -> void:
	hover = value
	position.y = -4.0 * hover
	queue_redraw()

func deal(delay: float) -> void:
	reveal = 0.0
	var tw := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_method(_set_reveal, 0.0, 1.0, 0.32).set_delay(delay)

func _set_reveal(value: float) -> void:
	reveal = value
	queue_redraw()

func _star(p: Vector2, d: float, col: Color) -> void:
	if d < 0.8:
		return
	var points := PackedVector2Array()
	for i in 8:
		points.append(p + Vector2.from_angle(i * PI / 4) * d * (1.0 if i % 2 == 0 else 0.3))
	draw_colored_polygon(points, col)

func _draw() -> void:
	if size.x < 60 or size.y < 60:
		return
	var rim := TowerUI.GOLD if selected else accent
	var edge := rim.lerp(TowerUI.PANEL, 0.0 if selected else 0.36 - hover * 0.3)
	var frame := TowerUI.box(TowerUI.PANEL.lerp(accent, 0.05 + hover * 0.05), edge, 12, 3 if selected else 2)
	frame.shadow_color = Color(rim, 0.33) if selected else Color(0, 0, 0, 0.36)
	frame.shadow_size = 9 if selected else 4
	frame.shadow_offset = Vector2(0, 3)
	draw_style_box(frame, Rect2(Vector2.ZERO, size))
	var height := art_height
	var center := Vector2(size.x * 0.5, height * 0.5 + 6.0)
	var radius := height * 0.4
	var window := Rect2(6, 6, size.x - 12, height)
	draw_style_box(TowerUI.box(TowerUI.INK.lerp(accent, 0.11), Color.TRANSPARENT, 8, 0), window)
	for i in range(10, 0, -1):
		draw_circle(center, radius * (0.25 + 0.098 * i), Color(accent, 0.045))
	for i in 24:
		var angle := i * TAU / 24
		var ray := Vector2.from_angle(angle)
		var tip := minf(radius * 1.8, (center.x - 12) / maxf(0.01, absf(ray.x)))
		tip = minf(tip, radius * 1.21 / maxf(0.01, absf(ray.y)))
		draw_colored_polygon(PackedVector2Array([center, center + ray * tip, center + ray.rotated(0.08) * radius]), Color(accent, 0.12))
		var p := Vector2(14 + fmod(47.0 * i, size.x - 28), 14 + fmod(67.0 * i, height - 16))
		_star(p, 1.5 + (i % 4), Color(accent, 0.55))
	draw_arc(center, radius, 0, TAU, 64, Color(accent, 0.5), 1.5, true)
	for i in (8 if spec else 4):
		var a := i * TAU / (8 if spec else 4)
		draw_arc(center, radius * 1.12, a + 0.08, a + 0.65, 16, Color(accent, 0.65), 2, true)
		_star(center + Vector2.from_angle(a) * radius * 1.12, 5, rim)
	var d := height * (0.95 + hover * 0.07 + (0.045 if selected else 0.0) - 0.38 * (1.0 - reveal))
	var art_rect := Rect2(center - Vector2.ONE * d * 0.5, Vector2.ONE * d)
	draw_texture_rect(art, Rect2(art_rect.position + Vector2(0, 4), art_rect.size), false, Color(0.02, 0.02, 0.1, 0.5))
	draw_texture_rect(art, art_rect, false)
	if reveal < 1.0:
		for i in 8:
			var dir := Vector2.from_angle(TAU * i / 8 + 0.25)
			_star(center + dir * radius * (0.4 + reveal * 0.8), 9 * (1.0 - reveal), TowerUI.TEXT)
	draw_line(Vector2(14, height + 6), Vector2(size.x - 14, height + 6), Color(rim, 0.68), 1)
	_star(Vector2(center.x, height + 6), 6, rim)
