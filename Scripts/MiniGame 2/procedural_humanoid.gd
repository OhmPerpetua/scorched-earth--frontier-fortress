class_name ProceduralHumanoid
extends Node2D

@export_group("Rig")
@export var hip_height: float = 90.0
@export var torso_rest_y: float = -50.0
@export var head_rest_y:  float = -82.0

@export_group("Walk")
@export var stride: float = 55.0
@export var step_height: float = 22.0
@export var cycle_speed: float = 0.018        # phase advance per px of movement
@export var walk_blend_speed: float = 8.0
@export var bob_amount: float = 4.0
@export var idle_breath_speed: float = 1.6
@export var idle_breath_amount: float = 1.5

@export_group("Arms")
@export var arm_rest_swing: float = 20.0      # idle hand drop
@export var arm_walk_swing: float = 18.0
@export var arm_walk_lift: float = 8.0

@onready var body:   Node2D = $Body
@onready var torso:  Sprite2D = $Body/Torso
@onready var head:   Sprite2D = $Body/Head
@onready var leg_l:  LimbIK = $Body/LegL
@onready var leg_r:  LimbIK = $Body/LegR
@onready var arm_l:  LimbIK = $Body/ArmL
@onready var arm_r:  LimbIK = $Body/ArmR

var walk_speed: float = 0.0     # set by CharacterBody2D parent
var facing: int = 1

var _phase: float = 0.0
var _idle_phase: float = 0.0
var _walk_weight: float = 0.0
var _aim_override_l: Vector2 = Vector2.INF   # optional pose overrides (attacks, etc.)
var _aim_override_r: Vector2 = Vector2.INF

var is_dead: bool = false


func _ready() -> void:
	# Check Torso
	if torso.texture == null:
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color(1.0, 0.0, 1.0, 1.0))
		torso.texture = ImageTexture.create_from_image(img)
		torso.scale = Vector2(44, 56) # Match your Torso size

	# Check Head
	if head.texture == null:
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color(1.0, 0.0, 1.0, 1.0))
		head.texture = ImageTexture.create_from_image(img)
		head.scale = Vector2(40, 40) # Match your Head size

func _process(delta: float) -> void:
	if is_dead:
		_solve_all() # Keep solving IK, but stop the walking math
		return
	
	_phase += walk_speed * cycle_speed * delta
	_idle_phase += idle_breath_speed * delta
	var target := 1.0 if absf(walk_speed) > 5.0 else 0.0
	_walk_weight = move_toward(_walk_weight, target, delta * walk_blend_speed)

	_apply_body()
	_apply_legs()
	_apply_arms()
	_solve_all()
	
func _apply_body() -> void:
	var swing := sin(_phase * TAU)
	var walk_bob := absf(swing) * bob_amount * _walk_weight
	var idle_bob := sin(_idle_phase) * idle_breath_amount * (1.0 - _walk_weight)
	body.position = Vector2(0, -hip_height + walk_bob + idle_bob)
	torso.position = Vector2(0, torso_rest_y)
	head.position  = Vector2(0, head_rest_y + sin(_idle_phase * 0.7) * 0.5)

func _apply_legs() -> void:
	for i in 2:
		var leg: LimbIK = leg_l if i == 0 else leg_r
		# fmod can return negative if _phase is negative, so we wrap it
		var p := fmod(_phase + 0.5 * i, 1.0)
		if p < 0.0:
			p += 1.0
			
		var foot_forward: float
		var foot_lift: float
		if p < 0.5:
			var t := p * 2.0                             # stance
			foot_forward = lerpf(stride * 0.5, -stride * 0.5, t) * absf(_walk_weight)
			foot_lift = 0.0
		else:
			var t := (p - 0.5) * 2.0                     # swing
			foot_forward = lerpf(-stride * 0.5, stride * 0.5, t) * absf(_walk_weight)
			foot_lift = sin(t * PI) * step_height * absf(_walk_weight)

		var hip_world := leg.global_position
		var foot_world := Vector2(hip_world.x + foot_forward * facing,
								  global_position.y - foot_lift)
		leg.target_position = leg.to_local(foot_world)

