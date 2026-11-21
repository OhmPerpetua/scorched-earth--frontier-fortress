class_name MG5HitFx
extends Node2D
## Expanding ring + floating text for hits, blocks and dodges. Frees itself.

const DURATION := 0.7

var text := ""
var color := Color.WHITE
var radius := 50.0
var font_size := 36

var _t := 0.0


func _process(delta: float) -> void:
	_t += delta
	if _t >= DURATION:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var k := _t / DURATION
	var r := radius * (1.0 - pow(1.0 - k, 3.0))
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 40, Color(color.r, color.g, color.b, 1.0 - k), 5.0 * (1.0 - k) + 1.0, true)
	if text != "":
		var font := ThemeDB.fallback_font
		var y := -radius * 0.6 - 70.0 * k
		var a := 1.0 - maxf(0.0, (k - 0.5) * 2.0)
		draw_string_outline(font, Vector2(-150.0, y), text, HORIZONTAL_ALIGNMENT_CENTER, 300, font_size, 8, Color(0, 0, 0, a))
		draw_string(font, Vector2(-150.0, y), text, HORIZONTAL_ALIGNMENT_CENTER, 300, font_size, Color(color.r, color.g, color.b, a))
