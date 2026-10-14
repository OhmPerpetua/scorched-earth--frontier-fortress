extends Node

# BuildingManager - Handles building placement, data, and management
# Add to Project > Project Settings > Autoload as "BuildingManager"

signal building_placed(building: Node3D, grid_pos: Vector2i)
signal building_removed(building_id: String, grid_pos: Vector2i)
signal building_upgraded(old_building_id: String, new_building: Node3D, grid_pos: Vector2i)
signal wall_replaced(new_wall: Node3D, grid_pos: Vector2i)
signal placement_cancelled()
signal placement_started(building_id: String)

const BUILDINGS_DATA_PATH := "res://Data/buildings_data.json"

# Wall auto-tiling scene paths
const WALL_CORNER_SCENE := "res://Scenes/Buildings/WallCorner.tscn"
const WALL_STRAIGHT_SCENE := "res://Scenes/Buildings/Wall.tscn"

# Building definitions loaded from JSON
var building_definitions: Dictionary = {}  # Directly buildable buildings
var upgrade_definitions: Dictionary = {}   # Upgrade-only buildings (not directly buildable)
var categories: Dictionary = {}

# Placed buildings tracking
var placed_buildings: Dictionary = {}  # grid_pos -> Building node

# Wall tracking for auto-tiling
var wall_positions: Dictionary = {}  # grid_pos -> wall node (subset of placed_buildings for walls only)

# Placement mode
var is_placing: bool = false
var current_placement_id: String = ""
var placement_preview: Node3D = null
var valid_placement: bool = false

# Grid settings (should match your GridMap)
var grid_cell_size: Vector3 = Vector3(10, 10, 10)

# Grid overlay settings
var grid_overlay: MeshInstance3D = null
var grid_overlay_radius: float = 50.0  # Radius around mouse in world units (meters)
var grid_overlay_color: Color = Color(1.0, 1.0, 1.0, 0.4)  # Buildable area
var grid_occupied_color: Color = Color(1.0, 0.3, 0.3, 0.5)  # Occupied
var grid_unbuildable_color: Color = Color(0.5, 0.3, 0.1, 0.3)  # Outside buildable area
var grid_wall_expansion_color: Color = Color(0.3, 0.6, 1.0, 0.4)  # Valid wall expansion
var _last_grid_center: Vector2i = Vector2i.ZERO

# References (set by main_world)
var grid_map: GridMap = null
var buildings_container: Node3D = null
var camera: Camera3D = null

func _ready():
	_load_building_definitions()

# ============================================
# DATA LOADING
# ============================================

func _load_building_definitions():
	if not FileAccess.file_exists(BUILDINGS_DATA_PATH):
		push_warning("BuildingManager: No buildings_data.json found")
		return
	
	var file = FileAccess.open(BUILDINGS_DATA_PATH, FileAccess.READ)
	if file:
		var json_text = file.get_as_text()
		file.close()
		
		var json = JSON.new()
		var error = json.parse(json_text)
		if error == OK:
			var data = json.get_data()
			_parse_definitions(data)
		else:
			push_error("BuildingManager: Failed to parse buildings_data.json")

func _parse_definitions(data: Dictionary):
	if data.has("categories"):
		categories = data["categories"]
	
	if data.has("buildings"):
		building_definitions = data["buildings"]
	
	if data.has("upgrades"):
		upgrade_definitions = data["upgrades"]

# ============================================
# BUILDING INFO ACCESS
# ============================================

func get_building_definition(building_id: String) -> Dictionary:
	"""Get building definition from either buildings or upgrades section"""
	if building_definitions.has(building_id):
		return building_definitions[building_id]
	if upgrade_definitions.has(building_id):
		return upgrade_definitions[building_id]
	return {}

func is_upgrade_only(building_id: String) -> bool:
	"""Check if a building is only available through upgrades"""
	return upgrade_definitions.has(building_id)

func get_building_cost(building_id: String) -> Dictionary:
	var def = get_building_definition(building_id)
	return def.get("cost", {})

