class_name Enemy
extends CharacterBody2D
## An infected zombie: walks at the player and swings. Parasitic ivy (the vines in the scene)
## grows through its body. No textures yet - the rig shows flat placeholder blocks.

@export var move_speed: float = 100.0
@export var attack_range: float = 90.0
@export var gravity: float = 2000.0
@export var attack_cooldown_time: float = 0.4
@export var attack_windup_time: float = 0.08    ## pause before the swing
@export var attack_swing_time: float = 0.07     ## the hit lands at the end of this
@export var attack_recover_time: float = 0.1
@export var max_health: int = 1

@export_group("Variants")
## Overgrown zombies: bigger, slower, 2 hp (set by the spawner as the run goes on).
@export var tough: bool = false
## Every zombie walks a bit faster or slower than the base speed (+/- this fraction).
@export var speed_variation: float = 0.15
## Chance for each vine cluster to be missing, so zombies don't all look the same.
@export_range(0.0, 1.0) var vine_skip_chance: float = 0.22

@export_group("Effects")
@export var burst_scene: PackedScene

@export_group("Appearance")
@export var head_textures: Array[Texture2D] = []
@export var torso_textures: Array[Texture2D] = []
@export var upper_arm_textures: Array[Texture2D] = []
@export var lower_arm_textures: Array[Texture2D] = []
@export var upper_leg_textures: Array[Texture2D] = []
@export var lower_leg_textures: Array[Texture2D] = []

@onready var rig: ProceduralHumanoid = $Rig
@onready var attack_hitbox: Area2D = $AttackHitbox
@onready var hit_flash: Timer = $HitFlash

var health: int
var is_dead: bool = false
var _attack_tween: Tween = null

var player: Player = null
var is_attacking: bool = false
var _cooldown_timer: float = 0.0

func _ready() -> void:
	add_to_group("enemies")
	player = get_tree().get_first_node_in_group("player")
	if tough:
		max_health = 2
		scale = Vector2.ONE * 1.12
		move_speed *= 0.85
	move_speed *= randf_range(1.0 - speed_variation, 1.0 + speed_variation)

	_roll_appearance()
	_roll_parasites()
	hit_flash.timeout.connect(_on_hit_flash_timeout)
	health = max_health

	# Classic zombie: one arm reaching out in front while it shambles.
	rig.set_hand_target("left", Vector2(randf_range(44.0, 58.0), randf_range(-4.0, 18.0)))

func _physics_process(delta: float) -> void:
	if is_dead: return # Stop AI if dead

	if not is_instance_valid(player) or player.health <= 0:
		velocity.x = 0.0
		rig.walk_speed = 0.0
		is_attacking = false
		return

	if _cooldown_timer > 0.0:
		_cooldown_timer -= delta

	var distance_x := player.global_position.x - global_position.x
	var abs_x := absf(distance_x)

	if abs_x > 10.0:
		var dir := signi(distance_x)
		rig.set_facing(dir)
		# FLIP THE HITBOX TO MATCH THE RIG!
		attack_hitbox.scale.x = dir

	# Move or Attack
	if abs_x > attack_range and not is_attacking:
		velocity.x = signf(distance_x) * move_speed
		rig.walk_speed = move_speed
	else:
		velocity.x = 0.0
		rig.walk_speed = 0.0
		if _cooldown_timer <= 0.0 and not is_attacking:
			_attack()

	# Gravity
	if global_position.y < player.global_position.y:
		velocity.y += gravity * delta
	else:
		global_position.y = player.global_position.y
		velocity.y = 0.0

	move_and_slide()

func _attack() -> void:
	is_attacking = true
	_cooldown_timer = attack_cooldown_time

	_attack_tween = create_tween()

	# Hand targets live in the arm's local space, which the rig already mirrors for facing:
	# +X is always "in front" - so there is no need to multiply by the facing direction.
	var ready_pos := Vector2(-30, -40)
	rig.set_hand_target("right", ready_pos)
	_attack_tween.tween_interval(attack_windup_time)

	var swing_pos := Vector2(70, -20)
	_attack_tween.tween_method(func(pos): rig.set_hand_target("right", pos), ready_pos, swing_pos, attack_swing_time)

	_attack_tween.tween_callback(_check_hit)

	_attack_tween.tween_interval(attack_recover_time)
	_attack_tween.tween_callback(_finish_attack)

