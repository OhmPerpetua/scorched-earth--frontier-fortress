extends Node3D

# Main World Controller
# Sets up BuildingManager references and handles global game logic

const BuildableGroundManagerScript = preload("res://Scripts/Citybuilder/BuildableGroundManager.gd")

@onready var grid_map: GridMap = $GridMap
@onready var buildings_container: Node3D = $Budynki
@onready var camera: Camera3D = $Camera3D
@onready var game_ui: CanvasLayer = $GameUIController

var buildable_ground_manager: Node3D = null

func _ready():
	# Set up BuildingManager references
	BuildingManager.grid_map = grid_map
	BuildingManager.buildings_container = buildings_container
	BuildingManager.camera = camera
	
	# Match grid cell size to GridMap
	if grid_map:
		BuildingManager.grid_cell_size = grid_map.cell_size
	
	# Connect UI signals
	if game_ui:
		game_ui.building_selected.connect(_on_building_selected)
		game_ui.building_cancelled.connect(_on_building_cancelled)
		game_ui.building_destroy_confirmed.connect(_on_building_destroy_confirmed)
		game_ui.building_move_requested.connect(_on_building_move_requested)
		game_ui.building_deselected.connect(_on_building_deselected)
	
	# Connect BuildingManager signals
	BuildingManager.building_placed.connect(_on_building_placed)
	BuildingManager.building_upgraded.connect(_on_building_upgraded)
	BuildingManager.building_merged.connect(_on_building_merged)
	BuildingManager.wall_replaced.connect(_on_wall_replaced)
	BuildingManager.placement_cancelled.connect(_on_placement_cancelled)
	
	# Connect WallManager signals
	WallManager.wall_breach_prevented.connect(_on_wall_breach_prevented)
	
	# Now that everything is set up, load the saved game
	SaveManager.load_game()
	
	# If no fortress exists (new game), spawn the initial walls
	if not WallManager.has_initial_fortress():
		WallManager.spawn_initial_walls()
	
	# Create buildable ground manager (gravel overlay)
	_setup_buildable_ground()
	
	# Connect signals for any buildings loaded from save
	_connect_loaded_buildings()

## Android Back button (called by SaveManager). False = nothing was open.
func handle_back_request() -> bool:
	return game_ui != null and game_ui.close_top_layer()

func _setup_buildable_ground():
	"""Create the gravel ground overlay for the buildable area"""
	buildable_ground_manager = Node3D.new()
	buildable_ground_manager.set_script(BuildableGroundManagerScript)
	buildable_ground_manager.name = "BuildableGroundManager"
	add_child(buildable_ground_manager)

func _connect_loaded_buildings():
	"""Connect selection signals for buildings loaded from save file"""
	for building in BuildingManager.get_all_buildings():
		if building.has_signal("building_selected"):
			if not building.building_selected.is_connected(_on_placed_building_clicked):
				building.building_selected.connect(_on_placed_building_clicked)

func _on_building_selected(building_type: String):
	# Start placement mode in BuildingManager
	BuildingManager.start_placement(building_type)

func _on_building_cancelled():
	BuildingManager.cancel_placement()

func _on_building_placed(building: Node3D, _grid_pos: Vector2i):
	# Connect to the placed building's selection signal
	if building.has_signal("building_selected"):
		building.building_selected.connect(_on_placed_building_clicked)

func _on_building_upgraded(_old_building_id: String, new_building: Node3D, _grid_pos: Vector2i):
	# Connect to the upgraded building's selection signal
	if new_building.has_signal("building_selected"):
		new_building.building_selected.connect(_on_placed_building_clicked)

func _on_building_merged(new_building: Node3D, _grid_pos: Vector2i):
	# Same as upgrades: the merged building needs its click signal connected
	if new_building.has_signal("building_selected"):
		new_building.building_selected.connect(_on_placed_building_clicked)

func _on_wall_replaced(new_wall: Node3D, _grid_pos: Vector2i):
	# Connect to the replaced wall's selection signal
	if new_wall.has_signal("building_selected"):
		new_wall.building_selected.connect(_on_placed_building_clicked)

func _on_placement_cancelled():
	# Return UI to main state
	if game_ui and game_ui.is_in_building_mode():
		game_ui.exit_building_mode()

