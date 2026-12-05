extends Node3D

# Loading circle shown in front of a building while it is under construction.
# Building.gd adds this scene, calls set_progress() and frees it when construction is done.

@onready var ring: MeshInstance3D = $Ring
@onready var label: Label3D = $Label

var _shown_progress: float = 0.0
var _tween: Tween


## done = current step, total = steps needed. The ring fills smoothly to done/total.
func set_progress(done: int, total: int) -> void:
	label.text = "%d/%d" % [done, total]
	var target := clampf(float(done) / float(maxi(total, 1)), 0.0, 1.0)
	if is_equal_approx(target, _shown_progress):
		return
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_method(_apply_fill, _shown_progress, target, 0.5)
	_shown_progress = target


func _apply_fill(value: float) -> void:
	var material := ring.material_override as ShaderMaterial
	if material:
		material.set_shader_parameter("progress", value)
