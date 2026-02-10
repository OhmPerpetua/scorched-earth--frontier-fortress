extends Node

# WallManager - Handles wall placement rules, buildable area, and wall destruction validation
# Add to Project > Project Settings > Autoload as "WallManager"

signal buildable_area_changed(new_area: Array)
signal initial_walls_placed()
signal wall_breach_prevented(grid_pos: Vector2i)

# Initial fortress size (walls form a perimeter around center)
const INITIAL_FORTRESS_SIZE: int = 20

# Buildable area tracking - set of Vector2i positions where non-wall buildings can be placed
var buildable_area: Dictionary = {}  # grid_pos -> true

# Initial wall positions that can never be destroyed
var initial_walls: Dictionary = {}  # grid_pos -> true

# Reference to get wall positions from BuildingManager
var _initialized: bool = false

func _ready():
	# Wait a frame to ensure BuildingManager is ready
	call_deferred("_deferred_init")

func _deferred_init():
	_initialized = true

# ============================================
# INITIAL WALL PLACEMENT
# ============================================

func spawn_initial_walls():
	"""Spawns the initial 20x20 wall perimeter around the center of the map"""
	if not _initialized:
		await get_tree().process_frame
	
	var half_size = INITIAL_FORTRESS_SIZE / 2
	var center = Vector2i(0, 0)  # Center of map
	
	# Calculate corner positions
	var min_x = center.x - half_size
	var max_x = center.x + half_size - 1
	var min_z = center.y - half_size
	var max_z = center.y + half_size - 1
	
	var wall_positions_to_place = []
	
	# North wall (top edge)
	for x in range(min_x, max_x + 1):
		wall_positions_to_place.append(Vector2i(x, min_z))
	
	# South wall (bottom edge)
	for x in range(min_x, max_x + 1):
		wall_positions_to_place.append(Vector2i(x, max_z))
	
	# West wall (left edge, excluding corners already added)
	for z in range(min_z + 1, max_z):
		wall_positions_to_place.append(Vector2i(min_x, z))
	
	# East wall (right edge, excluding corners already added)
	for z in range(min_z + 1, max_z):
		wall_positions_to_place.append(Vector2i(max_x, z))
	
	# Place all walls
	for grid_pos in wall_positions_to_place:
		_place_initial_wall(grid_pos)
	
	# Mark all initial walls as indestructible
	for grid_pos in wall_positions_to_place:
		initial_walls[grid_pos] = true
	
	# Update wall appearances (auto-tiling) after all walls are placed
	BuildingManager._update_all_walls()
	
	# Calculate initial buildable area (everything inside the walls)
	_recalculate_buildable_area()
	
	initial_walls_placed.emit()

func _place_initial_wall(grid_pos: Vector2i):
	"""Place a single wall without cost checking"""
	var def = BuildingManager.get_building_definition("wall")
	var scene_path = def.get("scene_path", "")
	var building: Node3D
	
	if scene_path != "" and ResourceLoader.exists(scene_path):
		var scene = load(scene_path)
		building = scene.instantiate()
		building.set_meta("wall_scene_path", scene_path)
		building.set_meta("is_initial_wall", true)
	else:
		return
	
	# Position building
	var size = def.get("size", [1, 1])
	var world_pos = BuildingManager.grid_to_world(grid_pos, size)
	building.position = world_pos
	
	if building.has_method("initialize"):
		var init_data = def.duplicate()
		init_data["id"] = "wall"
		building.initialize(init_data)
	
	if building.has_method("set_grid_position"):
		building.set_grid_position(grid_pos)
	
	if BuildingManager.buildings_container:
		BuildingManager.buildings_container.add_child(building)
	
	# Track in BuildingManager
	BuildingManager.placed_buildings[grid_pos] = building
	BuildingManager.wall_positions[grid_pos] = building

# ============================================
# BUILDABLE AREA MANAGEMENT
# ============================================

func _recalculate_buildable_area():
	"""Recalculate the entire buildable area using flood fill from inside the walls"""
	buildable_area.clear()
	
	# Find a starting point inside the walls
	var start_pos = _find_interior_start_point()
	if start_pos == Vector2i(-99999, -99999):
		return
	
	# Flood fill from the interior
	var filled_area = _flood_fill_interior(start_pos)
	
	for pos in filled_area:
		buildable_area[pos] = true
	
	buildable_area_changed.emit(buildable_area.keys())