func get_all_building_ids() -> Array:
	return building_definitions.keys()

func get_buildings_by_category(category_id: String) -> Array:
	var result = []
	for id in building_definitions.keys():
		if building_definitions[id].get("category", "") == category_id:
			result.append(id)
	return result

# ============================================
# PLACEMENT MODE
# ============================================

func start_placement(building_id: String):
	if not building_definitions.has(building_id):
		push_error("BuildingManager: Unknown building: " + building_id)
		return
	
	# Check if can afford
	var cost = get_building_cost(building_id)
	if not ResourceManager.can_afford(cost):
		push_warning("Cannot afford " + building_id)
		return
	
	is_placing = true
	current_placement_id = building_id
	placement_started.emit(building_id)
	
	# Create preview
	_create_placement_preview(building_id)
	
	# Create grid overlay
	_create_grid_overlay()

func cancel_placement():
	# Guard against recursive calls
	if not is_placing:
		return
	
	_cleanup_placement()
	placement_cancelled.emit()

func end_placement():
	"""End placement mode without closing the building menu (for after placing a building)"""
	if not is_placing:
		return
	
	_cleanup_placement()
	# Don't emit placement_cancelled - menu should stay open

func _cleanup_placement():
	"""Clean up placement preview and grid overlay"""
	is_placing = false
	current_placement_id = ""
	
	if placement_preview:
		placement_preview.queue_free()
		placement_preview = null
	
	# Remove grid overlay
	if grid_overlay:
		grid_overlay.queue_free()
		grid_overlay = null

func _create_placement_preview(building_id: String):
	var def = get_building_definition(building_id)
	var scene_path = def.get("scene_path", "")
	
	if scene_path != "" and ResourceLoader.exists(scene_path):
		var scene = load(scene_path)
		placement_preview = scene.instantiate()
		placement_preview.set_meta("is_preview", true)
		
		# Make semi-transparent
		_set_preview_material(placement_preview, Color(0, 1, 0, 0.5))
		
		# Disable scripts/timers on preview
		placement_preview.set_process(false)
		placement_preview.set_physics_process(false)
		
		if buildings_container:
			buildings_container.add_child(placement_preview)
	else:
		# Fallback: create a simple box preview
		placement_preview = _create_simple_preview(def)
		if buildings_container:
			buildings_container.add_child(placement_preview)

func _create_simple_preview(def: Dictionary) -> Node3D:
	var preview = Node3D.new()
	var mesh_instance = MeshInstance3D.new()
	var box_mesh = BoxMesh.new()
	
	var size = def.get("size", [1, 1])
	box_mesh.size = Vector3(size[0] * 2, 2, size[1] * 2)
	
	var material = StandardMaterial3D.new()
	material.albedo_color = Color(0, 1, 0, 0.5)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	box_mesh.material = material
	
	mesh_instance.mesh = box_mesh
	mesh_instance.position.y = 1
	preview.add_child(mesh_instance)
	
	return preview

func _set_preview_material(node: Node3D, color: Color):
	# Recursively set transparency on all mesh instances
	for child in node.get_children():
		if child is MeshInstance3D:
			var mesh = child.mesh
			if mesh:
				var mat = StandardMaterial3D.new()
				mat.albedo_color = color
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				child.material_override = mat
		if child is Node3D:
			_set_preview_material(child, color)

# ============================================
# PLACEMENT VALIDATION & EXECUTION
# ============================================

func _process(_delta: float):
	if is_placing and placement_preview:
		_update_placement_preview()
		_update_grid_overlay()

