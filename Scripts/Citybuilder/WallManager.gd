extends Node

# WallManager - Handles wall placement rules, buildable area, and destruction validation.
# Add to Project > Project Settings > Autoload as "WallManager"

signal buildable_area_changed(new_area: Array)
signal initial_walls_placed()
signal wall_breach_prevented(grid_pos: Vector2i)

const INITIAL_FORTRESS_SIZE: int = 20

# Toggle on to make initial fortress walls permanently indestructible.
# The current default (false) preserves the original behaviour:
# "any wall can be destroyed if removing it doesn't create a breach".
const PROTECT_INITIAL_WALLS: bool = false

# Emit debug chatter to stdout. Set true while developing.
const DEBUG_PRINT: bool = false

var buildable_area: Dictionary = {}    # grid_pos -> true
var initial_walls: Dictionary = {}     # grid_pos -> true (subset of wall_positions)

var _initialized: bool = false

func _ready():
	call_deferred("_deferred_init")

func _deferred_init():
	_initialized = true

func _log(msg: String):
	if DEBUG_PRINT:
		print("[WallManager] ", msg)

# ============================================
# INITIAL WALL PLACEMENT
# ============================================

func spawn_initial_walls():
	if not _initialized:
		await get_tree().process_frame

	var half_size := INITIAL_FORTRESS_SIZE / 2
	var center := Vector2i(0, 0)

	var min_x := center.x - half_size
	var max_x := center.x + half_size - 1
	var min_z := center.y - half_size
	var max_z := center.y + half_size - 1

	var positions_to_place: Array = []

	for x in range(min_x, max_x + 1):
		positions_to_place.append(Vector2i(x, min_z))
		positions_to_place.append(Vector2i(x, max_z))

	for z in range(min_z + 1, max_z):
		positions_to_place.append(Vector2i(min_x, z))
		positions_to_place.append(Vector2i(max_x, z))

	for grid_pos in positions_to_place:
		_place_initial_wall(grid_pos)

	BuildingManager._update_all_walls()
	_recalculate_buildable_area()
	initial_walls_placed.emit()

func _place_initial_wall(grid_pos: Vector2i):
	var def := BuildingManager.get_building_definition("wall")
	var scene_path: String = def.get("scene_path", "")
	if scene_path == "" or not ResourceLoader.exists(scene_path):
		return

	var scene := load(scene_path)
	var building: Node3D = scene.instantiate()
	building.set_meta("wall_scene_path", scene_path)
	building.set_meta("is_initial_wall", true)

	var size: Array = def.get("size", [1, 1])
	building.position = BuildingManager.grid_to_world(grid_pos, size)

	if building.has_method("initialize"):
		var init_data: Dictionary = def.duplicate()
		init_data["id"] = "wall"
		building.initialize(init_data)
	if building.has_method("set_grid_position"):
		building.set_grid_position(grid_pos)

	if BuildingManager.buildings_container:
		BuildingManager.buildings_container.add_child(building)

	BuildingManager.placed_buildings[grid_pos] = building
	BuildingManager.wall_positions[grid_pos] = building
	initial_walls[grid_pos] = true

# ============================================
# BUILDABLE AREA MANAGEMENT
# ============================================

func _recalculate_buildable_area():
	var old_size := buildable_area.size()
	var old_hash := _dict_keys_hash(buildable_area)

	buildable_area.clear()
	for pos in _find_all_enclosed_areas():
		buildable_area[pos] = true

	var new_size := buildable_area.size()
	var new_hash := _dict_keys_hash(buildable_area)

	if new_size != old_size or new_hash != old_hash:
		_log("Buildable area changed: %d -> %d tiles" % [old_size, new_size])
		buildable_area_changed.emit(buildable_area.keys())

func _dict_keys_hash(d: Dictionary) -> int:
	var h := 0
	for k in d:
		h ^= (k.x * 73856093) ^ (k.y * 19349663)
	return h

