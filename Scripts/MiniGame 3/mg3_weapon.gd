class_name MG3Weapon
extends Node2D
## Base class for body-mounted weapons.
##
## A weapon is just a node placed under Player > Torso > Weapons in Player.tscn:
## a Sprite2D overlay (same canvas size as the torso sprite) plus Marker2D children
## that mark where projectiles come out. They stay visible in the editor so you can
## place them, but at runtime each one starts locked (hidden + disabled) until the
## player picks it from the level-up screen.

@export var weapon_id := ""                    ## Unique key, e.g. "side_cannons"
@export var display_name := "Weapon"           ## Shown on the level-up card
@export_multiline var desc_new := ""           ## Card text the first time it's offered
@export_multiline var desc_up := ""            ## Card text when levelling it up
@export var max_level := 5

var level := 0                                 ## 0 = locked
var player: MG3Player
var _cd := 0.0


func _ready() -> void:
	lock()


func lock() -> void:
	level = 0
	visible = false
	process_mode = Node.PROCESS_MODE_DISABLED


func unlock() -> void:
	level = 1
	_cd = 0.5
	visible = true
	process_mode = Node.PROCESS_MODE_INHERIT
	_on_level_changed()


func level_up() -> void:
	level = mini(level + 1, max_level)
	_on_level_changed()


func _on_level_changed() -> void:
	pass


func _tick(_delta: float) -> void:
	pass


func _process(delta: float) -> void:
	if player == null or not player.alive:
		return
	_cd -= delta
	_tick(delta)


## Weapons share the player's damage and fire-rate upgrades.
func damage_mult() -> float:
	return player.bullet_damage


func cooldown(seconds: float) -> float:
	return seconds * player.cooldown_scale()