func _finish_attack() -> void:
	rig.clear_hand_target("right")
	is_attacking = false

func _check_hit() -> void:
	if is_dead: return

	for area in attack_hitbox.get_overlapping_areas():
		if area.get_parent() is Player:
			area.get_parent().take_damage(1, global_position)

func _roll_appearance() -> void:
	_apply_random(rig.head, head_textures)
	_apply_random(rig.torso, torso_textures)
	_apply_random(rig.arm_l.upper_sprite, upper_arm_textures)
	_apply_random(rig.arm_r.upper_sprite, upper_arm_textures)
	_apply_random(rig.arm_l.lower_sprite, lower_arm_textures)
	_apply_random(rig.arm_r.lower_sprite, lower_arm_textures)
	_apply_random(rig.leg_l.upper_sprite, upper_leg_textures)
	_apply_random(rig.leg_r.upper_sprite, upper_leg_textures)
	_apply_random(rig.leg_l.lower_sprite, lower_leg_textures)
	_apply_random(rig.leg_r.lower_sprite, lower_leg_textures)

func _apply_random(sprite: Sprite2D, pool: Array[Texture2D]) -> void:
	if not pool.is_empty():
		ProceduralHumanoid.apply_texture(sprite, pool.pick_random())

## Each zombie keeps most of its vine clusters, but the odd one is bare (the torso always has vines).
func _roll_parasites() -> void:
	for n in rig.find_children("*", "Node2D", true, false):
		if n.is_in_group("ragdoll_decor") and n.name != &"VinesTorso" and randf() < vine_skip_chance:
			(n as Node2D).visible = false

func take_damage(amount: int, weapon_type: String = "") -> bool:
	if is_dead or hit_flash.time_left > 0: return false # <-- Return false if already dead

	health -= amount
	hit_flash.start()
	rig.modulate = Color(1.0, 0.3, 0.3)
	_spawn_burst(global_position + Vector2(0, -105), 8)

	if health <= 0:
		die(weapon_type)
		return true # <-- Return true if they died from this hit

	return false # <-- Return false if they survived

func die(weapon_type: String = "") -> void:
	if is_dead: return
	is_dead = true
	velocity = Vector2.ZERO
	remove_from_group("enemies")

	if _attack_tween and _attack_tween.is_valid():
		_attack_tween.kill()

	_handle_ammo_drop(weapon_type)
	_spawn_burst(global_position + Vector2(0, -95), 26)

	var knockback_dir := 1.0
	if is_instance_valid(player):
		knockback_dir = signf(global_position.x - player.global_position.x)

	rig.play_death(knockback_dir)

	collision_layer = 0
	collision_mask = 0
	$CollisionShape2D.set_deferred("disabled", true)

	if has_node("Hurtbox"):
		$Hurtbox.collision_layer = 0
		$Hurtbox.set_deferred("monitoring", false)
		$Hurtbox/CollisionShape2D.set_deferred("disabled", true)

	if has_node("AttackHitbox"):
		$AttackHitbox.collision_layer = 0
		$AttackHitbox.set_deferred("monitoring", false)

func _spawn_burst(pos: Vector2, count: int) -> void:
	if burst_scene == null:
		return
	var burst := burst_scene.instantiate() as MG2Burst
	burst.count = count
	get_parent().add_child(burst)
	burst.global_position = pos

func _handle_ammo_drop(weapon_type: String) -> void:
	var drop_chance := 0.0
	if weapon_type == "knife":
		drop_chance = 0.5
	elif weapon_type == "shotgun":
		drop_chance = 0.05

	if randf() < drop_chance:
		# Load and spawn the pickup
		var pickup_scene = load("res://Scenes/MiniGame 2/AmmoPickup.tscn")
		if pickup_scene:
			var pickup = pickup_scene.instantiate()
			# Add to the world, at the enemy's feet
			get_parent().add_child(pickup)
			pickup.global_position = global_position + Vector2(0, -20)

func _on_hit_flash_timeout() -> void:
	rig.modulate = Color(1.0, 1.0, 1.0)
