extends Node3D
## Twin-barrel cannon (see Turret3D.tscn). Seen from behind through the turret camera.
##
## Aiming:  the minigame sets `aim_screen_pos` (design-space pixels) every frame; the gun
##          pivot slerps toward that point.
## Firing:  fire() launches from ONE barrel and returns its muzzle position (world space);
##          the barrels alternate, one at a time. Each barrel has its own reload, recoil,
##          muzzle flash and heat glow.

@export var camera_path: NodePath
@export var fire_interval := 0.30          ## minimum time between shots (either barrel)
@export var barrel_reload := 0.62          ## time before the SAME barrel can fire again

const AIM_LERP := 12.0
const AIM_DISTANCE := 20.0
const RECOIL_PULL := 0.42
const RECOIL_RECOVERY := 9.0
const KICK := 0.05                         ## the whole gun pitches up a little per shot

var aim_screen_pos := Vector2.ZERO
var next_barrel := 0                       ## 0 = left, 1 = right

var _camera: Camera3D
var _cd := 0.0
var _charge := PackedFloat32Array([1.0, 1.0])
var _recoil := PackedFloat32Array([0.0, 0.0])
var _heat := PackedFloat32Array([0.0, 0.0])
var _flash_t := PackedFloat32Array([0.0, 0.0])
var _rest_z := PackedFloat32Array([0.0, 0.0])
var _kick := 0.0

@onready var _pivot: Node3D = $GunPivot
@onready var _barrels: Array[Node3D] = [$GunPivot/BarrelL, $GunPivot/BarrelR]
@onready var _barrel_meshes: Array[MeshInstance3D] = [$GunPivot/BarrelL/Barrel, $GunPivot/BarrelR/Barrel]
@onready var _muzzles: Array[Marker3D] = [$GunPivot/BarrelL/Muzzle, $GunPivot/BarrelR/Muzzle]
@onready var _flashes: Array[MeshInstance3D] = [$GunPivot/BarrelL/Flash, $GunPivot/BarrelR/Flash]
@onready var _lights: Array[OmniLight3D] = [$GunPivot/BarrelL/FlashLight, $GunPivot/BarrelR/FlashLight]


func _ready() -> void:
	_camera = get_node_or_null(camera_path) as Camera3D
	for i in 2:
		_rest_z[i] = _barrels[i].position.z
		_flashes[i].visible = false
		_lights[i].light_energy = 0.0


func can_fire() -> bool:
	return _cd <= 0.0 and _charge[next_barrel] >= 1.0


## 0..1 reload progress of a barrel (1 = ready).
func barrel_charge(i: int) -> float:
	return _charge[i]


## Fires the next barrel. Returns that barrel's muzzle position in world space.
func fire() -> Vector3:
	var i := next_barrel
	_cd = fire_interval
	_charge[i] = 0.0
	_recoil[i] = RECOIL_PULL
	_heat[i] = 1.0
	_flash_t[i] = 0.07
	_kick = KICK
	next_barrel = 1 - i
	return _muzzles[i].global_position


func _process(delta: float) -> void:
	_cd = maxf(0.0, _cd - delta)
	_kick = lerpf(_kick, 0.0, 1.0 - exp(-14.0 * delta))
	for i in 2:
		_charge[i] = minf(1.0, _charge[i] + delta / barrel_reload)
		_recoil[i] = lerpf(_recoil[i], 0.0, 1.0 - exp(-RECOIL_RECOVERY * delta))
		_heat[i] = maxf(0.0, _heat[i] - delta * 1.4)
		_flash_t[i] = maxf(0.0, _flash_t[i] - delta)
		_barrels[i].position.z = _rest_z[i] + _recoil[i]
		_flashes[i].visible = _flash_t[i] > 0.0
		_lights[i].light_energy = 6.0 if _flash_t[i] > 0.0 else 0.0
		var mat := (_barrel_meshes[i].mesh as CylinderMesh).material as StandardMaterial3D
		if mat != null:
			mat.emission_energy_multiplier = _heat[i] * 3.0
	_update_aim(delta)


func _update_aim(delta: float) -> void:
	if _camera == null:
		return
	var vp_size := get_viewport().get_visible_rect().size
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		return

	# Screen pixel -> NDC (-1..1, +Y up) -> a ray through the camera.
	var ndc := Vector2(
		(aim_screen_pos.x / vp_size.x) * 2.0 - 1.0,
		1.0 - (aim_screen_pos.y / vp_size.y) * 2.0
	)
	var half_fov := deg_to_rad(_camera.fov * 0.5)
	var aspect := vp_size.x / vp_size.y
	var dir_local := Vector3(ndc.x * tan(half_fov) * aspect, ndc.y * tan(half_fov), -1.0).normalized()
	var dir_world := (_camera.global_transform.basis * dir_local).normalized()
	var aim_point := _camera.global_position + dir_world * AIM_DISTANCE

	var pivot_pos := _pivot.global_position
	if (aim_point - pivot_pos).length_squared() < 0.0001:
		return
	var current := _pivot.global_transform
	var target := current.looking_at(aim_point, Vector3.UP)
	var q_new := current.basis.get_rotation_quaternion().slerp(
		target.basis.get_rotation_quaternion(), clampf(delta * AIM_LERP, 0.0, 1.0))
	_pivot.global_transform = Transform3D(Basis(q_new), pivot_pos)
	_pivot.rotate_object_local(Vector3.RIGHT, _kick)          # muzzle climb
