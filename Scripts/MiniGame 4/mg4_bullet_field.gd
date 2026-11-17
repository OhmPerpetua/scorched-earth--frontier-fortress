class_name MG4BulletField
extends Node2D
## One node that owns, moves, collides and draws EVERY bullet of one side.
## Bullets are rows in packed arrays (not nodes) so thousands can be on screen.
## Two instances exist in the game: EnemyBullets (hostile) and PlayerBullets.
##
## Bullet "types" are indexes into type_textures / type_radii / type_rotates.
## Swap the textures in the scene to re-skin bullets.

@export var hostile := true
@export var type_textures: Array = []                      ## Texture2D per type
@export var type_radii := PackedFloat32Array()             ## hit radius per type
@export var type_rotates := PackedInt32Array()             ## 1 = rotate the texture to face its velocity
@export var max_bullets := 3000
@export var cull_margin := 60.0                            ## bullets this far outside the playfield are removed

var game                                                   # minigame_4.gd

var _pos := PackedVector2Array()
var _vel := PackedVector2Array()
var _type := PackedInt32Array()
var _accel := PackedFloat32Array()
var _dmg := PackedFloat32Array()
var _half: Array[Vector2] = []


func _ready() -> void:
	for t in type_textures:
		var tex := t as Texture2D
		_half.append(tex.get_size() * 0.5 if tex else Vector2.ZERO)


func spawn(type: int, pos: Vector2, vel: Vector2, accel: float = 0.0, damage: float = 1.0) -> void:
	if _pos.size() >= max_bullets:
		return
	_pos.append(pos)
	_vel.append(vel)
	_type.append(type)
	_accel.append(accel)
	_dmg.append(damage)


func clear() -> void:
	_pos.clear()
	_vel.clear()
	_type.clear()
	_accel.clear()
	_dmg.clear()
	queue_redraw()


func count() -> int:
	return _pos.size()


func _remove_at(i: int) -> void:
	if i < 0 or i >= _pos.size():
		return
	var last := _pos.size() - 1
	if i != last:
		_pos[i] = _pos[last]
		_vel[i] = _vel[last]
		_type[i] = _type[last]
		_accel[i] = _accel[last]
		_dmg[i] = _dmg[last]
	_pos.resize(last)
	_vel.resize(last)
	_type.resize(last)
	_accel.resize(last)
	_dmg.resize(last)


func _process(delta: float) -> void:
	if game == null:
		return
	var bounds: Rect2 = game.playfield.grow(cull_margin)
	var player: MG4Player = game.player
	var i := 0
	while i < _pos.size():
		var v := _vel[i]
		var a := _accel[i]
		if a != 0.0:
			var sp := v.length()
			if sp > 0.001:
				v = v / sp * maxf(sp + a * delta, 0.0)
				_vel[i] = v
		var p := _pos[i] + v * delta
		_pos[i] = p

		var remove := not bounds.has_point(p)
		if not remove:
			var radius := type_radii[_type[i]]
			if hostile:
				if player.alive:
					var reach := radius + player.hit_radius
					if p.distance_squared_to(player.position) < reach * reach:
						remove = player.take_hit()   # bullets pass through during i-frames
			else:
				remove = game.hit_enemy_at(p, radius, _dmg[i])
		if i >= _pos.size():
			break   # the field was cleared mid-loop (a hit wipes every enemy bullet)
		if remove:
			_remove_at(i)
		else:
			i += 1
	queue_redraw()


func _draw() -> void:
	var rotated_state := false
	for i in _pos.size():
		var t := _type[i]
		var tex := type_textures[t] as Texture2D
		if tex == null:
			continue
		if t < type_rotates.size() and type_rotates[t] != 0:
			draw_set_transform(_pos[i], _vel[i].angle(), Vector2.ONE)
			draw_texture(tex, -_half[t])
			rotated_state = true
		else:
			if rotated_state:
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				rotated_state = false
			draw_texture(tex, _pos[i] - _half[t])
	if rotated_state:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