func _find_interior_start_point() -> Vector2i:
	"""Find a starting point that's definitely inside the walls"""
	# Start from center and find first non-wall position
	var center = Vector2i(0, 0)
	
	# If center is a wall, search outward
	if BuildingManager.wall_positions.has(center):
		# Search in expanding rings
		for radius in range(1, INITIAL_FORTRESS_SIZE):
			for x in range(-radius, radius + 1):
				for z in range(-radius, radius + 1):
					var check_pos = center + Vector2i(x, z)
					if not BuildingManager.wall_positions.has(check_pos):
						# Verify this is inside by checking if we're surrounded by walls
						if _is_inside_walls(check_pos):
							return check_pos
		return Vector2i(-99999, -99999)
	
	return center

func _is_inside_walls(pos: Vector2i) -> bool:
	"""Quick check if a position is inside walls (ray cast in 4 directions)"""
	# A point is inside if it hits walls in all 4 cardinal directions
	var directions = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	
	for dir in directions:
		var found_wall = false
		var check_pos = pos
		# Search up to 100 cells in each direction
		for _i in range(100):
			check_pos = check_pos + dir
			if BuildingManager.wall_positions.has(check_pos):
				found_wall = true
				break
		if not found_wall:
			return false
	
	return true

func _flood_fill_interior(start_pos: Vector2i) -> Array:
	"""Flood fill from start position, stopping at walls. Returns all interior positions."""
	var filled = []
	var visited = {}
	var queue = [start_pos]
	
	# Limit to prevent infinite loops
	var max_tiles = 10000
	var tiles_processed = 0
	
	while queue.size() > 0 and tiles_processed < max_tiles:
		var current = queue.pop_front()
		tiles_processed += 1
		
		# Skip if already visited
		if visited.has(current):
			continue
		visited[current] = true
		
		# Skip if this is a wall
		if BuildingManager.wall_positions.has(current):
			continue
		
		# This is a valid interior position
		filled.append(current)
		
		# Add neighbors to queue
		var neighbors = [
			current + Vector2i(1, 0),
			current + Vector2i(-1, 0),
			current + Vector2i(0, 1),
			current + Vector2i(0, -1)
		]
		
		for neighbor in neighbors:
			if not visited.has(neighbor):
				queue.append(neighbor)
	
	return filled

func expand_buildable_area():
	"""Called when new walls might have enclosed additional area"""
	_recalculate_buildable_area()

# ============================================
# PLACEMENT VALIDATION
# ============================================

func can_place_building(grid_pos: Vector2i, building_id: String) -> bool:
	"""Check if a building can be placed at the given position"""
	var def = BuildingManager.get_building_definition(building_id)
	var size = def.get("size", [1, 1])
	
	if building_id == "wall":
		return can_place_wall(grid_pos)
	else:
		return can_place_non_wall(grid_pos, size)

func can_place_non_wall(grid_pos: Vector2i, size: Array = [1, 1]) -> bool:
	"""Non-wall buildings can only be placed inside the buildable area"""
	for x in range(size[0]):
		for y in range(size[1]):
			var check_pos = Vector2i(grid_pos.x + x, grid_pos.y + y)
			if not buildable_area.has(check_pos):
				return false
			# Also check if occupied
			if BuildingManager.placed_buildings.has(check_pos):
				return false
	return true

func can_place_wall(grid_pos: Vector2i) -> bool:
	"""
	Walls can be placed:
	1. Inside the buildable area (like any other building)
	2. Outside the buildable area IF touching an existing wall
	"""
	# Check if already occupied
	if BuildingManager.placed_buildings.has(grid_pos):
		return false
	
	# Inside buildable area - always allowed
	if buildable_area.has(grid_pos):
		return true
	
	# Outside buildable area - must touch existing wall
	return _is_touching_wall(grid_pos)

func _is_touching_wall(grid_pos: Vector2i) -> bool:
	"""Check if position is adjacent to an existing wall"""
	var neighbors = [
		grid_pos + Vector2i(1, 0),
		grid_pos + Vector2i(-1, 0),
		grid_pos + Vector2i(0, 1),
		grid_pos + Vector2i(0, -1)
	]
	
	for neighbor in neighbors:
		if BuildingManager.wall_positions.has(neighbor):
			return true
	
	return false

# ============================================
# WALL DESTRUCTION VALIDATION
# ============================================

func can_destroy_wall(grid_pos: Vector2i) -> bool:
	"""
	Check if a wall can be destroyed:
	1. Initial fortress walls can NEVER be destroyed
	2. Walls inside buildable area CAN be destroyed unless it creates a breach
	3. Walls on the perimeter (edge of buildable area) cannot be destroyed
	"""
	# Initial walls are indestructible
	if initial_walls.has(grid_pos):
		return false
	
	# Check if this wall is a perimeter wall (has exterior on one side)
	if _is_perimeter_wall(grid_pos):
		return false
	
	# Check if removing this wall would create a breach
	if _would_create_breach(grid_pos):
		return false
	
	return true

