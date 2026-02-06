extends Node3D
class_name Building

# Base Building Script
# All buildings inherit from this. Handles production and animations.
# No combat - all combat happens in separate minigames.

signal production_tick(resource: String, amount: int)
signal building_destroyed(building: Building)
signal building_selected(building: Building)
signal construction_complete(building: Building)

enum BuildingState { CONSTRUCTING, ACTIVE }

# Building identity
@export var building_id: String = ""
@export var building_name: String = ""

# State
var state: BuildingState = BuildingState.ACTIVE
var level: int = 1
var grid_position: Vector2i = Vector2i.ZERO  # Position on GridMap

# Production settings (set from data)
var produces_resource: String = ""
var production_amount: int = 0
var production_interval: float = 1.0

# Construction
var build_time: float = 0.0
var build_progress: float = 0.0

# Deferred start flag (for loading before _ready)
var _pending_production_start: bool = false

# References
var production_timer: Timer
var animation_player: AnimationPlayer

# Visual feedback
var is_selected: bool = false

func _ready():
	_setup_production_timer()
	_find_animation_player()
	_setup_interaction()
	
	# Check if production was requested before _ready (from load_save_data)
	if _pending_production_start:
		_pending_production_start = false
		_start_production()
		return
	
	# Start production if building doesn't require construction
	if build_time <= 0:
		state = BuildingState.ACTIVE
		_start_production()
		_play_animation("idle")
	else:
		state = BuildingState.CONSTRUCTING
		_play_animation("construct")

func _setup_production_timer():
	production_timer = Timer.new()
	production_timer.name = "ProductionTimer"
	production_timer.one_shot = false
	production_timer.timeout.connect(_on_production_tick)
	add_child(production_timer)

func _find_animation_player():
	# Try to find AnimationPlayer in children
	animation_player = get_node_or_null("AnimationPlayer")
	if not animation_player:
		for child in get_children():
			if child is AnimationPlayer:
				animation_player = child
				break

func _setup_interaction():
	# Find or create Area3D for click detection
	var area = get_node_or_null("Area3D")
	if area:
		area.input_ray_pickable = true
		area.input_event.connect(_on_input_event)
		area.mouse_entered.connect(_on_mouse_entered)
		area.mouse_exited.connect(_on_mouse_exited)

func _process(delta: float):
	if state == BuildingState.CONSTRUCTING:
		build_progress += delta
		if build_progress >= build_time:
			_complete_construction()

# ============================================
# INITIALIZATION
# ============================================

func initialize(data: Dictionary):
	"""Initialize building with data from BuildingManager"""
	building_id = data.get("id", "")
	building_name = data.get("name", "Building")
	build_time = data.get("build_time", 0.0)
	
	# Production settings
	var prod = data.get("production", null)
	if prod and prod is Dictionary:
		produces_resource = prod.get("resource", "")
		production_amount = prod.get("amount", 0)
		production_interval = prod.get("interval", 1.0)

func set_grid_position(pos: Vector2i):
	grid_position = pos

# ============================================
# PRODUCTION
# ============================================

func _start_production():
	# If timer not ready yet (called before _ready), defer
	if not production_timer:
		_pending_production_start = true
		return
	
	if produces_resource != "" and production_amount > 0:
		production_timer.wait_time = production_interval
		production_timer.start()
		_play_animation("working")

func _stop_production():
	if production_timer:
		production_timer.stop()

func _on_production_tick():
	if state != BuildingState.ACTIVE:
		return
	
	# Add resource via ResourceManager
	if ResourceManager:
		ResourceManager.add_amount(produces_resource, production_amount)
	
	production_tick.emit(produces_resource, production_amount)
	
	# Play production animation if available
	_play_animation("produce", false)  # Don't loop, return to working

func get_production_info() -> Dictionary:
	return {
		"resource": produces_resource,
		"amount": production_amount,
		"interval": production_interval
	}

# ============================================
# CONSTRUCTION
# ============================================

func _complete_construction():
	state = BuildingState.ACTIVE
	build_progress = build_time
	construction_complete.emit(self)
	_start_production()
	_play_animation("idle")

func get_build_progress() -> float:
	if build_time <= 0:
		return 1.0
	return clamp(build_progress / build_time, 0.0, 1.0)

func is_constructed() -> bool:
	return state == BuildingState.ACTIVE

# ============================================
# DESTROY (User-initiated only)
# ============================================

func destroy():
	"""Destroy this building (called by player via UI)"""
	_stop_production()
	building_destroyed.emit(self)
	
	# Play destroy animation if available, then remove
	if animation_player and animation_player.has_animation("destroy"):
		_play_animation("destroy", false)
		await animation_player.animation_finished
	queue_free()

# ============================================
# ANIMATION
# ============================================

func _play_animation(anim_name: String, loop: bool = true):
	if not animation_player:
		return
	
	if animation_player.has_animation(anim_name):
		if loop:
			animation_player.get_animation(anim_name).loop_mode = Animation.LOOP_LINEAR
		animation_player.play(anim_name)

func _on_animation_finished(anim_name: String):
	# Return to idle or working animation after one-shot animations
	if anim_name == "produce":
		if state == BuildingState.ACTIVE and produces_resource != "":
			_play_animation("working")
		else:
			_play_animation("idle")

# ============================================
# INTERACTION
# ============================================

func _on_input_event(_camera: Node, event: InputEvent, _position: Vector3, _normal: Vector3, _shape_idx: int):
	if event is InputEventMouseButton:
		if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			select()

func _on_mouse_entered():
	# Highlight effect
	_set_highlight(true)

func _on_mouse_exited():
	if not is_selected:
		_set_highlight(false)

func select():
	is_selected = true
	_set_highlight(true)
	building_selected.emit(self)

func deselect():
	is_selected = false
	_set_highlight(false)

func _set_highlight(enabled: bool):
	# Apply highlight shader or modulate
	var model = get_node_or_null("Model")
	if model and model is MeshInstance3D:
		if enabled:
			model.set_instance_shader_parameter("highlighted", true)
		else:
			model.set_instance_shader_parameter("highlighted", false)

# ============================================
# SERIALIZATION (for save/load)
# ============================================

func get_save_data() -> Dictionary:
	return {
		"building_id": building_id,
		"grid_position": {"x": grid_position.x, "y": grid_position.y},
		"level": level,
		"build_progress": build_progress,
		"state": state
	}

func load_save_data(data: Dictionary):
	level = data.get("level", 1)
	build_progress = data.get("build_progress", build_time)
	state = data.get("state", BuildingState.ACTIVE)
	
	if state == BuildingState.ACTIVE:
		_start_production()
