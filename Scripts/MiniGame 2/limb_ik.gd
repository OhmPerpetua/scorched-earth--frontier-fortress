class_name LimbIK
extends Node2D

@export var upper_length: float = 45.0
@export var lower_length: float = 45.0
@export var bend_direction: int = 1
@export var sprite_thickness: float = 14.0

@onready var upper: Node2D = $Upper
@onready var lower: Node2D = $Upper/Lower
@onready var upper_sprite: Sprite2D = $Upper/Sprite
@onready var lower_sprite: Sprite2D = $Upper/Lower/Sprite

var target_position: Vector2 = Vector2.ZERO

func _ready() -> void:
	# 1. Position the bones and sprites
	$Upper.position = Vector2.ZERO
	$Upper/Sprite.position = Vector2(upper_length * 0.5, 0)

	$Upper/Lower.position = Vector2(upper_length, 0)
	$Upper/Lower/Sprite.position = Vector2(lower_length * 0.5, 0)
	$Upper/Lower/Hand.position = Vector2(lower_length, 0)

	# 2. No-texture fallback: a flat block in the rig's placeholder colour (neon pink by default)
	var fallback := Color(1.0, 0.0, 1.0, 1.0)
	var rig = get_parent().get_parent() if get_parent() != null else null
	if rig != null and "placeholder_color" in rig:
		fallback = rig.placeholder_color
	_ensure_texture($Upper/Sprite, upper_length, sprite_thickness, fallback)
	_ensure_texture($Upper/Lower/Sprite, lower_length, sprite_thickness, fallback)

func _ensure_texture(sprite: Sprite2D, length: float, thickness: float, color: Color) -> void:
	if sprite.texture == null:
		# 1x1 pixel stretched to the exact bone size
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(color)
		sprite.texture = ImageTexture.create_from_image(img)
		sprite.scale = Vector2(length, thickness)

## Swap in real textures. They are drawn along +X (the bone direction), centred on the bone,
## at their natural size - so a texture should be exactly bone-length wide.
func set_textures(upper_tex: Texture2D, lower_tex: Texture2D) -> void:
	if upper_tex != null:
		upper_sprite.texture = upper_tex
		upper_sprite.scale = Vector2.ONE
	if lower_tex != null:
		lower_sprite.texture = lower_tex
		lower_sprite.scale = Vector2.ONE

func solve() -> void:
	# SAFETY CHECK: If the target becomes NaN, stop solving immediately
	if is_nan(target_position.x) or is_nan(target_position.y):
		return

	var to_target := target_position
	var raw := to_target.length()
	var max_reach := upper_length + lower_length - 0.01
	var min_reach: float = absf(upper_length - lower_length) + 0.01
	var dist := clampf(raw, min_reach, max_reach)
	var dir := to_target / raw if raw > 0.001 else Vector2.DOWN

	# Law of cosines at the root
	var cos_root := (upper_length * upper_length + dist * dist - lower_length * lower_length) \
					/ (2.0 * upper_length * dist)
	var root_offset := acos(clampf(cos_root, -1.0, 1.0))

	var upper_angle := dir.angle() + root_offset * bend_direction
	var knee := Vector2(cos(upper_angle), sin(upper_angle)) * upper_length
	var lower_angle := (to_target - knee).angle()

	upper.rotation = upper_angle
	lower.rotation = lower_angle - upper_angle