func _is_perimeter_wall(grid_pos: Vector2i) -> bool:
	"""Check if a wall is on the perimeter (one side is outside buildable area)"""
	var neighbors = [
		grid_pos + Vector2i(1, 0),
		grid_pos + Vector2i(-1, 0),
		grid_pos + Vector2i(0, 1),
		grid_pos + Vector2i(0, -1)
	]
	
	for neighbor in neighbors:
		# If any neighbor is outside buildable area and not a wall, this is perimeter
		if not buildable_area.has(neighbor) and not BuildingManager.wall_positions.has(neighbor):
			return true
	
	return false

func _would_create_breach(grid_pos: Vector2i) -> bool:
	"""
	Check if removing a wall would create a breach (hole in the perimeter).
	This does a flood fill from outside to see if it can reach inside.
	"""
	# Temporarily remove the wall for testing
	var temp_wall = BuildingManager.wall_positions.get(grid_pos)
	BuildingManager.wall_positions.erase(grid_pos)
	
	# Find a point definitely outside the walls
	var outside_start = _find_outside_point()
	
	# Do flood fill and check if it can reach the buildable area
	var can_reach_inside = _flood_fill_reaches_inside(outside_start, grid_pos)
	
	# Restore the wall
	if temp_wall:
		BuildingManager.wall_positions[grid_pos] = temp_wall
	
	return can_reach_inside

func _find_outside_point() -> Vector2i:
	"""Find a point that's definitely outside all walls"""
	# Go far enough from center to be outside any possible wall configuration
	var far_distance = INITIAL_FORTRESS_SIZE + 50
	return Vector2i(far_distance, far_distance)

func _flood_fill_reaches_inside(start_pos: Vector2i, removed_wall_pos: Vector2i) -> bool:
	"""Flood fill from outside to check if we can reach inside buildable area through the gap"""
	var visited = {}
	var queue = [start_pos]
	var max_tiles = 15000
	var tiles_processed = 0
	
	while queue.size() > 0 and tiles_processed < max_tiles:
		var current = queue.pop_front()
		tiles_processed += 1
		
		if visited.has(current):
			continue
		visited[current] = true
		
		# If we can reach a position in the buildable area, there's a breach
		# But only if it's not the removed wall position itself
		if buildable_area.has(current) and current != removed_wall_pos:
			return true
		
		# Stop at walls (except the removed one)
		if BuildingManager.wall_positions.has(current):
			continue
		
		# Add neighbors
		var neighbors = [
			current + Vector2i(1, 0),
			current + Vector2i(-1, 0),
			current + Vector2i(0, 1),
			current + Vector2i(0, -1)
		]
		
		for neighbor in neighbors:
			if not visited.has(neighbor):
				queue.append(neighbor)
	
	return false

# ============================================
# WALL ENCLOSURE DETECTION
# ============================================

func check_new_enclosure(new_wall_pos: Vector2i):
	"""
	Called after a new wall is placed to check if it creates a new enclosed area.
	If so, expand the buildable area.
	"""
	# Simply recalculate the entire buildable area
	# This is efficient enough for typical fortress sizes
	var old_area_size = buildable_area.size()
	_recalculate_buildable_area()
	var new_area_size = buildable_area.size()
	
	if new_area_size > old_area_size:
		print("Buildable area expanded from ", old_area_size, " to ", new_area_size, " tiles")

# ============================================
# UTILITY FUNCTIONS
# ============================================

func is_position_buildable(grid_pos: Vector2i) -> bool:
	"""Check if a position is in the buildable area"""
	return buildable_area.has(grid_pos)

func is_initial_wall(grid_pos: Vector2i) -> bool:
	"""Check if a wall is an initial fortress wall"""
	return initial_walls.has(grid_pos)

func get_buildable_area() -> Array:
	"""Get all positions in the buildable area"""
	return buildable_area.keys()

# ============================================
# SAVE/LOAD
# ============================================

func get_save_data() -> Dictionary:
	"""Get wall system state for saving"""
	var initial_wall_positions = []
	for pos in initial_walls.keys():
		initial_wall_positions.append({"x": pos.x, "y": pos.y})
	
	return {
		"initial_walls": initial_wall_positions,
		"fortress_spawned": initial_walls.size() > 0
	}

func load_save_data(data: Dictionary):
	"""Load wall system state"""
	initial_walls.clear()
	
	if data.has("initial_walls"):
		for pos_data in data["initial_walls"]:
			var pos = Vector2i(pos_data["x"], pos_data["y"])
			initial_walls[pos] = true
	
	# Recalculate buildable area after loading
	call_deferred("_recalculate_buildable_area")

func has_initial_fortress() -> bool:
	"""Check if initial fortress has been spawned"""
	return initial_walls.size() > 0
