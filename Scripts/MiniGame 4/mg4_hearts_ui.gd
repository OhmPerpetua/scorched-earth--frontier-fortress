class_name MG4HeartsUI
extends HBoxContainer
## Row of HeartIcon scenes. Grows/shrinks to match max health.

@export var icon_scene: PackedScene


func set_health(hp: int, max_hp: int) -> void:
	while get_child_count() < max_hp:
		add_child(icon_scene.instantiate())
	while get_child_count() > max_hp:
		var extra := get_child(get_child_count() - 1)
		remove_child(extra)
		extra.queue_free()
	for i in get_child_count():
		(get_child(i) as MG4HeartIcon).set_filled(i < hp)
