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
var grid_position: Vector2i = Vector2i.ZERO  # Position on GridMap (top-left tile)
# Tiles covered. Vector2i.ZERO = use the "size" from the definition (set for merged buildings).
var footprint_size: Vector2i = Vector2i.ZERO

# Production settings (set from data)
var produces_resource: String = ""
var production_amount: float = 0.0
# Fractional output is paid out as whole units; the leftover carries to the next tick.
var _production_remainder: float = 0.0
var production_interval: float = 1.0
# Optional inputs eaten on every production tick, e.g. {"iron_ore": 2}. Empty = free.
var consumes: Dictionary = {}
# The full data-file entry this building was created from (effects like storage, boost, ...).
var definition: Dictionary = {}

# Construction
# Construction is measured in TOKENS (earned in minigames), not seconds.
var build_tokens: int = 0
# Value of TokenManager.tokens_total when construction began (-1 = not started yet).
var construction_start_token: int = -1
# 0..1, derived from the tokens above. Kept for the UI.
var build_progress: float = 0.0
var _progress_indicator: Node3D = null

# Deferred start flag (for loading before _ready)
var _pending_production_start: bool = false

# References
var production_timer: Timer
var animation_player: AnimationPlayer
var outline_meshes: Array[MeshInstance3D] = []  # Duplicate meshes with outline shader

# Visual feedback
var is_selected: bool = false

# Selection outline settings
const SELECTION_COLOR := Color(0.2, 0.8, 1.0, 1.0)  # Light blue
const HOVER_COLOR := Color(1.0, 1.0, 0.5, 0.8)  # Light yellow
const OUTLINE_SHADER_PATH := "res://Shaders/outline.gdshader"
# Loading circle shown in front of the building while it is being constructed
const CONSTRUCTION_PROGRESS_SCENE := "res://Scenes/city builder/ConstructionProgress.tscn"
var outline_shader: Shader = null

# Merge mode: candidates light up green while the player picks a partner
const MERGE_COLOR := Color(0.3, 1.0, 0.4, 0.9)
const MERGE_HOVER_COLOR := Color(0.7, 1.0, 0.7, 1.0)
var merge_candidate: bool = false
var _hovered: bool = false

func _ready():
	_setup_production_timer()
	_find_animation_player()
	_setup_interaction()
	_load_outline_shader()
	# Defer outline creation to ensure all children are ready
	call_deferred("_create_outline_meshes")
	
	# Check if production was requested before _ready (from load_save_data)
	if _pending_production_start:
		_pending_production_start = false
		_start_production()
		return
	
	# Start production if building doesn't require construction
	if build_tokens <= 0:
		state = BuildingState.ACTIVE
		_start_production()
		_play_animation("idle")
	else:
		state = BuildingState.CONSTRUCTING
		if construction_start_token < 0:
			construction_start_token = TokenManager.tokens_total
		TokenManager.token_earned.connect(_on_token_earned)
		_show_progress_indicator()
		_play_animation("construct")
		# Tokens may have been earned while the city was not loaded (inside a minigame)
		_check_construction()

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
	if animation_player and not animation_player.animation_finished.is_connected(_on_animation_finished):
		animation_player.animation_finished.connect(_on_animation_finished)

func _setup_interaction():
	# Find or create Area3D for click detection
	var area = get_node_or_null("Area3D")
	if area:
		area.input_ray_pickable = true
		area.input_event.connect(_on_input_event)
		area.mouse_entered.connect(_on_mouse_entered)
		area.mouse_exited.connect(_on_mouse_exited)

# ============================================
# INITIALIZATION
# ============================================

func initialize(data: Dictionary):
	"""Initialize building with data from BuildingManager"""
	definition = data.duplicate(true)
	building_id = data.get("id", "")
	building_name = data.get("name", "Building")
	build_tokens = int(data.get("build_tokens", 0))
	level = int(data.get("level", 1))
	
	# Production settings
	var prod = data.get("production", null)
	if prod and prod is Dictionary:
		produces_resource = prod.get("resource", "")
		production_amount = float(prod.get("amount", 0))
		production_interval = prod.get("interval", 1.0)
		consumes = prod.get("consumes", {})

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
	
	# Output is capped (full silo, no free housing): idle instead of wasting the inputs.
	if BuildingEffects.is_output_full(produces_resource):
		return
	
	# Inputs: if the player can't pay this tick, the building idles until they can.
	if not consumes.is_empty():
		if not ResourceManager.spend(consumes):
			return
	
	# Fractional production (e.g. 2.5 per tick): pay whole units, carry the rest over.
	_production_remainder += production_amount * BuildingEffects.get_production_multiplier(self)
	var whole_amount := int(floor(_production_remainder))
	_production_remainder -= whole_amount
	
	if whole_amount > 0 and ResourceManager:
		ResourceManager.add_amount(produces_resource, whole_amount)
	
	production_tick.emit(produces_resource, whole_amount)
	
	# Play production animation if available
	_play_animation("produce", false)  # Don't loop, return to working

