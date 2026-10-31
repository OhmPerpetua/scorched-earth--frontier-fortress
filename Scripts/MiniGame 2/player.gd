class_name Player
extends CharacterBody2D

@export var move_speed: float = 300.0

@onready var rig: ProceduralHumanoid = $Rig
@onready var invuln_timer: Timer = $InvulnTimer
@onready var hurtbox: Area2D = $Hurtbox

var health: int = 3
var is_invulnerable: bool = false

func _physics_process(_delta: float) -> void:
	var input_x := Input.get_axis("ui_left", "ui_right")
	var input_y := Input.get_axis("ui_up", "ui_down")
	
	var input_dir := Vector2(input_x, input_y)
	if input_dir.length() > 1.0:
		input_dir = input_dir.normalized()
		
	velocity = input_dir * move_speed
	move_and_slide()

	# Feed the rig
	rig.walk_speed = absf(velocity.x)
	if input_x != 0:
		rig.set_facing(signi(input_x))

func take_damage(amount: int = 1) -> void:
	if is_invulnerable or health <= 0:
		return
		
	health -= amount
	is_invulnerable = true
	invuln_timer.start()
	
	# Blink the rig to show i-frames
	var tween := create_tween()
	tween.tween_property(rig, "modulate:a", 0.3, 0.1)
	tween.tween_property(rig, "modulate:a", 1.0, 0.1).set_loops(5)
	
	if health <= 0:
		die()

func die() -> void:
	print("Player died!")
	set_physics_process(false)
	hurtbox.set_deferred("monitoring", false)
	# TODO: Emit a signal or call Minigame2's _end_game() here later

func _on_invuln_timer_timeout() -> void:
	is_invulnerable = false