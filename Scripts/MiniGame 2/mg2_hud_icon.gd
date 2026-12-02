class_name MG2HudIcon
extends Control
## An armor plate or a shotgun shell in the HUD. Filled = available, dim = used / lost.

const EMPTY_TINT := Color(0.25, 0.27, 0.32, 0.8)

func set_filled(filled: bool) -> void:
	modulate = Color.WHITE if filled else EMPTY_TINT