func _update_placement_preview():
	if not camera:
		return
	
	# Raycast from mouse to find ground position
	var mouse_pos = camera.get_viewport().get_mouse_position()
	var ray_origin = camera.project_ray_origin(mouse_pos)
	var ray_dir = camera.project_ray_normal(mouse_pos)
	
	# Intersect with ground plane (y = 0)
	var plane = Plane(Vector3.UP, 0)
	var intersection = plane.intersects_ray(ray_origin, ray_dir)
	
	if intersection:
		# Snap to grid
		var grid_pos = world_to_grid(intersection)
		var def = get_building_definition(current_placement_id)
		var size = def.get("size", [1, 1])
		var world_pos = grid_to_world(grid_pos, size)
		placement_preview.position = world_pos
		
		# Check if valid placement
		valid_placement = is_valid_placement(grid_pos)
		
		# Update preview color
		var color = Color(0, 1, 0, 0.5) if valid_placement else Color(1, 0, 0, 0.5)
		_set_preview_material(placement_preview, color)

func _create_grid_overlay():
	if grid_overlay:
		grid_overlay.queue_free()
	
	grid_overlay = MeshInstance3D.new()
	grid_overlay.name = "GridOverlay"
	
	# Create material for the grid lines with vertex color support
	var material = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true  # Use vertex colors for the grid
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	grid_overlay.material_override = material
	
	if buildings_container:
		buildings_container.add_child(grid_overlay)
	
	_last_grid_center = Vector2i(-9999, -9999)  # Force initial update

func _update_grid_overlay():
	if not grid_overlay or not camera:
		return
	
	# Get mouse intersection with ground
	var mouse_pos = camera.get_viewport().get_mouse_position()
	var ray_origin = camera.project_ray_origin(mouse_pos)
	var ray_dir = camera.project_ray_normal(mouse_pos)
	
	var plane = Plane(Vector3.UP, 0)
	var intersection = plane.intersects_ray(ray_origin, ray_dir)
	
	if not intersection:
		return
	
	var center_grid = world_to_grid(intersection)
	
	# Only regenerate mesh if center has changed
	if center_grid == _last_grid_center:
		return
	_last_grid_center = center_grid
	
	# Calculate grid cells within radius
	var cells_radius = int(ceil(grid_overlay_radius / grid_cell_size.x))
	
	# Build the grid mesh
	var mesh = ImmediateMesh.new()
	grid_overlay.mesh = mesh
	
	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	
	var center_world = Vector3(
		center_grid.x * grid_cell_size.x + grid_cell_size.x / 2.0,
		0.05,  # Slightly above ground to prevent z-fighting
		center_grid.y * grid_cell_size.z + grid_cell_size.z / 2.0
	)
	
	# Draw grid lines for cells within the circular radius
	for x in range(-cells_radius, cells_radius + 1):
		for z in range(-cells_radius, cells_radius + 1):
			var cell_pos = Vector2i(center_grid.x + x, center_grid.y + z)
			var cell_world = Vector3(
				cell_pos.x * grid_cell_size.x,
				0.05,
				cell_pos.y * grid_cell_size.z
			)
			
			# Check if cell center is within circular radius
			var cell_center = cell_world + Vector3(grid_cell_size.x / 2.0, 0, grid_cell_size.z / 2.0)
			var dist = Vector2(cell_center.x - center_world.x, cell_center.z - center_world.z).length()
			if dist > grid_overlay_radius:
				continue
			
			# Calculate fade based on distance (fade starts at 50% of radius)
			var fade_start = grid_overlay_radius * 0.5
			var alpha_mult = 1.0
			if dist > fade_start:
				alpha_mult = 1.0 - ((dist - fade_start) / (grid_overlay_radius - fade_start))
				alpha_mult = clamp(alpha_mult, 0.0, 1.0)
			
			# Set color based on occupation and buildability with fade applied
			var cell_color: Color
			if placed_buildings.has(cell_pos):
				# Occupied cell - red
				cell_color = Color(grid_occupied_color.r, grid_occupied_color.g, grid_occupied_color.b, grid_occupied_color.a * alpha_mult)
			elif WallManager and WallManager.has_initial_fortress():
				# Check buildability based on current building type
				var is_buildable = WallManager.is_position_buildable(cell_pos)
				var is_wall_placement = current_placement_id == "wall"
				
				if is_buildable:
					# Inside buildable area - normal color
					cell_color = Color(grid_overlay_color.r, grid_overlay_color.g, grid_overlay_color.b, grid_overlay_color.a * alpha_mult)
				elif is_wall_placement and WallManager._is_touching_wall(cell_pos):
					# Valid wall expansion zone - blue
					cell_color = Color(grid_wall_expansion_color.r, grid_wall_expansion_color.g, grid_wall_expansion_color.b, grid_wall_expansion_color.a * alpha_mult)
				else:
					# Outside buildable area - dimmed
					cell_color = Color(grid_unbuildable_color.r, grid_unbuildable_color.g, grid_unbuildable_color.b, grid_unbuildable_color.a * alpha_mult)
			else:
				# No fortress yet - all buildable
				cell_color = Color(grid_overlay_color.r, grid_overlay_color.g, grid_overlay_color.b, grid_overlay_color.a * alpha_mult)
			mesh.surface_set_color(cell_color)
			
			# Draw cell outline (4 edges)
			var corners = [
				cell_world,
				cell_world + Vector3(grid_cell_size.x, 0, 0),
				cell_world + Vector3(grid_cell_size.x, 0, grid_cell_size.z),
				cell_world + Vector3(0, 0, grid_cell_size.z)
			]
			
			# Bottom edge
			mesh.surface_add_vertex(corners[0])
			mesh.surface_add_vertex(corners[1])
			# Right edge
			mesh.surface_add_vertex(corners[1])
			mesh.surface_add_vertex(corners[2])
			# Top edge
			mesh.surface_add_vertex(corners[2])
			mesh.surface_add_vertex(corners[3])
			# Left edge
			mesh.surface_add_vertex(corners[3])
			mesh.surface_add_vertex(corners[0])
	
	mesh.surface_end()

