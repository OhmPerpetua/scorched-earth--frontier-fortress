class_name MG5TouchControls
extends Control
## Touch controls for Minigame 5 (mech boxing).
##   - FLICK a finger across the LEFT half of the screen = left fist, RIGHT half = right fist.
##     The flick direction (up / right / down / left) picks the swing, like W D S A / I L K J.
##   - TAP the left / right half = dodge (lean) that way, like Q / O.
##   - HOLD both GUARD buttons in the middle, one finger on each = BLOCK, like holding D + J.
##   - PAUSE button in the corner.
## Every finger is tracked separately. While you block, both arms are locked up and punches are
## ignored, exactly like on the keyboard.
## The minigame shows this only on touch devices, while a fight is running.
## A real mouse can flick and tap too (handy with --platform=android); guarding needs two fingers.

signal swing(arm: int, direction: int)   ## arm: 0 = left, 1 = right.  direction: 0 UP, 1 RIGHT, 2 DOWN, 3 LEFT
signal dodge(direction: int)             ## -1 = lean left, 1 = lean right
signal block_changed(held: bool)         ## true while BOTH guard buttons are held
signal pause_pressed

enum Kind { FLICK, GUARD_L, GUARD_R }

const MOUSE_INDEX := -100
const IDLE_COLOR := Color(1, 1, 1, 0.6)
const PRESSED_COLOR := Color(1.0, 0.9, 0.6, 1.0)
const HIT_MARGIN := 12.0

## How far (in pixels) a finger must travel to count as a flick (the punch fires the moment it gets there).
@export var flick_distance := 60.0
## A touch that stays within this distance and ends within tap_time counts as a tap (dodge).
@export var tap_distance := 25.0
@export var tap_time := 0.25

@onready var _guard_l: Control = %GuardLeft
@onready var _guard_r: Control = %GuardRight
@onready var _pause: Control = %PauseButton

var _fingers := {}      # finger index -> {"kind": Kind, "start": Vector2, "time": float, "done": bool}
var _blocking := false


func _ready() -> void:
	visibility_changed.connect(_on_visibility_changed)
	_refresh()


func _on_visibility_changed() -> void:
	if not is_visible_in_tree():
		release_all()


## Lets go of everything (called when the controls are hidden).
func release_all() -> void:
	_fingers.clear()
	_update_block()
	_refresh()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return

	if event is InputEventScreenTouch:
		if event.pressed:
			_press(event.index, event.position)
		else:
			_release(event.index, event.position)
	elif event is InputEventScreenDrag:
		_drag(event.index, event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		# A touch also produces an emulated mouse click; the touch event above already did the work.
		if event.device == InputEvent.DEVICE_ID_EMULATION or Input.is_emulating_touch_from_mouse():
			return
		if event.pressed:
			_press(MOUSE_INDEX, event.position)
		else:
			_release(MOUSE_INDEX, event.position)
	elif event is InputEventMouseMotion and _fingers.has(MOUSE_INDEX):
		_drag(MOUSE_INDEX, event.position)


func _hits(button: Control, pos: Vector2) -> bool:
	return button.is_visible_in_tree() and button.get_global_rect().grow(HIT_MARGIN).has_point(pos)


func _side_of(pos: Vector2) -> int:
	return 0 if pos.x < get_global_rect().get_center().x else 1


func _press(index: int, pos: Vector2) -> void:
	if _hits(_pause, pos):
		pause_pressed.emit()
		return
	var kind := Kind.FLICK
	if _hits(_guard_l, pos):
		kind = Kind.GUARD_L
	elif _hits(_guard_r, pos):
		kind = Kind.GUARD_R
	_fingers[index] = {"kind": kind, "start": pos, "time": Time.get_ticks_msec() / 1000.0, "done": false}
	_update_block()
	_refresh()


func _drag(index: int, pos: Vector2) -> void:
	var finger = _fingers.get(index)
	if finger == null or finger["kind"] != Kind.FLICK or finger["done"]:
		return
	var delta: Vector2 = pos - finger["start"]
	if delta.length() >= flick_distance:
		finger["done"] = true     # one punch per flick: lift the finger to throw the next one
		swing.emit(_side_of(finger["start"]), _direction_of(delta))


func _release(index: int, pos: Vector2) -> void:
	var finger = _fingers.get(index)
	if finger == null:
		return
	_fingers.erase(index)
	if finger["kind"] == Kind.FLICK and not finger["done"]:
		var quick: bool = Time.get_ticks_msec() / 1000.0 - float(finger["time"]) <= tap_time
		var still: bool = (pos - finger["start"]).length() <= tap_distance
		if quick and still:
			dodge.emit(-1 if _side_of(finger["start"]) == 0 else 1)
	_update_block()
	_refresh()


## Dominant axis of the flick -> 0 UP, 1 RIGHT, 2 DOWN, 3 LEFT.
func _direction_of(delta: Vector2) -> int:
	if absf(delta.x) > absf(delta.y):
		return 1 if delta.x > 0.0 else 3
	return 2 if delta.y > 0.0 else 0


func _has_finger_on(kind: Kind) -> bool:
	for finger in _fingers.values():
		if finger["kind"] == kind:
			return true
	return false


func _update_block() -> void:
	var held := _has_finger_on(Kind.GUARD_L) and _has_finger_on(Kind.GUARD_R)
	if held != _blocking:
		_blocking = held
		block_changed.emit(_blocking)


func _refresh() -> void:
	_guard_l.modulate = PRESSED_COLOR if _has_finger_on(Kind.GUARD_L) else IDLE_COLOR
	_guard_r.modulate = PRESSED_COLOR if _has_finger_on(Kind.GUARD_R) else IDLE_COLOR
