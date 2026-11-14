class_name MG3PulseEmitter
extends "res://Scripts/MiniGame 3/mg3_weapon.gd"
## Emits a shockwave that damages and shoves every enemy around the mech.

@export var ring_scene: PackedScene


func _radius() -> float:
	return 110.0 + 25.0 * float(level)


func _tick(_delta: float) -> void:
	if _cd > 0.0:
		return
	var r := _radius()
	var hits: Array[MG3Enemy] = []
	for n in get_tree().get_nodes_in_group("mg3_enemies"):
		var e := n as MG3Enemy
		if e == null or e.dead:
			continue
		if player.global_position.distance_to(e.global_position) <= r + e.size * 0.5:
			hits.append(e)
	if hits.is_empty():
		_cd = 0.15   # re-check shortly instead of every frame
		return

	_cd = cooldown(3.5 - 0.35 * float(level))
	var dmg := (1.5 + 0.75 * float(level)) * damage_mult()
	for e in hits:
		var off := e.global_position - player.global_position
		var dir := Vector2.RIGHT if off.length() < 0.01 else off.normalized()
		e.knock = dir * (80.0 if e.is_boss else 350.0)
		e.take_damage(dmg)

	if ring_scene:
		var ring := ring_scene.instantiate() as MG3PulseRing
		ring.max_radius = r
		player.add_child(ring)