func is_valid_placement(grid_pos: Vector2i) -> bool:
	# Check if cell is already occupied
	if placed_buildings.has(grid_pos):
		return false
	
	# Check building size
	var def = get_building_definition(current_placement_id)
	var size = def.get("size", [1, 1])
	
	for x in range(size[0]):
		for y in range(size[1]):
			var check_pos = Vector2i(grid_pos.x + x, grid_pos.y + y)
			if placed_buildings.has(check_pos):
				return false
	
	# Use WallManager for placement validation if available
	if WallManager and WallManager.has_initial_fortress():
		return WallManager.can_place_building(grid_pos, current_placement_id)
	
	# Fallback: allow placement anywhere if no fortress yet
	return true

func try_place_building() -> bool:
	if not is_placing or not valid_placement:
		return false
	
	var mouse_pos = camera.get_viewport().get_mouse_position()
	var ray_origin = camera.project_ray_origin(mouse_pos)
	var ray_dir = camera.project_ray_normal(mouse_pos)
	
	var plane = Plane(Vector3.UP, 0)
	var intersection = plane.intersects_ray(ray_origin, ray_dir)
	
	if intersection:
		var grid_pos = world_to_grid(intersection)
		return place_building(current_placement_id, grid_pos)
	
	return false

func place_building(building_id: String, grid_pos: Vector2i) -> bool:
	if not is_valid_placement(grid_pos):
		return false
	
	var def = get_building_definition(building_id)
	var cost = def.get("cost", {})
	
	# Spend resources
	if not ResourceManager.spend(cost):
		return false
	
	# Create building
	var scene_path = def.get("scene_path", "")
	var building: Node3D
	
	if scene_path != "" and ResourceLoader.exists(scene_path):
		var scene = load(scene_path)
		building = scene.instantiate()
		# Store scene path for wall auto-tiling system
		building.set_meta("wall_scene_path", scene_path)
	else:
		# Fallback: create placeholder
		building = _create_placeholder_building(def)
	
	# Position building - center across all cells the building occupies
	var size = def.get("size", [1, 1])
	var world_pos = grid_to_world(grid_pos, size)
	building.position = world_pos
	
	# Initialize building
	if building.has_method("initialize"):
		var init_data = def.duplicate()
		init_data["id"] = building_id
		building.initialize(init_data)
	
	if building.has_method("set_grid_position"):
		building.set_grid_position(grid_pos)
	
	# Add to scene
	if buildings_container:
		buildings_container.add_child(building)
	
	# Track placement - use size already defined above
	for x in range(size[0]):
		for y in range(size[1]):
			var occupy_pos = Vector2i(grid_pos.x + x, grid_pos.y + y)
			placed_buildings[occupy_pos] = building
	
	# Track walls for auto-tiling
	if building_id == "wall":
		wall_positions[grid_pos] = building
		_update_wall_and_neighbors(grid_pos)
		# Check if this wall creates a new enclosed area
		if WallManager:
			WallManager.check_new_enclosure(grid_pos)
		# For walls, keep placement mode active for continuous placement
		building_placed.emit(building, grid_pos)
		return true
	
	building_placed.emit(building, grid_pos)
	
	# End placement mode for non-wall buildings (menu stays open)
	end_placement()
	
	return true