func get_production_info() -> Dictionary:
	return {
		"resource": produces_resource,
		"amount": production_amount,
		"interval": production_interval
	}

# ============================================
# ACTIONS & EFFECTS
# Buildings can add up to two buttons to the selection panel (generator, trading post).
# Override these in the building's own script.
# ============================================

## Each entry: {"text": String, "enabled": bool}. Return [] for no buttons.
func get_actions() -> Array:
	return []

func perform_action(_index: int) -> void:
	pass

## Extra line under the production label (e.g. the generator timer).
func get_status_text() -> String:
	return ""

## Whether this building's "boost" applies right now (the generator overrides it).
func is_effect_active() -> bool:
	return state == BuildingState.ACTIVE

# ============================================
# CONSTRUCTION
# ============================================

func _on_token_earned(_total_tokens: int, _source: String) -> void:
	_check_construction()


## Progress = tokens earned since construction began. Every token advances it by 1.
func _check_construction() -> void:
	if state != BuildingState.CONSTRUCTING:
		return
	var done := TokenManager.tokens_total - construction_start_token
	build_progress = clampf(float(done) / float(maxi(build_tokens, 1)), 0.0, 1.0)
	_update_progress_indicator(done)
	if done >= build_tokens:
		_complete_construction()


func _complete_construction():
	if TokenManager.token_earned.is_connected(_on_token_earned):
		TokenManager.token_earned.disconnect(_on_token_earned)
	state = BuildingState.ACTIVE
	build_progress = 1.0
	_remove_progress_indicator()
	construction_complete.emit(self)
	_start_production()
	_play_animation("idle")

func get_build_progress() -> float:
	if build_tokens <= 0:
		return 1.0
	if state == BuildingState.CONSTRUCTING:
		_check_construction()
	return build_progress

## Construction steps finished so far (shown to the player as "x/n" together with build_tokens).
func get_construction_done() -> int:
	if state != BuildingState.CONSTRUCTING:
		return build_tokens
	return clampi(TokenManager.tokens_total - construction_start_token, 0, build_tokens)


# ---- loading circle in front of the building ----

func _show_progress_indicator() -> void:
	if _progress_indicator or not ResourceLoader.exists(CONSTRUCTION_PROGRESS_SCENE):
		return
	_progress_indicator = (load(CONSTRUCTION_PROGRESS_SCENE) as PackedScene).instantiate()
	# Bigger buildings get a bigger circle, floating at about half their height
	var footprint := BuildingManager.get_building_footprint(self)
	var factor := clampf(1.0 + 0.3 * (maxi(footprint.x, footprint.y) - 1), 1.0, 3.5)
	_progress_indicator.scale = Vector3.ONE * factor
	_progress_indicator.position = Vector3(0.0, 1.5 * factor, 0.0)
	add_child(_progress_indicator)  # added first: the indicator's nodes are ready when set_progress runs

func _update_progress_indicator(done: int) -> void:
	if is_instance_valid(_progress_indicator):
		_progress_indicator.set_progress(clampi(done, 0, build_tokens), build_tokens)

func _remove_progress_indicator() -> void:
	if is_instance_valid(_progress_indicator):
		_progress_indicator.queue_free()
	_progress_indicator = null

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
		else:
			animation_player.get_animation(anim_name).loop_mode = Animation.LOOP_NONE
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
	var should_select = false
	
	if event is InputEventMouseButton:
		if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			should_select = true
	elif event is InputEventScreenTouch:
		if event.pressed:
			should_select = true
	
	if should_select:
		# Check if mouse/touch is over UI - don't process click if it is
		var ui_controllers = get_tree().get_nodes_in_group("ui_controller")
		for ui in ui_controllers:
			if ui.has_method("is_mouse_over_ui") and ui.is_mouse_over_ui():
				return
		select()

func _on_mouse_entered():
	# Highlight effect
	_hovered = true
	_set_highlight(true)

