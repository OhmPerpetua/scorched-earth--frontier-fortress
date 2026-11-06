class_name Player
extends CharacterBody2D

enum Weapon { SHOTGUN, KNIFE }

@export var move_speed: float = 300.0

@onready var rig: ProceduralHumanoid = $Rig
@onready var invuln_timer: Timer = $InvulnTimer
@onready var hurtbox: Area2D = $Hurtbox

# Weapon Nodes
@onready var shotgun: Polygon2D = $Rig/Body/ArmR/Upper/Lower/Hand/WeaponHolder/Shotgun
@onready var knife: Polygon2D = $Rig/Body/ArmR/Upper/Lower/Hand/WeaponHolder/Knife

var health: int = 3
var is_invulnerable: bool = false
var _hit_tween: Tween = null 

var current_weapon: Weapon = Weapon.SHOTGUN
var is_attacking: bool = false

func _ready() -> void:
	invuln_timer.timeout.connect(_on_invuln_timer_timeout)
	_equip_weapon(Weapon.SHOTGUN)
	# LOCK ROTATION: Player permanently faces right
	rig.set_facing(1)

func _physics_process(_delta: float) -> void:
	if health <= 0: return

	var input_x := 0.0
	if Input.is_action_pressed("ui_right") or Input.is_key_pressed(KEY_D):
		input_x += 1.0
	if Input.is_action_pressed("ui_left") or Input.is_key_pressed(KEY_A):
		input_x -= 1.0
		
	velocity = Vector2(input_x * move_speed, 0)
	move_and_slide()

	rig.walk_speed = velocity.x 

	if Input.is_key_pressed(KEY_1) and current_weapon != Weapon.SHOTGUN:
		_equip_weapon(Weapon.SHOTGUN)
	if Input.is_key_pressed(KEY_2) and current_weapon != Weapon.KNIFE:
		_equip_weapon(Weapon.KNIFE)

	if not is_attacking:
		_update_idle_pose()

func _update_idle_pose() -> void:
	if current_weapon == Weapon.SHOTGUN:
		rig.set_hand_target("right", Vector2(45, 20))
		rig.set_hand_target("left", Vector2(30, 15))
	else:
		rig.set_hand_target("right", Vector2(20, 40))
		rig.clear_hand_target("left")

func _equip_weapon(weapon: Weapon) -> void:
	current_weapon = weapon
	if current_weapon == Weapon.SHOTGUN:
		shotgun.visible = true
		knife.visible = false
	elif current_weapon == Weapon.KNIFE:
		shotgun.visible = false
		knife.visible = true

# --- Attack Logic ---
func _unhandled_input(event: InputEvent) -> void:
	if health <= 0: return

	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_attack()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_SPACE:
		_attack()

func _attack() -> void:
	if is_attacking or health <= 0: return
	
	if current_weapon == Weapon.SHOTGUN:
		_fire_shotgun()
	elif current_weapon == Weapon.KNIFE:
		_swing_knife()

func _fire_shotgun() -> void:
	is_attacking = true
	print("BANG!") 
	
	var tween := create_tween()
	tween.tween_method(_set_hand_target_x, 45.0, 30.0, 0.05)
	tween.tween_method(_set_hand_target_x, 30.0, 45.0, 0.15)
	
	await get_tree().create_timer(0.2).timeout
	is_attacking = false
	_update_idle_pose()

func _swing_knife() -> void:
	is_attacking = true
	print("SWISH!") 
	
	var tween := create_tween()
	var windup_pos := Vector2(-10, 30)
	var strike_pos := Vector2(80, 10)
	
	var start_pos = rig._aim_override_r
	if start_pos == Vector2.INF:
		start_pos = Vector2(20, 40)
	
	tween.tween_method(func(pos): rig.set_hand_target("right", pos), start_pos, windup_pos, 0.1)
	tween.tween_method(func(pos): rig.set_hand_target("right", pos), windup_pos, strike_pos, 0.1)
	
	tween.tween_callback(_update_idle_pose)
	tween.tween_interval(0.1)
	tween.tween_callback(func(): is_attacking = false)

func _set_hand_target_x(x: float) -> void:
	var current_target = rig._aim_override_r
	if current_target == Vector2.INF:
		current_target = Vector2(45, 20)
	current_target.x = x
	rig.set_hand_target("right", current_target)

# --- Damage Logic ---
func take_damage(amount: int = 1, source_pos: Vector2 = Vector2.ZERO) -> void:
	if is_invulnerable or health <= 0:
		return
		
	health -= amount
	is_invulnerable = true
	invuln_timer.start()
	
	if _hit_tween and _hit_tween.is_valid():
		_hit_tween.kill()
		
	rig.modulate.a = 1.0 
	
	_hit_tween = create_tween()
	_hit_tween.set_loops(5)
	_hit_tween.tween_property(rig, "modulate:a", 0.3, 0.1)
	_hit_tween.tween_property(rig, "modulate:a", 1.0, 0.1)
	
	if health <= 0:
		# Calculate knockback direction based on where the hit came from
		var knockback_dir := -1.0
		if source_pos != Vector2.ZERO:
			knockback_dir = signf(global_position.x - source_pos.x)
		die(knockback_dir)

func die(knockback_dir: float) -> void:
	print("Player died!")
	set_physics_process(false)
	hurtbox.set_deferred("monitoring", false)
	$CollisionShape2D.set_deferred("disabled", true)
	
	# Trigger the physics ragdoll
	rig.play_death(knockback_dir)

func _on_invuln_timer_timeout() -> void:
	is_invulnerable = false
	rig.modulate.a = 1.0