func _create_placeholder_building(def: Dictionary) -> Node3D:
	var building = Node3D.new()
	var mesh_instance = MeshInstance3D.new()
	var box_mesh = BoxMesh.new()
	
	var size = def.get("size", [1, 1])
	box_mesh.size = Vector3(size[0] * 2, 2, size[1] * 2)
	
	mesh_instance.mesh = box_mesh
	mesh_instance.position.y = 1
	building.add_child(mesh_instance)
	
	return building

# ============================================
# GRID UTILITIES
# ============================================

func world_to_grid(world_pos: Vector3) -> Vector2i:
	# Convert world position to grid position (floored to get the cell)
	var x = int(floor(world_pos.x / grid_cell_size.x))
	var z = int(floor(world_pos.z / grid_cell_size.z))
	return Vector2i(x, z)

func grid_to_world(grid_pos: Vector2i, building_size: Array = [1, 1]) -> Vector3:
	# Center the building across all cells it occupies
	# For a 1x1 building: center of that single cell
	# For a 2x2 building: center of the 4 cells it occupies
	var size_x = building_size[0] if building_size.size() > 0 else 1
	var size_z = building_size[1] if building_size.size() > 1 else 1
	return Vector3(
		grid_pos.x * grid_cell_size.x + (size_x * grid_cell_size.x) / 2.0,
		0,
		grid_pos.y * grid_cell_size.z + (size_z * grid_cell_size.z) / 2.0
	)

# ============================================
# BUILDING MANAGEMENT
# ============================================

func get_building_at(grid_pos: Vector2i) -> Node3D:
	return placed_buildings.get(grid_pos, null)

func remove_building(grid_pos: Vector2i) -> bool:
	var building = placed_buildings.get(grid_pos, null)
	if not building:
		return false
	
	var building_id = ""
	if "building_id" in building:
		building_id = building.building_id
	
	# Check if this is a wall for neighbor updates later
	var was_wall = wall_positions.has(grid_pos)
	var wall_neighbors_to_update = []
	if was_wall:
		# Check if wall can be destroyed (WallManager validation)
		if WallManager and not WallManager.can_destroy_wall(grid_pos):
			WallManager.wall_breach_prevented.emit(grid_pos)
			return false
		wall_neighbors_to_update = _get_wall_neighbors(grid_pos)
		wall_positions.erase(grid_pos)
	
	# Find all cells this building occupies and remove them
	var cells_to_remove = []
	for pos in placed_buildings.keys():
		if placed_buildings[pos] == building:
			cells_to_remove.append(pos)
	
	for pos in cells_to_remove:
		placed_buildings.erase(pos)
	
	# Call destroy method if available (handles animation), otherwise queue_free
	if building.has_method("destroy"):
		building.destroy()
	else:
		building.queue_free()
	
	# Update neighboring walls after removal
	if was_wall:
		for neighbor_pos in wall_neighbors_to_update:
			_update_wall_appearance(neighbor_pos)
		# Recalculate buildable area after wall removal
		if WallManager:
			WallManager.expand_buildable_area()
	
	building_removed.emit(building_id, grid_pos)
	
	return true

