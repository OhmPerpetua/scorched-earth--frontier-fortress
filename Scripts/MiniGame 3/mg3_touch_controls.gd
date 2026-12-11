class_name MG3TouchControls
extends Control
## Floating joystick for Minigame 3. Touch anywhere on the screen and the stick appears under
## your finger; drag to move, let go and it disappears. The mech aims and shoots by itself.
## Also has a small PAUSE button. The minigame shows this only when PlatformManager.is_touch
## is true, and only while playing (so level-up cards can be tapped normally).
## A real mouse can drive the stick too (handy for testing with --platform=android).

signal move_changed(vector: Vector2)   ## length 0..1, (0, 0) = stopped
signal pause_pressed

const NO_FINGER := -1000
const MOUSE_INDEX := -100

## How far (in pixels) you drag for full speed.
@export var stick_radius := 110.0
## Fraction of the radius that is ignored, so a resting thumb doesn't creep.
@export_range(0.0, 0.5, 0.01) var dead_zone := 0.12

@onready var _base: Control = %JoystickBase
@onready var _knob: Control = %Knob
@onready var _pause: Control = %PauseButton

var _finger := NO_FINGER
var _origin := Vector2.ZERO
var _vector := Vector2.ZERO


func _ready() -> void:
	_base.visible = false
	visibility_changed.connect(_on_visibility_changed)


func _on_visibility_changed() -> void:
	if not is_visible_in_tree():
		_stop()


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
			return
		if event.pressed:
			_press(MOUSE_INDEX, event.position)
		else:
			_release(MOUSE_INDEX)
	elif event is InputEventMouseMotion and _finger == MOUSE_INDEX:
		_drag(MOUSE_INDEX, event.position)


func _press(index: int, pos: Vector2) -> void:
	if _pause.get_global_rect().grow(12.0).has_point(pos):
		pause_pressed.emit()
		return
	if _finger != NO_FINGER:
		return   # the stick already has a finger; extra fingers are ignored
	_finger = index
	_origin = pos
	_base.global_position = pos - _base.size * 0.5
	_base.visible = true
	_knob.position = (_base.size - _knob.size) * 0.5
	_set_vector(Vector2.ZERO)


func _drag(index: int, pos: Vector2) -> void:
	if index != _finger:
		return
	var raw := (pos - _origin) / stick_radius
	if raw.length() > 1.0:
		raw = raw.normalized()
	_knob.position = (_base.size - _knob.size) * 0.5 + raw * stick_radius

	var strength := raw.length()
	if strength < dead_zone:
		_set_vector(Vector2.ZERO)
	else:
		# Rescale so the output goes smoothly from 0 (edge of the dead zone) to 1 (full push)
		_set_vector(raw.normalized() * ((strength - dead_zone) / (1.0 - dead_zone)))


func _release(index: int) -> void:
	if index == _finger:
		_stop()


func _stop() -> void:
	_finger = NO_FINGER
	_base.visible = false
	_set_vector(Vector2.ZERO)


func _set_vector(value: Vector2) -> void:
	if value != _vector:
		_vector = value
		move_changed.emit(_vector)
