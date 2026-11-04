class_name Player
extends CharacterBody2D

@export var move_speed: float = 300.0

@onready var rig: ProceduralHumanoid = $Rig
@onready var invuln_timer: Timer = $InvulnTimer
@onready var hurtbox: Area2D = $Hurtbox

var health: int = 3
var is_invulnerable: bool = false

func _physics_process(_delta: float) -> void:
	# Support both Arrow keys and A/D
	var input_x := 0.0
	if Input.is_action_pressed("ui_right") or Input.is_key_pressed(KEY_D):
		input_x += 1.0
	if Input.is_action_pressed("ui_left") or Input.is_key_pressed(KEY_A):
		input_x -= 1.0
		
	velocity = Vector2(input_x * move_speed, 0)
	move_and_slide()

	# Feed the SIGNED speed. Negative means walking backwards.
	rig.walk_speed = velocity.x 
	
	# (We do NOT call rig.set_facing, so he stays locked facing right)

func take_damage(amount: int = 1) -> void:
	if is_invulnerable or health <= 0:
		return
		
	health -= amount
	is_invulnerable = true
	invuln_timer.start()
	
	var tween := create_tween()
	tween.tween_property(rig, "modulate:a", 0.3, 0.1)
	tween.tween_property(rig, "modulate:a", 1.0, 0.1).set_loops(5)
	
	if health <= 0:
		die()

func die() -> void:
	print("Player died!")
	set_physics_process(false)
	hurtbox.set_deferred("monitoring", false)

func _on_invuln_timer_timeout() -> void:
	is_invulnerable = false
