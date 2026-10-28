extends Node3D

# Turret3D — first-person placeholder turret.
#
# Hierarchy (set up by Minigame1.tscn):
#   Turret3D
#   ├── BodyMesh        (BoxMesh cube)
#   └── BarrelPivot     ← this node is rotated to aim
#       └── BarrelMesh  (BoxMesh long box, extends along -Z)
#
# Aiming:
#   Parent scene calls `turret.aim_screen_pos = get_global_mouse_position()`
#   every frame. We convert that pixel to a 3D direction through the camera
#   and rotate BarrelPivot to point at a fixed distance along that ray.
#
# Recoil:
#   Parent calls `turret.fire()`. BarrelMesh slides back along +Z briefly.

@export var camera_path: NodePath
@export var barrel_pivot_path: NodePath
@export var barrel_mesh_path: NodePath

const AIM_LERP := 12.0         # higher = snappier aim tracking
const AIM_DISTANCE := 20.0     # where the barrel "looks at"
const RECOIL_PULL := 0.25      # units the barrel slides back on fire
const RECOIL_RECOVERY := 8.0   # how fast it returns (per second)

var aim_screen_pos: Vector2 = Vector2.ZERO

var _camera: Camera3D
var _barrel_pivot: Node3D
var _barrel_mesh: Node3D
var _barrel_rest_z: float = 0.0
var _recoil_offset: float = 0.0

func _ready():
	_camera = get_node_or_null(camera_path) as Camera3D
	_barrel_pivot = get_node_or_null(barrel_pivot_path) as Node3D
	_barrel_mesh = get_node_or_null(barrel_mesh_path) as Node3D
	if _barrel_mesh:
		_barrel_rest_z = _barrel_mesh.position.z

func fire():
	_recoil_offset = RECOIL_PULL

func _process(delta):
	_recoil_offset = lerpf(_recoil_offset, 0.0, delta * RECOIL_RECOVERY)
	if _barrel_mesh:
		_barrel_mesh.position.z = _barrel_rest_z + _recoil_offset

	_update_aim(delta)

func _update_aim(delta: float):
	if not _camera or not _barrel_pivot:
		return

	var vp_size := get_viewport().get_visible_rect().size
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		return

	# Screen pixel -> NDC (-1..1, with +Y up)
	var ndc := Vector2(
		(aim_screen_pos.x / vp_size.x) * 2.0 - 1.0,
		1.0 - (aim_screen_pos.y / vp_size.y) * 2.0
	)

	# NDC -> local camera ray
	var half_fov := deg_to_rad(_camera.fov * 0.5)
	var aspect := vp_size.x / vp_size.y
	var dir_local := Vector3(
		ndc.x * tan(half_fov) * aspect,
		ndc.y * tan(half_fov),
		-1.0
	).normalized()

	var dir_world := (_camera.global_transform.basis * dir_local).normalized()
	var aim_point := _camera.global_position + dir_world * AIM_DISTANCE

	var pivot_pos := _barrel_pivot.global_position
	var to_aim := aim_point - pivot_pos
	if to_aim.length_squared() < 0.0001:
		return

	# Smooth rotation toward the aim point
	var current_xform := _barrel_pivot.global_transform
	var target_xform := current_xform.looking_at(aim_point, Vector3.UP)
	var q_current := current_xform.basis.get_rotation_quaternion()
	var q_target := target_xform.basis.get_rotation_quaternion()
	var q_new := q_current.slerp(q_target, clampf(delta * AIM_LERP, 0.0, 1.0))
	_barrel_pivot.global_transform = Transform3D(Basis(q_new), pivot_pos)
