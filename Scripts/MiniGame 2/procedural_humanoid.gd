class_name ProceduralHumanoid
extends Node2D

@export_group("Rig")
@export var hip_height: float = 90.0
@export var torso_rest_y: float = -50.0
@export var head_rest_y:  float = -82.0

@export_group("Walk")
@export var stride: float = 55.0
@export var step_height: float = 22.0
@export var cycle_speed: float = 0.018
@export var walk_blend_speed: float = 8.0
@export var bob_amount: float = 4.0
@export var idle_breath_speed: float = 1.6
@export var idle_breath_amount: float = 1.5

@export_group("Arms")
@export var arm_rest_swing: float = 20.0
@export var arm_walk_swing: float = 18.0
@export var arm_walk_lift: float = 8.0

@export_group("Appearance")
## Limb textures run along +X and are drawn at their natural size, so make the upper/lower
## ones as wide as the bone (45 px by default). Leave a slot empty to get the flat placeholder.
@export var head_texture: Texture2D
@export var torso_texture: Texture2D
@export var upper_arm_texture: Texture2D
@export var lower_arm_texture: Texture2D
@export var upper_leg_texture: Texture2D
@export var lower_leg_texture: Texture2D
## Colour of the flat blocks shown for any missing texture.
@export var placeholder_color: Color = Color(1.0, 0.0, 1.0, 1.0)

@export_group("Death")
## Nodes in the group "ragdoll_decor" (e.g. the zombie parasite vines) follow the bone they
## are attached to when the body turns into a ragdoll.
@export var carry_decor: bool = true

@onready var body:   Node2D = $Body
@onready var torso:  Sprite2D = $Body/Torso
@onready var head:   Sprite2D = $Body/Head
@onready var leg_l:  LimbIK = $Body/LegL
@onready var leg_r:  LimbIK = $Body/LegR
@onready var arm_l:  LimbIK = $Body/ArmL
@onready var arm_r:  LimbIK = $Body/ArmR

var walk_speed: float = 0.0
var facing: int = 1
var is_dead: bool = false

var _phase: float = 0.0
var _idle_phase: float = 0.0
var _walk_weight: float = 0.0
var _aim_override_l: Vector2 = Vector2.INF
var _aim_override_r: Vector2 = Vector2.INF

## Assigns a texture and resets the sprite scale (the fallback blocks are scaled from a 1x1 pixel).
static func apply_texture(sprite: Sprite2D, tex: Texture2D) -> void:
	if tex != null:
		sprite.texture = tex
		sprite.scale = Vector2.ONE

func _ready() -> void:
	apply_texture(head, head_texture)
	apply_texture(torso, torso_texture)
	arm_l.set_textures(upper_arm_texture, lower_arm_texture)
	arm_r.set_textures(upper_arm_texture, lower_arm_texture)
	leg_l.set_textures(upper_leg_texture, lower_leg_texture)
	leg_r.set_textures(upper_leg_texture, lower_leg_texture)

	if torso.texture == null:
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(placeholder_color)
		torso.texture = ImageTexture.create_from_image(img)
		torso.scale = Vector2(44, 56)

	if head.texture == null:
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(placeholder_color)
		head.texture = ImageTexture.create_from_image(img)
		head.scale = Vector2(40, 40)

func _process(delta: float) -> void:
	if is_dead: return

	_phase      += walk_speed * cycle_speed * delta
	_idle_phase += idle_breath_speed * delta
	_walk_weight = move_toward(_walk_weight, 1.0 if absf(walk_speed) > 5.0 else 0.0,
							   delta * walk_blend_speed)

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
		# fposmod (not fmod) so negative walk speeds work
		var p := fposmod(_phase + 0.5 * i, 1.0)

		var foot_forward: float
		var foot_lift: float
		if p < 0.5:
			var t := p * 2.0
			foot_forward = lerpf(stride * 0.5, -stride * 0.5, t) * _walk_weight
			foot_lift = 0.0
		else:
			var t := (p - 0.5) * 2.0
			foot_forward = lerpf(-stride * 0.5, stride * 0.5, t) * _walk_weight
			foot_lift = sin(t * PI) * step_height * _walk_weight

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

