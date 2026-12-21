class_name Player
extends CharacterBody2D
## The soldier in the exoskeleton. Faces right, shotgun (limited ammo) or knife (melee).
## Shotgun kills rarely drop ammo, knife kills often do - so you have to get close.

signal ammo_changed(current: int, max: int)        # Used for UI
signal health_changed(current: int, max: int)
signal score_changed(new_score: int)
signal weapon_changed(weapon: int)
signal shot_fired                                  # camera shake / effects
signal hurt                                        # took a hit (red flash, shake)
signal enemy_killed(weapon_type: String, points: int, pos: Vector2)
signal died

var score: int = 0

enum Weapon { SHOTGUN, KNIFE }

@export var move_speed: float = 300.0

@export_group("Ammo / health")
@export var max_ammo: int = 8
@export var max_health: int = 3
var current_ammo: int = 8

@export_group("Effects")
@export var tracer_scene: PackedScene

@onready var rig: ProceduralHumanoid = $Rig
@onready var invuln_timer: Timer = $InvulnTimer
@onready var hurtbox: Area2D = $Hurtbox

@onready var shotgun: Sprite2D = $Rig/Body/ArmR/Upper/Lower/Hand/WeaponHolder/Shotgun
@onready var knife: Sprite2D = $Rig/Body/ArmR/Upper/Lower/Hand/WeaponHolder/Knife
@onready var muzzle_flash: Polygon2D = $Rig/Body/ArmR/Upper/Lower/Hand/WeaponHolder/MuzzleFlash
@onready var weapon_holder: Node2D = $Rig/Body/ArmR/Upper/Lower/Hand/WeaponHolder

var health: int = 3
var is_invulnerable: bool = false

# Armory upgrades (UpgradeManager) turn these multipliers on; 1.0 = no upgrade.
var _spread_scale: float = 1.0
var _knife_reach_scale: float = 1.0
var _hit_tween: Tween = null

var current_weapon: Weapon = Weapon.SHOTGUN
## Tilt of the weapon in screen space, relative to the way the soldier faces (radians, negative = barrel / blade up).
## The weapon ignores how the hand is rotated, so it always points the way it should.
var weapon_angle: float = 0.0
const KNIFE_IDLE_ANGLE := -0.35
## Where the supporting (left) hand sits compared to the right hand when holding the shotgun: on the pump.
const GUN_FOREND := Vector2(43, -1)
## -1 (left) .. 1 (right), set by the on-screen buttons. Keyboard movement is added on top.
var touch_move_x: float = 0.0
var is_attacking: bool = false

func _ready() -> void:
	process_priority = 100       # orient the weapon AFTER the rig has moved the hand this frame
	_apply_armory_upgrades()
	health = max_health
	current_ammo = max_ammo
	invuln_timer.timeout.connect(_on_invuln_timer_timeout)
	muzzle_flash.visible = false
	_equip_weapon(Weapon.SHOTGUN)
	rig.set_facing(1)

	# Initialize UI
	ammo_changed.emit(current_ammo, max_ammo)
	health_changed.emit(health, max_health)

## Armory upgrades, applied on top of the values set in the editor. The player is created
## fresh every run, so they never stack. Reads the ACTIVE level, so switching a level off in
## the Armory menu really switches it off here.
func _apply_armory_upgrades() -> void:
	max_ammo += int(UpgradeManager.get_active_stat("armory_magazine", "ammo_capacity"))
	max_health += int(UpgradeManager.get_active_stat("armory_plating", "max_health"))
	move_speed *= 1.0 + UpgradeManager.get_active_stat("armory_boots", "move_speed") / 100.0
	invuln_timer.wait_time *= 1.0 + UpgradeManager.get_active_stat("armory_plating", "recovery") / 100.0
	_spread_scale = 1.0 + UpgradeManager.get_active_stat("armory_choke", "pellet_spread") / 100.0
	_knife_reach_scale = 1.0 + UpgradeManager.get_active_stat("armory_blade", "knife_reach") / 100.0

func _add_score(amount: int) -> void:
	score += amount
	score_changed.emit(score)

func _physics_process(_delta: float) -> void:
	if health <= 0: return

	var input_x := 0.0
	if Input.is_action_pressed("ui_right") or Input.is_key_pressed(KEY_D):
		input_x += 1.0
	if Input.is_action_pressed("ui_left") or Input.is_key_pressed(KEY_A):
		input_x -= 1.0

	input_x = clampf(input_x + touch_move_x, -1.0, 1.0)

	velocity = Vector2(input_x * move_speed, 0)
	move_and_slide()
	rig.walk_speed = velocity.x

	if not is_attacking:
		_update_idle_pose()

func _process(_delta: float) -> void:
	if health <= 0: return
	_orient_weapon()