func _find_all_enclosed_areas() -> Array:
	if BuildingManager.wall_positions.is_empty():
		return []

	var min_bounds := Vector2i(0x7FFFFFFF, 0x7FFFFFFF)
	var max_bounds := Vector2i(-0x7FFFFFFF, -0x7FFFFFFF)

	for wall_pos in BuildingManager.wall_positions:
		min_bounds.x = min(min_bounds.x, wall_pos.x)
		min_bounds.y = min(min_bounds.y, wall_pos.y)
		max_bounds.x = max(max_bounds.x, wall_pos.x)
		max_bounds.y = max(max_bounds.y, wall_pos.y)

	min_bounds -= Vector2i(2, 2)
	max_bounds += Vector2i(2, 2)

	var outside_start := min_bounds
	var outside_positions := _flood_fill_outside_bounded(outside_start, min_bounds, max_bounds)

	var interior: Array = []
	for x in range(min_bounds.x, max_bounds.x + 1):
		for y in range(min_bounds.y, max_bounds.y + 1):
			var pos := Vector2i(x, y)
			if not outside_positions.has(pos) and not BuildingManager.wall_positions.has(pos):
				interior.append(pos)

	return interior

func _flood_fill_outside_bounded(start_pos: Vector2i, min_bounds: Vector2i, max_bounds: Vector2i) -> Dictionary:
	var outside := {}
	var queue: Array = [start_pos]

	var max_tiles := 100000
	var tiles_processed := 0

	while not queue.is_empty() and tiles_processed < max_tiles:
		var current: Vector2i = queue.pop_back()
		tiles_processed += 1

		if outside.has(current):
			continue
		if current.x < min_bounds.x or current.x > max_bounds.x:
			continue
		if current.y < min_bounds.y or current.y > max_bounds.y:
			continue
		if BuildingManager.wall_positions.has(current):
			continue

		outside[current] = true

		queue.append(current + Vector2i(1, 0))
		queue.append(current + Vector2i(-1, 0))
		queue.append(current + Vector2i(0, 1))
		queue.append(current + Vector2i(0, -1))

	return outside

func expand_buildable_area():
	_recalculate_buildable_area()

# ============================================
# PLACEMENT VALIDATION
# ============================================

func can_place_building(grid_pos: Vector2i, building_id: String) -> bool:
	var def := BuildingManager.get_building_definition(building_id)
	var size: Array = def.get("size", [1, 1])

	if building_id == "wall":
		return can_place_wall(grid_pos)
	return can_place_non_wall(grid_pos, size)

func can_place_non_wall(grid_pos: Vector2i, size: Array = [1, 1]) -> bool:
	for x in size[0]:
		for y in size[1]:
			var check_pos := Vector2i(grid_pos.x + x, grid_pos.y + y)
			if not buildable_area.has(check_pos):
				return false
			if BuildingManager.placed_buildings.has(check_pos):
				return false
	return true

func can_place_wall(grid_pos: Vector2i) -> bool:
	if BuildingManager.placed_buildings.has(grid_pos):
		return false
	if buildable_area.has(grid_pos):
		return true
	return _is_touching_wall(grid_pos)

func _is_touching_wall(grid_pos: Vector2i) -> bool:
	return (
		BuildingManager.wall_positions.has(grid_pos + Vector2i(1, 0)) or
		BuildingManager.wall_positions.has(grid_pos + Vector2i(-1, 0)) or
		BuildingManager.wall_positions.has(grid_pos + Vector2i(0, 1)) or
		BuildingManager.wall_positions.has(grid_pos + Vector2i(0, -1))
	)

# ============================================
# WALL DESTRUCTION VALIDATION
# ============================================

func can_destroy_wall(grid_pos: Vector2i) -> bool:
	if PROTECT_INITIAL_WALLS and initial_walls.has(grid_pos):
		_log("Refusing: initial fortress wall")
		return false
	if _would_create_breach(grid_pos):
		_log("Refusing: would create breach")
		return false
	return true

