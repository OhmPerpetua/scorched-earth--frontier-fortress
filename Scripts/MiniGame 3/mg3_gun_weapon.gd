class_name MG3GunWeapon
extends "res://Scripts/MiniGame 3/mg3_weapon.gd"
## Generic projectile weapon. Every Marker2D child is a muzzle: the projectile offset
## is simply where you put the marker. Each volley, every muzzle fires `pellets`
## bullets (fanned across `spread`) at the player's current target.
##
## Side cannons  = 2 markers, 1 pellet, no spread.
## Scatter pod   = 1 marker, several pellets, wide spread.
## Make a new gun by duplicating one of those nodes and changing the exports.

@export_group("Stats")
@export var base_damage := 0.6
@export var bullet_speed := 750.0
@export var speed_jitter := 0.0
@export var base_cooldown := 0.75               ## seconds between volleys at level 0
@export var cooldown_per_level := 0.09          ## seconds removed per level
@export var damage_per_level := 0.2             ## +20% damage per level above 1

@export_group("Volley")
@export var pellets_base := 1                   ## bullets per muzzle at level 0
@export var pellets_per_level := 0
@export var spread := 0.0                       ## total fan width in radians
@export var aim_jitter := 0.04                  ## random aim error in radians

var _muzzles: Array[Marker2D] = []


func _ready() -> void:
	super()
	for c in get_children():
		if c is Marker2D:
			_muzzles.append(c as Marker2D)


func _tick(_delta: float) -> void:
	if _cd > 0.0 or _muzzles.is_empty() or not is_instance_valid(player.target):
		return
	_cd = cooldown(maxf(0.1, base_cooldown - cooldown_per_level * float(level)))
	var dmg := base_damage * (1.0 + damage_per_level * float(level - 1)) * damage_mult()
	var pellets := pellets_base + pellets_per_level * level
	for m in _muzzles:
		var aim := (player.target.global_position - m.global_position).angle()
		for i in pellets:
			var t := 0.0
			if pellets > 1:
				t = float(i) / float(pellets - 1) - 0.5
			var a := aim + t * spread + randf_range(-aim_jitter, aim_jitter)
			var spd := bullet_speed + randf_range(-speed_jitter, speed_jitter)
			player.fire_bullet(m.global_position, Vector2.from_angle(a), spd, dmg)
