extends Sprite2D
## Endless grid floor: a big repeating sprite that snaps to the camera in whole tiles.

const CELL := 96.0


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_2d()
	if cam:
		global_position = (cam.get_screen_center_position() / CELL).round() * CELL