func _on_mouse_exited():
	_hovered = false
	if merge_candidate:
		_set_highlight(true)  # stay lit (colour drops back from the hover shade)
	elif not is_selected:
		_set_highlight(false)

func select():
	is_selected = true
	_set_highlight(true)
	building_selected.emit(self)

func deselect():
	is_selected = false
	_set_highlight(merge_candidate)

## Called by BuildingManager while the player is choosing a merge partner.
func set_merge_candidate(enabled: bool):
	merge_candidate = enabled
	_set_highlight(enabled or is_selected or _hovered)

func _set_highlight(enabled: bool):
	# Show/hide outline meshes
	var color = SELECTION_COLOR if is_selected else HOVER_COLOR
	if merge_candidate and not is_selected:
		color = MERGE_HOVER_COLOR if _hovered else MERGE_COLOR
	
	for outline_mesh in outline_meshes:
		if is_instance_valid(outline_mesh):
			outline_mesh.visible = enabled
			# Update outline color
			var mat = outline_mesh.material_override
			if mat and mat is ShaderMaterial:
				mat.set_shader_parameter("outline_color", color)

func _load_outline_shader():
	"""Load the outline shader"""
	if ResourceLoader.exists(OUTLINE_SHADER_PATH):
		outline_shader = load(OUTLINE_SHADER_PATH)

func _create_outline_meshes():
	"""Create outline meshes for all MeshInstance3D children"""
	if not outline_shader:
		return
	
	# Find all mesh instances in the building
	var mesh_instances = _find_mesh_instances(self)
	
	for mesh_instance in mesh_instances:
		if not mesh_instance.mesh:
			continue
		
		# Create duplicate mesh for outline
		var outline_mesh = MeshInstance3D.new()
		outline_mesh.name = mesh_instance.name + "_Outline"
		outline_mesh.mesh = mesh_instance.mesh
		# Copy the local transform from the original mesh
		outline_mesh.transform = mesh_instance.transform
		outline_mesh.visible = false
		outline_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		
		# Create shader material for outline
		var shader_mat = ShaderMaterial.new()
		shader_mat.shader = outline_shader
		shader_mat.set_shader_parameter("outline_color", SELECTION_COLOR)
		shader_mat.set_shader_parameter("outline_scale", 1.08)  # 8% larger than original
		shader_mat.set_shader_parameter("pulse_speed", 2.0)
		shader_mat.set_shader_parameter("pulse_amount", 0.3)
		
		# Use material_override to apply shader to entire mesh
		outline_mesh.material_override = shader_mat
		
		# Add as child to the same parent as the original mesh
		mesh_instance.get_parent().add_child(outline_mesh)
		outline_meshes.append(outline_mesh)

func _find_mesh_instances(node: Node) -> Array[MeshInstance3D]:
	"""Recursively find all MeshInstance3D nodes"""
	var result: Array[MeshInstance3D] = []
	
	for child in node.get_children():
		if child is MeshInstance3D:
			# Skip outline meshes we created
			if not child.name.ends_with("_Outline"):
				result.append(child)
		# Recurse into children
		result.append_array(_find_mesh_instances(child))
	
	return result

# ============================================
# SERIALIZATION (for save/load)
# ============================================

func get_save_data() -> Dictionary:
	var data := {
		"building_id": building_id,
		"grid_position": {"x": grid_position.x, "y": grid_position.y},
		"level": level,
		"production_amount": production_amount,
		"build_progress": build_progress,
		"state": state
	}
	if state == BuildingState.CONSTRUCTING:
		data["start_token"] = construction_start_token
	# Only merged buildings have their own footprint and rotation to remember
	if footprint_size != Vector2i.ZERO:
		data["footprint_x"] = footprint_size.x
		data["footprint_y"] = footprint_size.y
		data["rotation_y"] = rotation.y
	return data

func load_save_data(data: Dictionary):
	level = data.get("level", 1)
	production_amount = float(data.get("production_amount", production_amount))
	# Merged buildings: restore the combined footprint and the way the model faces
	var saved_footprint := Vector2i(int(data.get("footprint_x", 0)), int(data.get("footprint_y", 0)))
	if saved_footprint != Vector2i.ZERO:
		footprint_size = saved_footprint
		rotation.y = float(data.get("rotation_y", rotation.y))
	build_progress = data.get("build_progress", 1.0)
	construction_start_token = int(data.get("start_token", -1))
	state = data.get("state", BuildingState.ACTIVE)
	
	if state == BuildingState.ACTIVE:
		_start_production()