func _apply_arms() -> void:
	var swing := sin(_phase * TAU)
	var shoulder_l := arm_l.global_position
	var shoulder_r := arm_r.global_position
	var reach := arm_l.upper_length + arm_l.lower_length - 6.0

	var hand_l_world: Vector2
	var hand_r_world: Vector2

	if _aim_override_l != Vector2.INF:
		hand_l_world = arm_l.to_global(_aim_override_l)
	else:
		var lx := shoulder_l.x - arm_walk_swing * _walk_weight * swing
		hand_l_world = Vector2(lx, shoulder_l.y + reach * 0.85 + arm_walk_lift * _walk_weight * absf(swing))

	if _aim_override_r != Vector2.INF:
		hand_r_world = arm_r.to_global(_aim_override_r)
	else:
		var rx := shoulder_r.x + arm_walk_swing * _walk_weight * swing
		hand_r_world = Vector2(rx, shoulder_r.y + reach * 0.85 + arm_walk_lift * _walk_weight * absf(swing))

	arm_l.target_position = arm_l.to_local(hand_l_world)
	arm_r.target_position = arm_r.to_local(hand_r_world)

func _solve_all() -> void:
	leg_l.solve(); leg_r.solve()
	arm_l.solve(); arm_r.solve()

func set_facing(dir: int) -> void:
	if dir == 0: return
	facing = signi(dir)
	scale.x = abs(scale.x) * float(facing)

# --- public API for weapons/attacks ---
func set_hand_target(side: StringName, local_target: Vector2) -> void:
	if side == &"left":  _aim_override_l = local_target
	elif side == &"right": _aim_override_r = local_target

func clear_hand_target(side: StringName) -> void:
	if side == &"left":  _aim_override_l = Vector2.INF
	elif side == &"right": _aim_override_r = Vector2.INF

func play_death(knockback_dir: float) -> void:
	if is_dead: return
	is_dead = true
	
	# Hide the procedural rig visuals
	for child in get_children():
		child.visible = false
		
	var parent = get_parent()
	var ragdoll_bodies = {}
	
	# Local helper to generate a physics body from a bone node
	var create_body = func(bone_node: Node2D, sprite: Sprite2D, body_name: String, parent_name: String = ""):
		var rb = RigidBody2D.new()
		rb.global_position = bone_node.global_position
		rb.global_rotation = bone_node.global_rotation
		
		# Layer 7 (Ragdoll), Mask 1 (Ground only, so they don't push living enemies)
		rb.collision_layer = 64 
		rb.collision_mask = 1
		
		var mat = PhysicsMaterial.new()
		mat.friction = 1.0
		mat.bounce = 0.05
		rb.physics_material_override = mat
		
		# Copy Texture
		var spr = Sprite2D.new()
		spr.texture = sprite.texture
		spr.scale = sprite.scale
		spr.modulate = sprite.modulate
		spr.position = sprite.position
		rb.add_child(spr)
		
		# Create Collision Box based on texture size
		var col = CollisionShape2D.new()
		var shape = RectangleShape2D.new()
		var tex_size = sprite.texture.get_size() if sprite.texture else Vector2(10, 30)
		shape.size = tex_size * sprite.scale
		col.shape = shape
		col.position = sprite.position
		rb.add_child(col)
		
		parent.add_child(rb)
		ragdoll_bodies[body_name] = rb
		
		# Connect to parent with a PinJoint
		if parent_name != "" and ragdoll_bodies.has(parent_name):
			var joint = PinJoint2D.new()
			parent.add_child(joint)
			joint.global_position = rb.global_position
			joint.node_a = ragdoll_bodies[parent_name].get_path()
			joint.node_b = rb.get_path()
			
		return rb
	
	# Build the ragdoll hierarchy
	var torso_rb = create_body.call(torso, torso, "Torso")
	create_body.call(head, head, "Head", "Torso")
	
	create_body.call(arm_r.upper, arm_r.upper_sprite, "ArmR_U", "Torso")
	create_body.call(arm_r.lower, arm_r.lower_sprite, "ArmR_L", "ArmR_U")
	
	create_body.call(arm_l.upper, arm_l.upper_sprite, "ArmL_U", "Torso")
	create_body.call(arm_l.lower, arm_l.lower_sprite, "ArmL_L", "ArmL_U")
	
	create_body.call(leg_r.upper, leg_r.upper_sprite, "LegR_U", "Torso")
	create_body.call(leg_r.lower, leg_r.lower_sprite, "LegR_L", "LegR_U")
	
	create_body.call(leg_l.upper, leg_l.upper_sprite, "LegL_U", "Torso")
	create_body.call(leg_l.lower, leg_l.lower_sprite, "LegL_L", "LegL_U")
	
	# Apply random knockback impulse to the torso
	var impulse = Vector2(knockback_dir * randf_range(150.0, 250.0), -200.0)
	torso_rb.apply_central_impulse(impulse)
	
	# Fade out and clean up after 4 seconds
	var tween = parent.create_tween()
	tween.tween_interval(4.0)
	for rb in ragdoll_bodies.values():
		tween.parallel().tween_property(rb, "modulate:a", 0.0, 1.0)
	tween.tween_callback(parent.queue_free)
