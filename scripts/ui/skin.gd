extends RefCounted
## Shared palette and controls for the tower's night / gold interface.
const INK := Color("#0c1124")
const PANEL := Color("#18213c")
const EDGE := Color("#445277")
const TEXT := Color("#fff4d8")
const MUTED := Color("#b5c6e5")
const GOLD := Color("#ffcf72")
const MINT := Color("#70ffca")
const RED := Color("#ff958e")
const CORE := preload("res://assets/cards/core.svg")

static func box(bg: Color, edge: Color, radius: int = 8, line: int = 1, pad: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = edge
	sb.set_corner_radius_all(radius)
	sb.set_border_width_all(line)
	sb.set_content_margin_all(pad)
	return sb

static func button(btn: Button, primary: bool = false, danger: bool = false) -> void:
	var bg := GOLD if primary else Color("#452538") if danger else Color("#222f50")
	var border := Color("#fff0ad") if primary else Color("#8f4658") if danger else EDGE
	var fg := Color("#321e21") if primary else Color("#ffbeb0") if danger else TEXT
	for state in ["normal", "hover", "pressed"]:
		var fill := bg.lightened(0.16) if state == "hover" else bg.darkened(0.12) if state == "pressed" else bg
		var sb := box(fill, border.lightened(0.45) if state == "hover" else border, 7, 1, 3)
		if primary:
			sb.shadow_color = Color("#985126")
			sb.shadow_offset = Vector2(0, 1 if state == "pressed" else 3)
			sb.shadow_size = 1
		btn.add_theme_stylebox_override(state, sb)
	btn.add_theme_stylebox_override("focus", box(Color.TRANSPARENT, Color.WHITE, 7, 2))
	for key in ["font_color", "font_hover_color", "font_pressed_color"]:
		btn.add_theme_color_override(key, fg)

static func icon(tex: Texture2D, width: int) -> TextureRect:
	var ic := TextureRect.new()
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ic.texture = tex
	ic.custom_minimum_size = Vector2(width, width)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return ic

static func accent(card: Dictionary) -> Color:
	if card.get("cardType") == "spec":
		return GOLD
	match card.get("id"):
		"atk_boost", "blast", "charge": return Color("#ff9366")
		"aspd_boost": return Color("#ffda62")
		"hp_boost": return Color("#ff829d")
		"move_boost", "cycle": return Color("#5eeed3")
		"pierce", "bounce", "fate": return Color("#d69aff")
		_: return Color("#74d5ff")
