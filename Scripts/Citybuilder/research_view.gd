extends Control

# One research tree page. Drag to move it; pinch or mouse wheel to zoom.
# The tree itself is built into the "Canvas" child by game_ui_controller.gd.

const MIN_ZOOM := 0.45
const MAX_ZOOM := 1.6
## Movement (in UI pixels) after which a press counts as a drag, not a tap.
const DRAG_THRESHOLD := 12.0

## True once the current press turned into a drag or pinch. Buttons inside the
## tree check it, so a drag that starts on a button does not press it.
var was_dragged := false

var _touches := {}      # finger index -> position in this control
var _mouse_down := false
var _travel := 0.0

@onready var canvas: Control = $Canvas


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		_touches.clear()
		_mouse_down = false
		return

	if event is InputEventScreenTouch:
		var pos := _to_local_pos(event.position)
		if event.pressed and _contains(pos):
			if _touches.is_empty():
				_begin_press()
			else:
				was_dragged = true
			_touches[event.index] = pos
		elif not event.pressed:
			_touches.erase(event.index)
	elif event is InputEventScreenDrag and _touches.has(event.index):
		_on_finger_moved(event.index, _to_local_pos(event.position))
		get_viewport().set_input_as_handled()
	elif event is InputEventMagnifyGesture and _touches.size() < 2:
		# Trackpads. With two fingers on a screen the pinch is computed above.
		var pos := _to_local_pos(event.position)
		if _contains(pos):
			if _touches.is_empty():
				_zoom_at(pos, event.factor)
			get_viewport().set_input_as_handled()
	elif event.device != InputEvent.DEVICE_ID_EMULATION:
		_handle_mouse(event)


func _handle_mouse(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var pos := _to_local_pos(event.position)
		if event.button_index == MOUSE_BUTTON_LEFT:
			_mouse_down = event.pressed and _contains(pos)
			if _mouse_down:
				_begin_press()
		elif event.pressed and _contains(pos):
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_zoom_at(pos, 1.1)
				get_viewport().set_input_as_handled()
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_zoom_at(pos, 1.0 / 1.1)
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _mouse_down:
		var local_delta: Vector2 = event.relative / get_global_transform_with_canvas().get_scale()
		_register_travel(local_delta)
		_pan(local_delta)


func _begin_press() -> void:
	was_dragged = false
	_travel = 0.0


func _register_travel(delta: Vector2) -> void:
	_travel += delta.length()
	if _travel > DRAG_THRESHOLD:
		was_dragged = true


func _on_finger_moved(index: int, pos: Vector2) -> void:
	var old: Vector2 = _touches[index]
	if _touches.size() == 1:
		_touches[index] = pos
		_register_travel(pos - old)
		_pan(pos - old)
		return
	# Pinch: zoom by the change of the finger distance, pan by the change of the middle.
	var other := old
	for key in _touches:
		if key != index:
			other = _touches[key]
			break
	_touches[index] = pos
	was_dragged = true
	var old_distance := old.distance_to(other)
	_pan((pos - old) * 0.5)
	if old_distance > 1.0:
		_zoom_at((pos + other) * 0.5, pos.distance_to(other) / old_distance)


func _to_local_pos(viewport_pos: Vector2) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * viewport_pos


func _contains(pos: Vector2) -> bool:
	return Rect2(Vector2.ZERO, size).has_point(pos)


func _pan(delta: Vector2) -> void:
	canvas.position += delta
	_clamp_canvas()


## Zooms so that the point under "pivot" stays where it is.
func _zoom_at(pivot: Vector2, factor: float) -> void:
	var old_zoom := canvas.scale.x
	var new_zoom := clampf(old_zoom * factor, MIN_ZOOM, MAX_ZOOM)
	canvas.position = pivot - (pivot - canvas.position) * (new_zoom / old_zoom)
	canvas.scale = Vector2(new_zoom, new_zoom)
	_clamp_canvas()


## The tree can never be dragged out of sight.
func _clamp_canvas() -> void:
	var content := canvas.custom_minimum_size * canvas.scale
	var free := size - content
	canvas.position.x = clampf(canvas.position.x, minf(free.x, 0.0), maxf(free.x, 0.0))
	canvas.position.y = clampf(canvas.position.y, minf(free.y, 0.0), maxf(free.y, 0.0))