func get_all_buildings() -> Array:
	var unique_buildings = []
	for building in placed_buildings.values():
		if not is_instance_valid(building):
			continue
		if building not in unique_buildings:
			unique_buildings.append(building)
	return unique_buildings

# ============================================
# WALL AUTO-TILING
# ============================================

func _get_wall_neighbors(grid_pos: Vector2i) -> Array:
	"""Get all wall positions adjacent to this position (cardinal directions only)"""
	var neighbors = []
	var directions = [
		Vector2i(0, -1),  # North
		Vector2i(1, 0),   # East
		Vector2i(0, 1),   # South
		Vector2i(-1, 0)   # West
	]
	
	for dir in directions:
		var check_pos = grid_pos + dir
		if wall_positions.has(check_pos):
			neighbors.append(check_pos)
	
	return neighbors

func _get_wall_neighbor_mask(grid_pos: Vector2i) -> Dictionary:
	"""Get a dictionary of which directions have wall neighbors"""
	return {
		"north": wall_positions.has(grid_pos + Vector2i(0, -1)),
		"east": wall_positions.has(grid_pos + Vector2i(1, 0)),
		"south": wall_positions.has(grid_pos + Vector2i(0, 1)),
		"west": wall_positions.has(grid_pos + Vector2i(-1, 0))
	}

func _should_be_straight_wall(grid_pos: Vector2i) -> Dictionary:
	"""
	Determine if a wall should be a straight piece and its rotation.
	Returns {"is_straight": bool, "rotation": float (in radians)}
	
	A wall is straight if it has exactly 2 neighbors in a straight line.
	"""
	var mask = _get_wall_neighbor_mask(grid_pos)
	var neighbor_count = 0
	for has_neighbor in mask.values():
		if has_neighbor:
			neighbor_count += 1
	
	# Straight wall: exactly 2 neighbors in a line
	if neighbor_count == 2:
		# Horizontal line (east-west)
		if mask["east"] and mask["west"]:
			return {"is_straight": true, "rotation": PI / 2.0}
		# Vertical line (north-south)
		if mask["north"] and mask["south"]:
			return {"is_straight": true, "rotation": 0.0}
	
	# Not a straight wall (corner piece)
	return {"is_straight": false, "rotation": _get_corner_rotation(mask)}

func _get_corner_rotation(mask: Dictionary) -> float:
	"""Get rotation for corner piece based on neighbor configuration"""
	# Default rotation (no neighbors or 1 neighbor)
	var rotation = 0.0
	
	# Count neighbors
	var neighbor_count = 0
	for has_neighbor in mask.values():
		if has_neighbor:
			neighbor_count += 1
	
	if neighbor_count == 0:
		# Standalone - no rotation needed
		return 0.0
	elif neighbor_count == 1:
		# Single neighbor - point towards it
		if mask["north"]:
			return PI  # 180 degrees
		elif mask["east"]:
			return -PI / 2.0  # -90 degrees
		elif mask["south"]:
			return 0.0  # 0 degrees
		elif mask["west"]:
			return PI / 2.0  # 90 degrees
	elif neighbor_count == 2:
		# L-shape corner - rotate to fit
		if mask["north"] and mask["east"]:
			return -PI / 2.0
		elif mask["east"] and mask["south"]:
			return 0.0
		elif mask["south"] and mask["west"]:
			return PI / 2.0
		elif mask["west"] and mask["north"]:
			return PI
	elif neighbor_count >= 3:
		# T-junction or cross - just use default
		return 0.0
	
	return rotation

func _update_wall_and_neighbors(grid_pos: Vector2i):
	"""Update this wall and all its neighbors"""
	_update_wall_appearance(grid_pos)
	
	var neighbors = _get_wall_neighbors(grid_pos)
	for neighbor_pos in neighbors:
		_update_wall_appearance(neighbor_pos)

