@tool
extends Node2D
class_name UIPanel

# A reusable UI panel component using sprites and Area2D
# Can slide in/out from any screen edge

signal clicked
signal opened
signal closed

enum SlideDirection { LEFT, RIGHT, TOP, BOTTOM }

@export var panel_texture: Texture2D:
	set(value):
		panel_texture = value
		_update_sprite()

@export var panel_size: Vector2 = Vector2(200, 200):
	set(value):
		panel_size = value
		_update_collision()

@export var shown_position: Vector2 = Vector2(100, 100)
@export var slide_from: SlideDirection = SlideDirection.RIGHT
@export var slide_duration: float = 0.4
@export var start_visible: bool = false

var is_visible_panel: bool = false
var hidden_position: Vector2
var _tween: Tween

@onready var sprite: Sprite2D = $Sprite2D
@onready var area: Area2D = $Area2D
@onready var collision: CollisionShape2D = $Area2D/CollisionShape2D

func _ready():
	if Engine.is_editor_hint():
		return
	
	_setup_collision()
	_calculate_hidden_position()
	_connect_signals()
	
	# Set initial position
	if start_visible:
		position = shown_position
		is_visible_panel = true
	else:
		position = hidden_position
		is_visible_panel = false

func _update_sprite():
	if sprite and panel_texture:
		sprite.texture = panel_texture

func _update_collision():
	if collision:
		var shape = collision.shape as RectangleShape2D
		if shape:
			shape.size = panel_size

func _setup_collision():
	if not collision.shape:
		collision.shape = RectangleShape2D.new()
	var shape = collision.shape as RectangleShape2D
	shape.size = panel_size

func _calculate_hidden_position():
	var screen_size = get_viewport().get_visible_rect().size
	var margin = 50
	
	match slide_from:
		SlideDirection.LEFT:
			hidden_position = Vector2(-panel_size.x - margin, shown_position.y)
		SlideDirection.RIGHT:
			hidden_position = Vector2(screen_size.x + margin, shown_position.y)
		SlideDirection.TOP:
			hidden_position = Vector2(shown_position.x, -panel_size.y - margin)
		SlideDirection.BOTTOM:
			hidden_position = Vector2(shown_position.x, screen_size.y + margin)

func _connect_signals():
	area.input_event.connect(_on_input_event)

func _on_input_event(_viewport: Node, event: InputEvent, _shape_idx: int):
	if event is InputEventMouseButton:
		if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			clicked.emit()
	elif event is InputEventScreenTouch:
		if event.pressed:
			clicked.emit()

func show_panel():
	if is_visible_panel:
		return
	
	_cancel_tween()
	is_visible_panel = true
	
	_tween = create_tween()
	_tween.set_ease(Tween.EASE_OUT)
	_tween.set_trans(Tween.TRANS_BACK)
	_tween.tween_property(self, "position", shown_position, slide_duration)
	_tween.finished.connect(func(): opened.emit())

func hide_panel():
	if not is_visible_panel:
		return
	
	_cancel_tween()
	is_visible_panel = false
	
	_tween = create_tween()
	_tween.set_ease(Tween.EASE_IN)
	_tween.set_trans(Tween.TRANS_BACK)
	_tween.tween_property(self, "position", hidden_position, slide_duration)
	_tween.finished.connect(func(): closed.emit())

func toggle_panel():
	if is_visible_panel:
		hide_panel()
	else:
		show_panel()

func _cancel_tween():
	if _tween and _tween.is_valid():
		_tween.kill()