## Puts the weapon at the hand but with its own angle, mirrored when the soldier faces left.
func _orient_weapon() -> void:
	var f := 1.0 if rig.facing == 1 else -1.0
	var ps := (weapon_holder.get_parent() as Node2D).global_scale.abs()
	var a := weapon_angle
	weapon_holder.global_transform = Transform2D(Vector2(f * cos(a), sin(a)) * ps.x, Vector2(-f * sin(a), cos(a)) * ps.y, weapon_holder.global_position)

func _update_idle_pose() -> void:
	if current_weapon == Weapon.SHOTGUN:
		rig.set_hand_target("right", Vector2(45, 20))
		rig.set_hand_target("left", Vector2(45, 20) + GUN_FOREND)
	else:
		rig.set_hand_target("right", Vector2(20, 40))
		rig.clear_hand_target("left")

func _equip_weapon(weapon: Weapon) -> void:
	current_weapon = weapon
	shotgun.visible = weapon == Weapon.SHOTGUN
	knife.visible = weapon == Weapon.KNIFE
	weapon_angle = 0.0 if weapon == Weapon.SHOTGUN else KNIFE_IDLE_ANGLE
	weapon_changed.emit(int(weapon))

# --- Ammo Logic ---
func add_ammo(amount: int) -> bool:
	if current_ammo >= max_ammo:
		return false # Cannot pick up if full

	current_ammo = mini(current_ammo + amount, max_ammo)
	ammo_changed.emit(current_ammo, max_ammo)
	return true

# --- Attack Logic ---
func _unhandled_input(event: InputEvent) -> void:
	if health <= 0: return

	# Shoot = left click / Space, swing the knife = right click / F.
	if event is InputEventMouseButton and event.pressed:
		# Taps on a touchscreen also arrive as emulated mouse clicks; the on-screen buttons handle those.
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			attack_with(Weapon.SHOTGUN)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			attack_with(Weapon.KNIFE)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE:
			attack_with(Weapon.SHOTGUN)
		elif event.keycode == KEY_F:
			attack_with(Weapon.KNIFE)

## Switches to the weapon and attacks with it in one go (keyboard, mouse and touch buttons all use this).
func attack_with(weapon: Weapon) -> void:
	if is_attacking or health <= 0: return
	if weapon == Weapon.SHOTGUN and current_ammo <= 0:
		return # Can't fire without ammo (the HUD shows empty shells)
	if current_weapon != weapon:
		_equip_weapon(weapon)
		_update_idle_pose()  # the attack animations start from this pose
	_attack()

func _attack() -> void:
	if is_attacking or health <= 0: return
	if current_weapon == Weapon.SHOTGUN: _fire_shotgun()
	elif current_weapon == Weapon.KNIFE: _swing_knife()

func _fire_shotgun() -> void:
	if current_ammo <= 0:
		return # Can't fire without ammo (the HUD shows empty shells)

	current_ammo -= 1
	ammo_changed.emit(current_ammo, max_ammo)

	is_attacking = true
	shot_fired.emit()
	_flash_muzzle()

	_fire_shotgun_pellets()

	var tween := create_tween()
	tween.tween_method(_set_hand_target_x, 45.0, 30.0, 0.05)
	tween.tween_method(_set_hand_target_x, 30.0, 45.0, 0.15)

	var kick := create_tween()      # the barrel jumps up a little
	kick.tween_property(self, "weapon_angle", -0.14, 0.05)
	kick.tween_property(self, "weapon_angle", 0.0, 0.15)

	await get_tree().create_timer(0.2).timeout
	is_attacking = false
	_update_idle_pose()

func _flash_muzzle() -> void:
	muzzle_flash.visible = true
	muzzle_flash.rotation = randf_range(-0.12, 0.12)
	await get_tree().create_timer(0.05).timeout
	if is_instance_valid(muzzle_flash):
		muzzle_flash.visible = false

func _fire_shotgun_pellets() -> void:
	var space_state = get_world_2d().direct_space_state
	var origin = muzzle_flash.global_position
	var facing_dir = 1.0 if rig.facing == 1 else -1.0

	for i in range(6):
		var angle_offset = deg_to_rad(randf_range(-2.5, 2.5) * _spread_scale)
		var dir = Vector2.RIGHT.rotated(angle_offset) * facing_dir
		var max_dist = 1500.0
		var end_pos = origin + dir * max_dist

		var query = PhysicsRayQueryParameters2D.create(origin, end_pos, 1)
		query.collide_with_areas = true
		query.collide_with_bodies = true
		query.exclude = [self]

		var result = space_state.intersect_ray(query)
		var hit_pos = end_pos
		var hit_enemy := false

		if result:
			hit_pos = result.position
			var collider = result.collider
			var enemy = collider if collider.has_method("take_damage") else collider.get_parent()
			if enemy and enemy.has_method("take_damage"):
				hit_enemy = true
				# If take_damage returns true, the enemy died. Award 10 points.
				if enemy.take_damage(1, "shotgun"):
					_add_score(10)
					enemy_killed.emit("shotgun", 10, enemy.global_position)

		_spawn_tracer(origin, hit_pos, hit_enemy)

