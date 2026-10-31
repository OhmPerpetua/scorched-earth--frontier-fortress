extends Node2D

# Draws a simple sky + ground backdrop with a horizon line.
# Placed inside Game, before targets, so it renders behind everything.
#
# NOTE: HORIZON_RATIO is duplicated in minigame_1.gd. If you change it
# here, change it there too — otherwise targets will spawn either
# floating in the sky or already halfway down the ground.

const HORIZON_RATIO := 0.15
const SKY_COLOR := Color(0.42, 0.55, 0.72)
const GROUND_COLOR := Color(0.30, 0.26, 0.20)
const HORIZON_GLOW := Color(0.55, 0.60, 0.68)

func _ready():
	get_viewport().size_changed.connect(queue_redraw)

func _draw():
	var vp := get_viewport_rect().size
	var horizon_y := vp.y * HORIZON_RATIO

	draw_rect(Rect2(0, 0, vp.x, horizon_y), SKY_COLOR)
	draw_rect(Rect2(0, horizon_y, vp.x, vp.y - horizon_y), GROUND_COLOR)

	# Soft horizon glow
	draw_rect(Rect2(0, horizon_y - 2.0, vp.x, 4.0), HORIZON_GLOW)

	# A few distant silhouettes on the horizon for depth
	var silhouette_color := Color(0.22, 0.22, 0.26)
	for i in 6:
		var x := vp.x * (0.05 + i * 0.16) + (i * 47) % 60
		var w := 40.0 + (i * 23) % 50
		var h := 20.0 + (i * 37) % 30
		draw_rect(Rect2(x, horizon_y - h, w, h), silhouette_color)