## Hand targets are in the ARM's local space, which is already mirrored by set_facing:
## +X is always "in front of the character", whichever way it faces.
func set_hand_target(side: StringName, local_target: Vector2) -> void:
	if side == &"left":  _aim_override_l = local_target
	elif side == &"right": _aim_override_r = local_target

func clear_hand_target(side: StringName) -> void:
	if side == &"left":  _aim_override_l = Vector2.INF
	elif side == &"right": _aim_override_r = Vector2.INF

# --- PHYSICS DEATH LOGIC ---
func play_death(knockback_dir: float) -> void:
	if is_dead: return
	is_dead = true

	for child in get_children():
		child.visible = false

	var weapon_holder = find_child("WeaponHolder", true, false)
	if weapon_holder: weapon_holder.visible = false

	var parent := get_parent()
	var root := parent.get_parent() if parent.get_parent() else parent
	var ragdoll_bodies := {}
	var bone_to_rb := {}
	var joints: Array[Node] = []

	var create_body = func(bone_node: Node2D, sprite: Sprite2D, body_name: String, parent_name: String = ""):
		var rb = RigidBody2D.new()
		rb.z_index = 10
		rb.collision_layer = 16
		rb.collision_mask = 1
		rb.linear_damp = 5.0
		rb.angular_damp = 5.0
		if body_name == "Torso": rb.mass = 5.0

		var mat = PhysicsMaterial.new()
		mat.friction = 1.0
		mat.bounce = 0.05
		rb.physics_material_override = mat

		var spr = Sprite2D.new()
		var tex = sprite.texture

		if tex == null:
			var img = Image.create(1, 1, false, Image.FORMAT_RGBA8)
			img.fill(placeholder_color)
			tex = ImageTexture.create_from_image(img)
			spr.scale = Vector2(40, 50) if bone_node == sprite else Vector2(10, 40)
		else:
			spr.scale = sprite.scale

		spr.texture = tex
		spr.modulate = sprite.modulate
		spr.offset = sprite.offset
		spr.position = Vector2.ZERO if bone_node == sprite else sprite.position
		rb.add_child(spr)

		var col = CollisionShape2D.new()
		var shape = RectangleShape2D.new()
		shape.size = tex.get_size() * spr.scale
		col.shape = shape
		col.position = spr.position
		rb.add_child(col)

		root.add_child(rb)
		rb.global_position = bone_node.global_position
		rb.global_rotation = bone_node.global_rotation

		ragdoll_bodies[body_name] = rb
		bone_to_rb[bone_node] = rb

		if parent_name != "" and ragdoll_bodies.has(parent_name):
			var joint = PinJoint2D.new()
			joint.disable_collision = true
			root.add_child(joint)
			joint.global_position = rb.global_position
			joint.node_a = ragdoll_bodies[parent_name].get_path()
			joint.node_b = rb.get_path()
			joints.append(joint)

		return rb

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

	# Decorations (zombie vines...) ride along on the bone they were attached to.
	if carry_decor:
		for n in find_children("*", "Node2D", true, false):
			if not n.is_in_group("ragdoll_decor"):
				continue
			var target_rb: RigidBody2D = null
			var wanted: String = n.get_meta("ragdoll_body", "")
			if wanted != "" and ragdoll_bodies.has(wanted):
				target_rb = ragdoll_bodies[wanted]
			else:
				var a := n.get_parent()
				while a != null and a != self:
					if bone_to_rb.has(a):
						target_rb = bone_to_rb[a]
						break
					a = a.get_parent()
			if target_rb != null:
				n.reparent(target_rb, true)

	torso_rb.apply_central_impulse(Vector2(knockback_dir * 30.0, -20.0))
	torso_rb.apply_torque_impulse(randf_range(-20.0, 20.0))

	# Fade out and clean up
	var tween = root.create_tween()
	tween.tween_interval(3.0)
	for rb in ragdoll_bodies.values():
		tween.parallel().tween_property(rb, "modulate:a", 0.0, 1.0)

	var cleanup = func():
		for rb in ragdoll_bodies.values():
			if is_instance_valid(rb): rb.queue_free()
		for j in joints:
			if is_instance_valid(j): j.queue_free()
		if is_instance_valid(parent):
			parent.queue_free()

	tween.tween_callback(cleanup)
