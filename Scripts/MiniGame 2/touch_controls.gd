class_name MG2TouchControls
extends Control
## On-screen buttons for Minigame 2: move left / right, SHOOT, SWING and PAUSE.
## Every finger is tracked on its own, so you can hold a direction and tap an attack at the same time.
## The minigame shows this only when PlatformManager.is_touch is true.
## A real mouse can click the buttons too (handy for testing with --platform=android).

signal move_changed(direction: float)   ## -1 = left, 0 = stop, 1 = right
signal shoot_pressed
signal swing_pressed
signal pause_pressed

const MOUSE_INDEX := -100
const IDLE_COLOR := Color(1, 1, 1, 0.55)
const PRESSED_COLOR := Color(1.0, 0.9, 0.6, 1.0)
## Extra pixels around each button that still count as a hit.
const HIT_MARGIN := 12.0

@onready var _left: Control = %LeftButton
@onready var _right: Control = %RightButton
@onready var _shoot: Control = %ShootButton
@onready var _swing: Control = %SwingButton
@onready var _pause: Control = %PauseButton

var _buttons: Array[Control] = []
var _held := {}             # finger index -> the button it is holding
var _direction := 0.0


func _ready() -> void:
	_buttons = [_left, _right, _shoot, _swing, _pause]
	visibility_changed.connect(_on_visibility_changed)
	_refresh_visuals()


func _on_visibility_changed() -> void:
	if not is_visible_in_tree():
		release_all()


## Lets go of everything (called when the controls are hidden, so nothing stays "held").
func release_all() -> void:
	_held.clear()
	_update_direction()
	_refresh_visuals()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return

	if event is InputEventScreenTouch:
		if event.pressed:
			_press(event.index, event.position)
		else:
			_release(event.index)
	elif event is InputEventScreenDrag:
		_drag(event.index, event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		# A touch also produces an emulated mouse click; the touch event above already did the work.
		if event.device == InputEvent.DEVICE_ID_EMULATION or Input.is_emulating_touch_from_mouse():
			if _button_at(event.position) != null:
				get_viewport().set_input_as_handled()
			return
		if event.pressed:
			if _press(MOUSE_INDEX, event.position):
				get_viewport().set_input_as_handled()
		else:
			_release(MOUSE_INDEX)
	elif event is InputEventMouseMotion and _held.has(MOUSE_INDEX):
		_drag(MOUSE_INDEX, event.position)


func _button_at(pos: Vector2) -> Control:
	for button in _buttons:
		if button.is_visible_in_tree() and button.get_global_rect().grow(HIT_MARGIN).has_point(pos):
			return button
	return null


func _press(index: int, pos: Vector2) -> bool:
	var button := _button_at(pos)
	if button == null:
		return false
	_held[index] = button
	if button == _shoot:
		shoot_pressed.emit()
	elif button == _swing:
		swing_pressed.emit()
	elif button == _pause:
		pause_pressed.emit()
	_update_direction()
	_refresh_visuals()
	return true


func _release(index: int) -> void:
	if _held.erase(index):
		_update_direction()
		_refresh_visuals()


## Sliding a thumb from the left arrow to the right arrow (or back) switches direction.
func _drag(index: int, pos: Vector2) -> void:
	if not _held.has(index):
		return
	var current: Control = _held[index]
	if current != _left and current != _right:
		return
	var now := _button_at(pos)
	if (now == _left or now == _right) and now != current:
		_held[index] = now
		_update_direction()
		_refresh_visuals()


func _update_direction() -> void:
	var direction := 0.0
	for button in _held.values():
		if button == _right:
			direction += 1.0
		elif button == _left:
			direction -= 1.0
	direction = clampf(direction, -1.0, 1.0)
	if direction != _direction:
		_direction = direction
		move_changed.emit(_direction)


func _refresh_visuals() -> void:
	for button in _buttons:
		button.modulate = PRESSED_COLOR if _held.values().has(button) else IDLE_COLOR
