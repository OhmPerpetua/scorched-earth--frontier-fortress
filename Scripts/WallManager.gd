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
	
	# Find ALL enclosed areas by checking all empty spaces adjacent to walls
	var all_interior_positions = _find_all_enclosed_areas()
	
	for pos in all_interior_positions:
		buildable_area[pos] = true
	
	print("Buildable area recalculated: ", buildable_area.size(), " tiles")
	buildable_area_changed.emit(buildable_area.keys())

func _find_all_enclosed_areas() -> Array:
	"""Find all positions that are enclosed by walls (can't reach the 'outside')"""
	# Strategy: Do a flood fill from a point definitely OUTSIDE
	# Anything that flood fill CAN'T reach (and isn't a wall) is interior
	
	var outside_start = _find_outside_point()
	var outside_positions = _flood_fill_outside(outside_start)
	
	# Now find all positions that are NOT outside and NOT walls
	# We need to determine the bounds of our search area
	var min_bounds = Vector2i(-100, -100)
	var max_bounds = Vector2i(100, 100)
	
	# Expand bounds based on wall positions
	for wall_pos in BuildingManager.wall_positions.keys():
		min_bounds.x = min(min_bounds.x, wall_pos.x - 10)
		min_bounds.y = min(min_bounds.y, wall_pos.y - 10)
		max_bounds.x = max(max_bounds.x, wall_pos.x + 10)
		max_bounds.y = max(max_bounds.y, wall_pos.y + 10)
	
	var interior = []
	for x in range(min_bounds.x, max_bounds.x + 1):
		for y in range(min_bounds.y, max_bounds.y + 1):
			var pos = Vector2i(x, y)
			# If not outside and not a wall, it's interior
			if not outside_positions.has(pos) and not BuildingManager.wall_positions.has(pos):
				interior.append(pos)
	
	return interior

func _flood_fill_outside(start_pos: Vector2i) -> Dictionary:
	"""Flood fill from outside, stopping at walls. Returns all positions reachable from outside."""
	var outside = {}
	var queue = [start_pos]
	
	# Determine bounds for the fill
	var min_bounds = Vector2i(-100, -100)
	var max_bounds = Vector2i(100, 100)
	
	for wall_pos in BuildingManager.wall_positions.keys():
		min_bounds.x = min(min_bounds.x, wall_pos.x - 10)
		min_bounds.y = min(min_bounds.y, wall_pos.y - 10)
		max_bounds.x = max(max_bounds.x, wall_pos.x + 10)
		max_bounds.y = max(max_bounds.y, wall_pos.y + 10)
	
	var max_tiles = 50000
	var tiles_processed = 0
	
	while queue.size() > 0 and tiles_processed < max_tiles:
		var current = queue.pop_front()
		tiles_processed += 1
		
		# Skip if already visited
		if outside.has(current):
			continue
		
		# Skip if out of bounds
		if current.x < min_bounds.x - 5 or current.x > max_bounds.x + 5:
			continue
		if current.y < min_bounds.y - 5 or current.y > max_bounds.y + 5:
			continue
		
		# Skip if this is a wall
		if BuildingManager.wall_positions.has(current):
			continue
		
		# Mark as outside
		outside[current] = true
		
		# Add neighbors
		var neighbors = [
			current + Vector2i(1, 0),
			current + Vector2i(-1, 0),
			current + Vector2i(0, 1),
			current + Vector2i(0, -1)
		]
		
		for neighbor in neighbors:
			if not outside.has(neighbor):
				queue.append(neighbor)
	
	return outside

func _find_outside_point() -> Vector2i:
	"""Find a point that's definitely outside all walls"""
	# Go far enough from center to be outside any possible wall configuration
	var far_distance = INITIAL_FORTRESS_SIZE + 50
	return Vector2i(far_distance, far_distance)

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
	Any wall CAN be destroyed IF removing it doesn't create a breach
	"""
	# Check if removing this wall would create a breach (outside can reach inside)
	if _would_create_breach(grid_pos):
		print("Cannot destroy: would create breach")
		return false
	
	print("Wall can be destroyed at ", grid_pos)
	return true

func _would_create_breach(grid_pos: Vector2i) -> bool:
	"""
	Check if removing a wall would create a breach (hole in the perimeter).
	A breach exists if, after removing the wall, there's a path from any 
	neighbor outside the buildable area to any neighbor inside the buildable area.
	"""
	# Get neighbors of the wall we're removing
	var neighbors = [
		grid_pos + Vector2i(1, 0),
		grid_pos + Vector2i(-1, 0),
		grid_pos + Vector2i(0, 1),
		grid_pos + Vector2i(0, -1)
	]
	
	# Find neighbors that are inside (buildable area) and outside (not buildable, not wall)
	var inside_neighbors = []
	var outside_neighbors = []
	
	for neighbor in neighbors:
		if BuildingManager.wall_positions.has(neighbor):
			continue  # Skip other walls
		if buildable_area.has(neighbor):
			inside_neighbors.append(neighbor)
		else:
			outside_neighbors.append(neighbor)
	
	# If there are both inside and outside neighbors, removing this wall creates a direct breach
	if inside_neighbors.size() > 0 and outside_neighbors.size() > 0:
		print("Direct breach: wall has neighbors both inside and outside")
		return true
	
	# If all non-wall neighbors are inside, it's an interior wall - safe to remove
	if outside_neighbors.size() == 0:
		print("Interior wall: safe to remove")
		return false
	
	# If all non-wall neighbors are outside, check if this would disconnect the wall perimeter
	# and allow outside to flow around to inside
	# Temporarily remove the wall for testing
	var temp_wall = BuildingManager.wall_positions.get(grid_pos)
	BuildingManager.wall_positions.erase(grid_pos)
	
	# Check if outside can now reach buildable area via flood fill
	var can_reach = _can_outside_reach_inside_through_gap(grid_pos)
	
	# Restore the wall
	if temp_wall:
		BuildingManager.wall_positions[grid_pos] = temp_wall
	
	return can_reach

func _can_outside_reach_inside_through_gap(gap_pos: Vector2i) -> bool:
	"""Check if removing this wall allows outside to reach inside through the gap"""
	# Start flood fill from the gap position itself
	var visited = {}
	var queue = [gap_pos]
	
	# Determine bounds
	var min_bounds = Vector2i(-100, -100)
	var max_bounds = Vector2i(100, 100)
	
	for wall_pos in BuildingManager.wall_positions.keys():
		min_bounds.x = min(min_bounds.x, wall_pos.x - 5)
		min_bounds.y = min(min_bounds.y, wall_pos.y - 5)
		max_bounds.x = max(max_bounds.x, wall_pos.x + 5)
		max_bounds.y = max(max_bounds.y, wall_pos.y + 5)
	
	var found_inside = false
	var found_outside = false
	var max_tiles = 20000
	var tiles_processed = 0
	
	while queue.size() > 0 and tiles_processed < max_tiles:
		var current = queue.pop_front()
		tiles_processed += 1
		
		if visited.has(current):
			continue
		visited[current] = true
		
		# Check bounds
		if current.x < min_bounds.x or current.x > max_bounds.x:
			found_outside = true
			continue
		if current.y < min_bounds.y or current.y > max_bounds.y:
			found_outside = true
			continue
		
		# Stop at walls
		if BuildingManager.wall_positions.has(current):
			continue
		
		# Check if this position is in buildable area
		if buildable_area.has(current):
			found_inside = true
		else:
			found_outside = true
		
		# If we've found both, there's a breach
		if found_inside and found_outside:
			print("Breach detected: gap connects inside to outside")
			return true
		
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
	
	return found_inside and found_outside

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