func _spawn_tracer(from: Vector2, to: Vector2, hit_enemy: bool) -> void:
	if tracer_scene == null:
		return
	var tracer := tracer_scene.instantiate() as MG2Tracer
	tracer.setup(from, to, hit_enemy)
	get_parent().add_child(tracer)

func _swing_knife() -> void:
	is_attacking = true

	var tween := create_tween()
	var windup_pos := Vector2(-10, 30)
	var strike_pos := Vector2(80, 10)

	var start_pos = rig._aim_override_r
	if start_pos == Vector2.INF: start_pos = Vector2(20, 40)

	tween.tween_method(func(pos): rig.set_hand_target("right", pos), start_pos, windup_pos, 0.1)
	tween.tween_method(func(pos): rig.set_hand_target("right", pos), windup_pos, strike_pos, 0.1)

	tween.tween_callback(_check_knife_hit)

	var blade := create_tween()     # blade up on the wind-up, level on the thrust, back to its guard angle
	blade.tween_property(self, "weapon_angle", -1.0, 0.1)
	blade.tween_property(self, "weapon_angle", 0.05, 0.1)
	blade.tween_property(self, "weapon_angle", KNIFE_IDLE_ANGLE, 0.2)

	tween.tween_callback(_update_idle_pose)
	tween.tween_interval(0.1)
	tween.tween_callback(func(): is_attacking = false)

func _check_knife_hit() -> void:
	var space_state = get_world_2d().direct_space_state
	var facing_dir = 1.0 if rig.facing == 1 else -1.0

	var shape = RectangleShape2D.new()
	shape.size = Vector2(150.0 * _knife_reach_scale, 100)

	var params = PhysicsShapeQueryParameters2D.new()
	params.shape = shape
	# Longer reach grows the box forward only: its back edge stays where it was
	var forward := 60.0 + 75.0 * (_knife_reach_scale - 1.0)
	params.transform = Transform2D(0, global_position + Vector2(forward * facing_dir, -90))
	params.collision_mask = 1
	params.collide_with_areas = true
	params.collide_with_bodies = true
	params.exclude = [self]

	var results = space_state.intersect_shape(params, 32)
	var hit_enemies = []

	for res in results:
		var collider = res.collider
		var enemy = collider if collider.has_method("take_damage") else collider.get_parent()

		if enemy and enemy.has_method("take_damage") and not hit_enemies.has(enemy):
			hit_enemies.append(enemy)
			# If take_damage returns true, the enemy died. Award 25 points.
			if enemy.take_damage(3, "knife"):
				_add_score(25)
				enemy_killed.emit("knife", 25, enemy.global_position)

func _set_hand_target_x(x: float) -> void:
	var current_target = rig._aim_override_r
	if current_target == Vector2.INF: current_target = Vector2(45, 20)
	current_target.x = x
	rig.set_hand_target("right", current_target)
	if current_weapon == Weapon.SHOTGUN:
		rig.set_hand_target("left", current_target + GUN_FOREND)    # the pump hand follows the recoil

func take_damage(amount: int = 1, source_pos: Vector2 = Vector2.ZERO) -> void:
	if is_invulnerable or health <= 0: return

	health -= amount
	health_changed.emit(health, max_health)
	hurt.emit()
	is_invulnerable = true
	invuln_timer.start()

	if _hit_tween and _hit_tween.is_valid(): _hit_tween.kill()
	rig.modulate.a = 1.0

	_hit_tween = create_tween()
	_hit_tween.set_loops(5)
	_hit_tween.tween_property(rig, "modulate:a", 0.3, 0.1)
	_hit_tween.tween_property(rig, "modulate:a", 1.0, 0.1)

	if health <= 0:
		var knockback_dir := -1.0
		if source_pos != Vector2.ZERO:
			knockback_dir = signf(global_position.x - source_pos.x)
		die(knockback_dir)

func die(knockback_dir: float) -> void:
	set_physics_process(false)
	hurtbox.set_deferred("monitoring", false)
	$CollisionShape2D.set_deferred("disabled", true)
	muzzle_flash.visible = false

	# The camera now lives in the minigame scene (it keeps looking at the ragdoll).
	rig.play_death(knockback_dir)
	died.emit()

func _on_invuln_timer_timeout() -> void:
	is_invulnerable = false
	rig.modulate.a = 1.0
