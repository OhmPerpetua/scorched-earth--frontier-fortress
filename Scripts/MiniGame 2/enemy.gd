@export var upper_arm_tex: Array[Texture2D]
@export var lower_arm_tex: Array[Texture2D]
@export var upper_leg_tex: Array[Texture2D]
@export var lower_leg_tex: Array[Texture2D]
@export var torso_tex:     Array[Texture2D]
@export var head_tex:      Array[Texture2D]

func _roll_appearance() -> void:
    var r := $Rig
    _apply_random(r.arm_l.upper_sprite,  upper_arm_tex)
    _apply_random(r.arm_l.lower_sprite,  lower_arm_tex)
    _apply_random(r.arm_r.upper_sprite,  upper_arm_tex)
    _apply_random(r.arm_r.lower_sprite,  lower_arm_tex)
    _apply_random(r.leg_l.upper_sprite,  upper_leg_tex)
    # ... etc
    _apply_random(r.torso, torso_tex)
    _apply_random(r.head,  head_tex)
    # Optional hue tint for extra variety

func _apply_random(sprite: Sprite2D, pool: Array[Texture2D]) -> void:
    if not pool.is_empty():
        sprite.texture = pool.pick_random()