extends Control

const TOWER := preload("res://assets/ui/night_tower.svg")

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)

func _draw() -> void:
	var tall := size.y > size.x
	var zoom := maxf(size.x / 480.0, size.y / 1300.0) if tall else maxf(size.x / 960.0, size.y / 600.0)
	var anchor := Vector2(size.x * (0.5 if tall else 0.74), size.y * (0.18 if tall else 0.4))
	var top := anchor - Vector2(710, 240) * zoom
	var art_size := Vector2(960, 600) * zoom
	top.x = clampf(top.x, size.x - art_size.x, 0)
	top.y = minf(top.y, 0)
	draw_rect(Rect2(Vector2.ZERO, size), Color("#0c1124"))
	draw_texture_rect(TOWER, Rect2(top, art_size), false)
	for i in 83:
		var point := Vector2(fmod(i * 193.0, 960.0), fmod(i * i * 41.0, 300.0))
		if point.x > 640 and point.x < 860:
			continue
		var p := top + point * zoom
		var d := zoom * (1.5 if i % 7 else 4.0)
		draw_line(p - Vector2.UP * d, p + Vector2.UP * d, Color("#ffe4aa99"), zoom)
		draw_line(p - Vector2.RIGHT * d, p + Vector2.RIGHT * d, Color("#ffe4aa99"), zoom)
	if tall:
		for i in 48:
			var y := (0.27 + i * 0.003) * size.y
			draw_rect(Rect2(0, y, size.x, size.y * 0.003 + 0.1), Color("#0c1124", (i + 1.0) / 48))
		draw_rect(Rect2(0, size.y * 0.414, size.x, size.y * 0.586), Color("#0c1124"))