func _update_wall_appearance(grid_pos: Vector2i):
	"""Update a single wall's appearance based on its neighbors"""
	if not wall_positions.has(grid_pos):
		return
	
	var old_wall = wall_positions[grid_pos]
	var wall_info = _should_be_straight_wall(grid_pos)
	
	# Determine which scene to use
	var target_scene_path = WALL_CORNER_SCENE
	if wall_info["is_straight"]:
		target_scene_path = WALL_STRAIGHT_SCENE
	
	# Check if we need to change the wall type
	var current_scene_path = ""
	if old_wall.has_meta("wall_scene_path"):
		current_scene_path = old_wall.get_meta("wall_scene_path")
	
	var needs_replacement = current_scene_path != target_scene_path
	
	if needs_replacement:
		# Replace the wall with the correct type
		var new_wall = _replace_wall(grid_pos, target_scene_path, wall_info["rotation"])
		if new_wall:
			wall_positions[grid_pos] = new_wall
			placed_buildings[grid_pos] = new_wall
	else:
		# Just update rotation
		old_wall.rotation.y = wall_info["rotation"]

func _replace_wall(grid_pos: Vector2i, scene_path: String, rotation_y: float) -> Node3D:
	"""Replace a wall with a new scene type"""
	var old_wall = wall_positions.get(grid_pos)
	if not old_wall:
		return null
	
	# Load new wall scene
	if not ResourceLoader.exists(scene_path):
		push_error("Wall scene not found: " + scene_path)
		return null
	
	var scene = load(scene_path)
	var new_wall = scene.instantiate()
	
	# Copy position from old wall
	new_wall.position = old_wall.position
	new_wall.rotation.y = rotation_y
	
	# Store scene path for future checks
	new_wall.set_meta("wall_scene_path", scene_path)
	
	# Initialize the new wall
	var def = get_building_definition("wall")
	if new_wall.has_method("initialize"):
		var init_data = def.duplicate()
		init_data["id"] = "wall"
		new_wall.initialize(init_data)
	
	if new_wall.has_method("set_grid_position"):
		new_wall.set_grid_position(grid_pos)
	
	# Add to scene
	if buildings_container:
		buildings_container.add_child(new_wall)
	
	# Emit signal for main_world to connect selection signal
	wall_replaced.emit(new_wall, grid_pos)
	
	# Remove old wall
	old_wall.queue_free()
	
	return new_wall

func _update_all_walls():
	"""Update all wall appearances - called after loading save data"""
	for grid_pos in wall_positions.keys():
		_update_wall_appearance(grid_pos)

# ============================================
# BUILDING UPGRADES
# ============================================

func get_upgrade_info(building_id: String) -> Dictionary:
	"""Get upgrade information for a building type"""
	var def = get_building_definition(building_id)
	var upgrades_to = def.get("upgrades_to", "")
	var upgrade_cost = def.get("upgrade_cost", {})
	
	if upgrades_to == "":
		return {}
	
	var target_def = get_building_definition(upgrades_to)
	return {
		"upgrades_to": upgrades_to,
		"upgrade_cost": upgrade_cost,
		"target_name": target_def.get("name", upgrades_to),
		"target_production": target_def.get("production", null)
	}

func can_upgrade_building(building: Node3D) -> bool:
	"""Check if a building can be upgraded"""
	if not building or not "building_id" in building:
		return false
	
	var upgrade_info = get_upgrade_info(building.building_id)
	if upgrade_info.is_empty():
		return false
	
	return ResourceManager.can_afford(upgrade_info.get("upgrade_cost", {}))

