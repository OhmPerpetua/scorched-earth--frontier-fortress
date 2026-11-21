class_name MG5Cockpit
extends Node2D
## Cockpit frame + damage overlays. Head damage cracks the glass and makes the view glitch;
## hits flash the screen red.

var _head := 1.0
var _flash := 0.0

@onready var _cracks: Sprite2D = $Cracks
@onready var _hit_flash: ColorRect = $HitFlash
@onready var _glitch: ColorRect = $Glitch


func _ready() -> void:
	set_damage(1.0)


func set_damage(head_frac: float) -> void:
	_head = head_frac
	_cracks.modulate.a = clampf((0.85 - head_frac) * 1.7, 0.0, 1.0)


func flash(strength: float = 0.6) -> void:
	_flash = maxf(_flash, strength)


func _process(delta: float) -> void:
	_flash = maxf(0.0, _flash - delta * 2.5)
	_hit_flash.color.a = _flash * 0.55
	if _head < 0.4 and randf() < 0.07:
		_glitch.color.a = randf_range(0.08, 0.35) * (1.0 - _head)
	else:
		_glitch.color.a = move_toward(_glitch.color.a, 0.0, delta * 3.0)
