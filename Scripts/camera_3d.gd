extends Camera3D

var drag_active := false
var last_pos := Vector2.ZERO
var drag_speed := 0.05
var zoom_speed := 1.0  # Adjust this to control zoom sensitivity

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_move(event.relative)
	if event is InputEventScreenDrag:
		_move(event.relative)
	_zoom(event)

func _move(delta: Vector2) -> void:
	# Przeciąganie myszki
	# wektory kierunku kamery
	var right = global_transform.basis.x
	var forward = -global_transform.basis.z
	# ignorujemy komponent Y (żeby kamera nie wchodziła pod/ponad plan)
	right.y = 0
	forward.y = 0
	right = right.normalized()
	forward = forward.normalized()
	# ruch: delta.x → przesunięcie w prawo, delta.y → przesunięcie w przód
	var move = (-delta.x * drag_speed) * right + (delta.y * drag_speed) * forward
	global_translate(move)

func _zoom(event: InputEvent) -> void:
	#Znajdź przud kamery
	var forward = -global_transform.basis.z
	
	# Zoom kółkiem myszki
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			global_translate(forward * zoom_speed)  # Move forward (zoom in)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			global_translate(-forward * zoom_speed)  # Move backward (zoom out)
	
	# Zoom mobilny
	if event is InputEventMagnifyGesture:
		global_translate(forward * event.factor * zoom_speed)