func upgrade_building(building: Node3D) -> Node3D:
	"""Upgrade a building to its next tier. Returns the new building or null on failure."""
	if not building or not "building_id" in building:
		return null
	
	var old_id = building.building_id
	var upgrade_info = get_upgrade_info(old_id)
	
	if upgrade_info.is_empty():
		push_warning("BuildingManager: No upgrade path for " + old_id)
		return null
	
	var upgrade_cost = upgrade_info.get("upgrade_cost", {})
	if not ResourceManager.spend(upgrade_cost):
		push_warning("BuildingManager: Cannot afford upgrade for " + old_id)
		return null
	
	var new_id = upgrade_info.get("upgrades_to", "")
	var new_def = get_building_definition(new_id)
	
	# Get the grid position from the old building
	var grid_pos = building.grid_position
	var world_pos = building.position
	
	# Find all cells this building occupies
	var occupied_cells = []
	for pos in placed_buildings.keys():
		if placed_buildings[pos] == building:
			occupied_cells.append(pos)
	
	# Remove old building from tracking (but don't destroy yet)
	for pos in occupied_cells:
		placed_buildings.erase(pos)
	
	# Stop production on old building
	if building.has_method("_stop_production"):
		building._stop_production()
	
	# Create new building
	var scene_path = new_def.get("scene_path", "")
	var new_building: Node3D
	
	if scene_path != "" and ResourceLoader.exists(scene_path):
		var scene = load(scene_path)
		new_building = scene.instantiate()
	else:
		new_building = _create_placeholder_building(new_def)
	
	# Position new building
	new_building.position = world_pos
	
	# Initialize new building
	if new_building.has_method("initialize"):
		var init_data = new_def.duplicate()
		init_data["id"] = new_id
		new_building.initialize(init_data)
	
	if new_building.has_method("set_grid_position"):
		new_building.set_grid_position(grid_pos)
	
	# Add to scene
	if buildings_container:
		buildings_container.add_child(new_building)
	
	# Track new building placement
	var size = new_def.get("size", [1, 1])
	for x in range(size[0]):
		for y in range(size[1]):
			var occupy_pos = Vector2i(grid_pos.x + x, grid_pos.y + y)
			placed_buildings[occupy_pos] = new_building
	
	# Remove old building
	building.queue_free()
	
	building_upgraded.emit(old_id, new_building, grid_pos)
	
	return new_building

# ============================================
# SAVE/LOAD
# ============================================

func get_save_data() -> Array:
	var data = []
	var saved_buildings = []
	
	for building in get_all_buildings():
		if building not in saved_buildings:
			saved_buildings.append(building)
			if building.has_method("get_save_data"):
				data.append(building.get_save_data())
	
	return data

func load_save_data(data: Array):
	# Clear existing buildings
	for building in get_all_buildings():
		if is_instance_valid(building):
			building.queue_free()
	placed_buildings.clear()
	wall_positions.clear()
	
	# Recreate buildings
	for building_data in data:
		var building_id = building_data.get("building_id", "")
		var pos_data = building_data.get("grid_position", {"x": 0, "y": 0})
		var grid_pos = Vector2i(pos_data["x"], pos_data["y"])
		
		# Place without spending resources
		_load_building(building_id, grid_pos, building_data)
	
	# Update all wall appearances after loading
	_update_all_walls()

func _load_building(building_id: String, grid_pos: Vector2i, save_data: Dictionary):
	var def = get_building_definition(building_id)
	var scene_path = def.get("scene_path", "")
	var building: Node3D
	
	if scene_path != "" and ResourceLoader.exists(scene_path):
		var scene = load(scene_path)
		building = scene.instantiate()
		building.set_meta("wall_scene_path", scene_path)
	else:
		building = _create_placeholder_building(def)
	
	# Position building - center across all cells the building occupies
	var size = def.get("size", [1, 1])
	var world_pos = grid_to_world(grid_pos, size)
	building.position = world_pos
	
	if building.has_method("initialize"):
		var init_data = def.duplicate()
		init_data["id"] = building_id
		building.initialize(init_data)
	
	if building.has_method("set_grid_position"):
		building.set_grid_position(grid_pos)
	
	if building.has_method("load_save_data"):
		building.load_save_data(save_data)
	
	if buildings_container:
		buildings_container.add_child(building)
	
	for x in range(size[0]):
		for y in range(size[1]):
			var occupy_pos = Vector2i(grid_pos.x + x, grid_pos.y + y)
			placed_buildings[occupy_pos] = building
	
	# Track walls for auto-tiling (will be updated after all buildings load)
	if building_id == "wall":
		wall_positions[grid_pos] = building