func _would_create_breach(grid_pos: Vector2i) -> bool:
	var neighbors := [
		grid_pos + Vector2i(1, 0),
		grid_pos + Vector2i(-1, 0),
		grid_pos + Vector2i(0, 1),
		grid_pos + Vector2i(0, -1)
	]

	var inside_neighbors: Array = []
	var outside_neighbors: Array = []

	for neighbor in neighbors:
		if BuildingManager.wall_positions.has(neighbor):
			continue
		if buildable_area.has(neighbor):
			inside_neighbors.append(neighbor)
		else:
			outside_neighbors.append(neighbor)

	if inside_neighbors.size() > 0 and outside_neighbors.size() > 0:
		return true
	if outside_neighbors.is_empty():
		return false

	# Temporarily remove for testing.
	var temp_wall = BuildingManager.wall_positions.get(grid_pos)
	BuildingManager.wall_positions.erase(grid_pos)

	var can_reach := _can_outside_reach_inside_through_gap(grid_pos)

	if temp_wall:
		BuildingManager.wall_positions[grid_pos] = temp_wall

	return can_reach

func _can_outside_reach_inside_through_gap(gap_pos: Vector2i) -> bool:
	var visited := {}
	var queue: Array = [gap_pos]

	var min_bounds := Vector2i(-100, -100)
	var max_bounds := Vector2i(100, 100)

	for wall_pos in BuildingManager.wall_positions:
		min_bounds.x = min(min_bounds.x, wall_pos.x - 5)
		min_bounds.y = min(min_bounds.y, wall_pos.y - 5)
		max_bounds.x = max(max_bounds.x, wall_pos.x + 5)
		max_bounds.y = max(max_bounds.y, wall_pos.y + 5)

	var found_inside := false
	var found_outside := false
	var max_tiles := 20000
	var tiles_processed := 0

	while not queue.is_empty() and tiles_processed < max_tiles:
		var current: Vector2i = queue.pop_back()
		tiles_processed += 1

		if visited.has(current):
			continue
		visited[current] = true

		if current.x < min_bounds.x or current.x > max_bounds.x:
			found_outside = true
			continue
		if current.y < min_bounds.y or current.y > max_bounds.y:
			found_outside = true
			continue
		if BuildingManager.wall_positions.has(current):
			continue

		if buildable_area.has(current):
			found_inside = true
		else:
			found_outside = true

		if found_inside and found_outside:
			return true

		queue.append(current + Vector2i(1, 0))
		queue.append(current + Vector2i(-1, 0))
		queue.append(current + Vector2i(0, 1))
		queue.append(current + Vector2i(0, -1))

	return found_inside and found_outside

# ============================================
# WALL ENCLOSURE DETECTION
# ============================================

func check_new_enclosure(new_wall_pos: Vector2i):
	# Placing a wall inside the current buildable area cannot expand the
	# enclosed region (it can only remove that single tile). Skip the
	# expensive flood fill — the next perimeter change will pick it up.
	if buildable_area.has(new_wall_pos):
		return
	_recalculate_buildable_area()

# ============================================
# UTILITY FUNCTIONS
# ============================================

func is_position_buildable(grid_pos: Vector2i) -> bool:
	return buildable_area.has(grid_pos)

func is_initial_wall(grid_pos: Vector2i) -> bool:
	return initial_walls.has(grid_pos)

func get_buildable_area() -> Array:
	return buildable_area.keys()

# ============================================
# SAVE/LOAD
# ============================================

func get_save_data() -> Dictionary:
	var initial_wall_positions: Array = []
	for pos in initial_walls:
		initial_wall_positions.append({"x": pos.x, "y": pos.y})

	return {
		"initial_walls": initial_wall_positions,
		"fortress_spawned": initial_walls.size() > 0
	}

func load_save_data(data: Dictionary):
	initial_walls.clear()
	if data.has("initial_walls"):
		for pos_data in data["initial_walls"]:
			var pos := Vector2i(pos_data["x"], pos_data["y"])
			initial_walls[pos] = true
	call_deferred("_recalculate_buildable_area")

func has_initial_fortress() -> bool:
	return not initial_walls.is_empty()