func _on_placed_building_clicked(building: Node3D):
	# Merge mode: a click picks the merge partner instead of selecting the building.
	if BuildingManager.is_merging:
		if BuildingManager.merge_candidates.has(building):
			BuildingManager.try_merge_with(building)
		elif building != BuildingManager.merge_source and building.has_method("deselect"):
			# Not a valid partner - undo the highlight its own click just gave it
			building.deselect()
		return

	# While placing/choosing a building the UI ignores clicks on placed buildings,
	# so don't leave the clicked one highlighted.
	if game_ui and game_ui.is_in_building_mode():
		if building.has_method("deselect"):
			building.deselect()
		return

	# Only one building can be selected: clear the highlight on every other one.
	for other in BuildingManager.get_all_buildings():
		if other != building and other.has_method("deselect"):
			other.deselect()

	# Tell UI to show building selection panel
	if game_ui:
		game_ui.select_placed_building(building)

func _on_building_deselected():
	# Deselect all buildings
	for building in BuildingManager.get_all_buildings():
		if building.has_method("deselect"):
			building.deselect()

func _on_building_destroy_confirmed(building: Node3D):
	# Get grid position and remove via BuildingManager
	if "grid_position" in building:
		var result = BuildingManager.remove_building(building.grid_position)
		if not result:
			# Removal was blocked (e.g., wall breach prevention)
			if game_ui:
				game_ui.deselect_placed_building()
	else:
		# Fallback: just queue_free
		building.queue_free()

func _on_wall_breach_prevented(grid_pos: Vector2i):
	# Show feedback to player that wall cannot be destroyed
	print("Cannot destroy wall at ", grid_pos, " - would create breach in fortress!")
	# TODO: Add visual/audio feedback to player

func _on_building_move_requested(building: Node3D):
	# TODO: Implement building move mode
	# For now, just print
	print("Move requested for building at: ", building.grid_position if "grid_position" in building else "unknown")

# Ghost dragging. A press that starts on the ghost drags it; a press anywhere else
# is left to the camera. UI controls consume their own input before _unhandled_input.
const GHOST_GRAB_RADIUS := 90.0

var _drag_finger := -1            # -1 = not dragging, -2 = dragging with the mouse
var _grab_offset := Vector2.ZERO  # keeps the ghost from jumping to the finger

func _unhandled_input(event: InputEvent) -> void:
	if not BuildingManager.is_placing:
		return
	if event is InputEventScreenTouch and event.pressed and event.index == 0:
		_try_grab(event.position, event.index)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
			and event.device != InputEvent.DEVICE_ID_EMULATION:
		_try_grab(event.position, -2)

func _try_grab(screen_pos: Vector2, finger: int) -> void:
	var ghost := BuildingManager.placement_preview
	if not is_instance_valid(ghost):
		return
	var ghost_screen := camera.unproject_position(ghost.global_position)
	var roof_screen := camera.unproject_position(ghost.global_position + Vector3.UP * 2.0)
	var closest := Geometry2D.get_closest_point_to_segment(screen_pos, ghost_screen, roof_screen)
	if screen_pos.distance_to(closest) > GHOST_GRAB_RADIUS:
		return
	_drag_finger = finger
	_grab_offset = ghost_screen - screen_pos
	BuildingManager.preview_dragged = true
	camera.drag_locked = true

func _stop_drag() -> void:
	_drag_finger = -1
	BuildingManager.preview_dragged = false
	camera.drag_locked = false

func _input(event: InputEvent):
	if _drag_finger != -1:
		if not BuildingManager.is_placing:
			_stop_drag()
		elif event is InputEventScreenDrag and event.index == _drag_finger:
			BuildingManager.move_preview(event.position + _grab_offset)
		elif event is InputEventScreenTouch and event.pressed and event.index != _drag_finger:
			_stop_drag()  # second finger: the player is pinching
		elif event is InputEventScreenTouch and not event.pressed and event.index == _drag_finger:
			_stop_drag()
		elif _drag_finger == -2 and event is InputEventMouseMotion:
			BuildingManager.move_preview(event.position + _grab_offset)
		elif _drag_finger == -2 and event is InputEventMouseButton and not event.pressed \
				and event.button_index == MOUSE_BUTTON_LEFT:
			_stop_drag()

	if BuildingManager.is_placing:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
			# End placement but keep building menu open
			BuildingManager.end_placement()
			get_viewport().set_input_as_handled()

	# Merge mode: right click backs out (Esc is handled by the UI)
	elif BuildingManager.is_merging:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
			BuildingManager.cancel_merge()
			get_viewport().set_input_as_handled()
	
	# Handle click outside building to deselect
	elif game_ui and game_ui.is_building_selected():
		if event is InputEventMouseButton:
			if event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
				game_ui.deselect_placed_building()
				get_viewport().set_input_as_handled()
