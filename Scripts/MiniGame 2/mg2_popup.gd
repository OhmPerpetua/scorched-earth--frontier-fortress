class_name MG2Popup
extends Node2D
## Floating "+10" style text. Frees itself.

const DURATION := 0.9

var text: String = ""
var color: Color = Color.WHITE
var font_size: int = 30

var _t: float = 0.0

func _ready() -> void:
	z_index = 20

func _process(delta: float) -> void:
	_t += delta
	if _t >= DURATION:
		queue_free()
		return
	queue_redraw()

func _draw() -> void:
	var k := _t / DURATION
	var a := 1.0 - maxf(0.0, (k - 0.55) / 0.45)
	var pop := 1.0 + 0.25 * (1.0 - smoothstep(0.0, 0.15, k))
	var font := ThemeDB.fallback_font
	draw_set_transform(Vector2(0.0, -70.0 * k), 0.0, Vector2.ONE * pop)
	draw_string_outline(font, Vector2(-200.0, 0.0), text, HORIZONTAL_ALIGNMENT_CENTER, 400, font_size, 8, Color(0, 0, 0, a))
	draw_string(font, Vector2(-200.0, 0.0), text, HORIZONTAL_ALIGNMENT_CENTER, 400, font_size, Color(color.r, color.g, color.b, a))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
