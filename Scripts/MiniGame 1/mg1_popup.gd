class_name MG1Popup
extends Node2D
## Floating score text ("+10", "DOUBLE KILL  +10"). Frees itself.

const DURATION := 0.9

var text := ""
var color := Color.WHITE
var font_size := 30

var _t := 0.0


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
	var y := -60.0 * k
	draw_set_transform(Vector2(0.0, y), 0.0, Vector2.ONE * pop)
	draw_string_outline(font, Vector2(-200.0, 0.0), text, HORIZONTAL_ALIGNMENT_CENTER, 400, font_size, 8, Color(0, 0, 0, a))
	draw_string(font, Vector2(-200.0, 0.0), text, HORIZONTAL_ALIGNMENT_CENTER, 400, font_size, Color(color.r, color.g, color.b, a))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
