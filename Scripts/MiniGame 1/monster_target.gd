class_name MonsterTarget
extends Node2D

signal escaped(target)
signal hit(target)

const FRAME_SWAP_INTERVAL := 0.3
const TARGET_HALF_SIZE := 30.0
const OFF_SCREEN_MARGIN := 150.0
const MAX_LIFETIME := 15.0         # safety: give up after 15s outside view

var direction: Vector2 = Vector2.RIGHT
var speed: float = 120.0
var alive: bool = true

var _frame_timer: float = 0.0
var _current_frame: int = 0
var _escaped_fired: bool = false
var _was_visible: bool = false
var _lifetime: float = 0.0

@onready var body: ColorRect = $Body
@onready var frame_label: Label = $FrameLabel

func _ready():
	_apply_frame_visual()

func _process(delta):
	if not alive:
		return

	position += direction * speed * delta
	_lifetime += delta

	_frame_timer += delta
	if _frame_timer >= FRAME_SWAP_INTERVAL:
		_frame_timer -= FRAME_SWAP_INTERVAL
		_current_frame = 1 - _current_frame
		_apply_frame_visual()

	_check_off_screen()

func _apply_frame_visual():
	frame_label.text = str(_current_frame + 1)
	body.color = Color(0.85, 0.2, 0.2) if _current_frame == 0 else Color(0.95, 0.55, 0.15)

# ============================================
# OFF-SCREEN DETECTION
# ============================================

func _check_off_screen():
	# get_global_transform_with_canvas().origin = this node's position in
	# SCREEN pixels, correctly accounting for any Camera2D offset / zoom.
	var screen_pos := get_global_transform_with_canvas().origin
	var vp_size := get_viewport_rect().size

	# This is what prevents instant escape at spawn time — the target must
	# be on screen at least once before we're allowed to count it as escaped.
	if not _was_visible:
		if screen_pos.x >= 0.0 and screen_pos.x <= vp_size.x \
				and screen_pos.y >= 0.0 and screen_pos.y <= vp_size.y:
			_was_visible = true

	var off_left  := screen_pos.x < -OFF_SCREEN_MARGIN
	var off_right := screen_pos.x > vp_size.x + OFF_SCREEN_MARGIN

	if _was_visible and (off_left or off_right):
		_escape()
	elif _lifetime > MAX_LIFETIME and not _was_visible:
		alive = false
		queue_free()

func _escape():
	if _escaped_fired:
		return
	_escaped_fired = true
	alive = false
	escaped.emit(self)
	queue_free()

# ============================================
# HIT HANDLING
# ============================================

func take_hit():
	if not alive:
		return
	alive = false
	hit.emit(self)

	var tween := create_tween()
	tween.tween_property(self, "scale", Vector2.ZERO, 0.15) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(self, "modulate", Color(1, 1, 1, 0), 0.15)
	tween.tween_callback(queue_free)

func contains_point(global_point: Vector2) -> bool:
	var local := to_local(global_point)
	return absf(local.x) <= TARGET_HALF_SIZE and absf(local.y) <= TARGET_HALF_SIZE
