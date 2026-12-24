extends Node

# BuildingManager - Handles building placement, data, and management
# Add to Project > Project Settings > Autoload as "BuildingManager"

signal building_placed(building: Node3D, grid_pos: Vector2i)
signal building_removed(building_id: String, grid_pos: Vector2i)
signal building_upgraded(old_building_id: String, new_building: Node3D, grid_pos: Vector2i)
signal wall_replaced(new_wall: Node3D, grid_pos: Vector2i)
signal merge_started(source: Node3D, candidates: Array)
signal merge_cancelled()
signal building_merged(new_building: Node3D, grid_pos: Vector2i)
signal placement_cancelled()
signal placement_started(building_id: String)

const BUILDINGS_DATA_PATH := "res://Data/buildings_data.json"

const WALL_CORNER_SCENE := "res://Scenes/city builder/Buildings/WallCorner.tscn"
const WALL_STRAIGHT_SCENE := "res://Scenes/city builder/Buildings/Wall.tscn"

# Building definitions loaded from JSON
var building_definitions: Dictionary = {}
var upgrade_definitions: Dictionary = {}
var categories: Dictionary = {}

# Placed buildings tracking: grid_pos -> Building node
var placed_buildings: Dictionary = {}

# Wall tracking for auto-tiling: grid_pos -> wall node (subset of placed_buildings)
var wall_positions: Dictionary = {}

# Placement mode
var is_placing: bool = false
var current_placement_id: String = ""
var placement_preview: Node3D = null
## Grid cell (origin) where the ghost stands.
var preview_grid_pos: Vector2i = Vector2i.ZERO
## True while the player is dragging the ghost.
var preview_dragged: bool = false
## The placed building being moved, or null when a new one is being placed.
var moving_building: Node3D = null

## A move ended, either confirmed or cancelled.
signal move_finished()
var valid_placement: bool = false

# Merge mode (player picked "Upgrade" on a mergeable building and now chooses a partner)
var is_merging: bool = false
var merge_source: Node3D = null
var merge_candidates: Array = []

# Grid settings (should match GridMap)
var grid_cell_size: Vector3 = Vector3(10, 10, 10)

# Grid overlay
var grid_overlay: MeshInstance3D = null
var grid_overlay_radius: float = 50.0
var grid_overlay_color: Color = Color(1.0, 1.0, 1.0, 0.4)
var grid_occupied_color: Color = Color(1.0, 0.3, 0.3, 0.5)
var grid_unbuildable_color: Color = Color(0.5, 0.3, 0.1, 0.3)
var grid_wall_expansion_color: Color = Color(0.3, 0.6, 1.0, 0.4)
var _last_grid_center: Vector2i = Vector2i(-9999, -9999)

# References (set by main_world)
var grid_map: GridMap = null
var buildings_container: Node3D = null
var camera: Camera3D = null

# Preview material cache (avoids per-frame allocations)
var _preview_valid_mat: StandardMaterial3D = null
var _preview_invalid_mat: StandardMaterial3D = null
var _last_preview_grid_pos: Vector2i = Vector2i(-999999, -999999)

# ============================================
# LIFECYCLE
# ============================================

func _ready():
	_load_building_definitions()
	_init_preview_materials()

func _init_preview_materials():
	_preview_valid_mat = StandardMaterial3D.new()
	_preview_valid_mat.albedo_color = Color(0, 1, 0, 0.5)
	_preview_valid_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_preview_valid_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_preview_invalid_mat = StandardMaterial3D.new()
	_preview_invalid_mat.albedo_color = Color(1, 0, 0, 0.5)
	_preview_invalid_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_preview_invalid_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

# ============================================
# DATA LOADING
# ============================================

func _load_building_definitions():
	if not FileAccess.file_exists(BUILDINGS_DATA_PATH):
		push_warning("BuildingManager: No buildings_data.json found")
		return

	var file := FileAccess.open(BUILDINGS_DATA_PATH, FileAccess.READ)
	if not file:
		push_error("BuildingManager: Failed to open buildings_data.json")
		return

	var json_text := file.get_as_text()
	file.close()

	var json := JSON.new()
	var error := json.parse(json_text)
	if error == OK:
		_parse_definitions(json.get_data())
	else:
		push_error("BuildingManager: Failed to parse buildings_data.json")

func _parse_definitions(data: Dictionary):
	if data.has("categories"):
		categories = data["categories"]
	if data.has("buildings"):
		building_definitions = data["buildings"]
	if data.has("upgrades"):
		upgrade_definitions = data["upgrades"]
	# A building either merges ("merge_into") or has a paid upgrade ("upgrades_to").
	for defs in [building_definitions, upgrade_definitions]:
		for id in defs:
			if defs[id].has("merge_into") and defs[id].has("upgrades_to"):
				push_warning("BuildingManager: '%s' has both merge_into and upgrades_to - merging wins" % id)

# ============================================
# BUILDING INFO ACCESS
# ============================================

func get_building_definition(building_id: String) -> Dictionary:
	if building_definitions.has(building_id):
		return building_definitions[building_id]
	if upgrade_definitions.has(building_id):
		return upgrade_definitions[building_id]
	return {}

func is_upgrade_only(building_id: String) -> bool:
	return upgrade_definitions.has(building_id)

func get_building_cost(building_id: String) -> Dictionary:
	var def := get_building_definition(building_id)
	return def.get("cost", {})

func get_all_building_ids() -> Array:
	return building_definitions.keys()

## How many placed buildings currently have this id.
func get_building_count(building_id: String) -> int:
	var count := 0
	for building in get_all_buildings():
		if "building_id" in building and building.building_id == building_id:
			count += 1
	return count

## False when the building has a "max_count" in its data and the limit is reached.
func can_build_more(building_id: String) -> bool:
	var max_count: int = int(get_building_definition(building_id).get("max_count", -1))
	if max_count < 0:
		return true
	return get_building_count(building_id) < max_count

func get_buildings_by_category(category_id: String) -> Array:
	var result := []
	for id in building_definitions:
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

	if not ResearchManager.is_unlocked(building_id):
		push_warning("BuildingManager: %s has not been researched" % building_id)
		return

	if not can_build_more(building_id):
		push_warning("BuildingManager: Limit reached for " + building_id)
		return

	var cost := get_building_cost(building_id)
	if not ResourceManager.can_afford(cost):
		push_warning("Cannot afford " + building_id)
		return

	# Already placing something else (player picked another building without
	# cancelling): remove the old ghost + grid overlay before making new ones.
	if is_placing:
		_cleanup_placement()

	is_placing = true
	current_placement_id = building_id
	_last_preview_grid_pos = Vector2i(-999999, -999999)
	placement_started.emit(building_id)

	_create_placement_preview(building_id)
	_create_grid_overlay()

	# The ghost appears in the middle of the screen; the player drags it from there.
	preview_dragged = false
	if camera:
		move_preview(camera.get_viewport().get_visible_rect().size * 0.5)

func cancel_placement():
	if not is_placing:
		return
	_cleanup_placement()
	placement_cancelled.emit()

## Moves a placed building with the same ghost and confirm/cancel buttons as
## construction. Walls cannot be moved, because that could open the fortress.
func start_move(building: Node3D) -> bool:
	if not is_instance_valid(building) or wall_positions.has(building.grid_position):
		return false
	end_placement()
	moving_building = building
	current_placement_id = building.building_id
	is_placing = true
	preview_dragged = false

	_create_placement_preview(current_placement_id)
	placement_preview.rotation.y = building.rotation.y
	_create_grid_overlay()
	preview_grid_pos = building.grid_position
	building.visible = false
	_refresh_preview()
	return true

## Footprint of whatever the ghost stands for (merged buildings have their own).
func _placement_size() -> Array:
	if is_instance_valid(moving_building):
		var footprint := get_building_footprint(moving_building)
		return [footprint.x, footprint.y]
	return get_building_definition(current_placement_id).get("size", [1, 1])

func _can_move_to(grid_pos: Vector2i) -> bool:
	var size := _placement_size()
	var fortress: bool = is_instance_valid(WallManager) and WallManager.has_initial_fortress()
	for x in size[0]:
		for y in size[1]:
			var cell := grid_pos + Vector2i(x, y)
			# Its own cells do not block it.
			if placed_buildings.has(cell) and placed_buildings[cell] != moving_building:
				return false
			if fortress and not WallManager.is_position_buildable(cell):
				return false
	return true

func _finish_move(grid_pos: Vector2i) -> bool:
	if not _can_move_to(grid_pos):
		return false
	var building := moving_building
	var size := _placement_size()
	_detach_from_grid(building)
	for x in size[0]:
		for y in size[1]:
			placed_buildings[grid_pos + Vector2i(x, y)] = building
	building.position = grid_to_world(grid_pos, size)
	building.set_grid_position(grid_pos)
	BuildingEffects.invalidate()  # neighbour bonuses depend on positions
	end_placement()
	return true

func end_placement():
	"""End placement without closing the building menu (after placing a building)."""
	if not is_placing:
		return
	_cleanup_placement()

func _cleanup_placement():
	var was_moving := moving_building
	moving_building = null
	if is_instance_valid(was_moving):
		was_moving.visible = true
		move_finished.emit.call_deferred()
	is_placing = false
	preview_dragged = false
	current_placement_id = ""
	_last_preview_grid_pos = Vector2i(-999999, -999999)

	if placement_preview:
		placement_preview.queue_free()
		placement_preview = null

	if grid_overlay:
		grid_overlay.queue_free()
		grid_overlay = null

func _create_placement_preview(building_id: String):
	if is_instance_valid(placement_preview):
		placement_preview.queue_free()
		placement_preview = null

	var def := get_building_definition(building_id)
	var scene_path: String = def.get("scene_path", "")

	if scene_path != "" and ResourceLoader.exists(scene_path):
		var scene := load(scene_path)
		placement_preview = scene.instantiate()
		placement_preview.set_meta("is_preview", true)
		placement_preview.set_process(false)
		placement_preview.set_physics_process(false)
	else:
		placement_preview = _create_simple_preview(def)

	# Initial material pass (valid color by default)
	_apply_material_recursive(placement_preview, _preview_valid_mat)

	if buildings_container:
		buildings_container.add_child(placement_preview)

func _create_simple_preview(def: Dictionary) -> Node3D:
	var preview := Node3D.new()
	var mesh_instance := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()

	var size: Array = def.get("size", [1, 1])
	box_mesh.size = Vector3(
		size[0] * grid_cell_size.x,
		2.0,
		size[1] * grid_cell_size.z
	)

	# Default green material — replaced by _apply_material_recursive anyway.
	mesh_instance.mesh = box_mesh
	mesh_instance.position.y = box_mesh.size.y * 0.5
	preview.add_child(mesh_instance)
	return preview

func _apply_material_recursive(node: Node, mat: Material):
	for child in node.get_children():
		if child is MeshInstance3D:
			child.material_override = mat
		_apply_material_recursive(child, mat)

# ============================================
# PLACEMENT VALIDATION & EXECUTION
# ============================================

func _process(_delta: float):
	if is_placing and placement_preview:
		_update_grid_overlay()

## Moves the ghost to the cell under the given screen position.
func move_preview(screen_pos: Vector2) -> void:
	if not is_placing or not camera or not placement_preview:
		return

	var ray_origin := camera.project_ray_origin(screen_pos)
	var ray_dir := camera.project_ray_normal(screen_pos)
	var intersection = Plane(Vector3.UP, 0).intersects_ray(ray_origin, ray_dir)
	if intersection == null:
		return

	var size := _placement_size()
	# The pointer marks the middle of the footprint, not its corner cell.
	var half := Vector3((size[0] - 1) * grid_cell_size.x, 0, (size[1] - 1) * grid_cell_size.z) * 0.5
	preview_grid_pos = world_to_grid(intersection - half)
	_refresh_preview()

func _refresh_preview() -> void:
	var size := _placement_size()
	placement_preview.position = grid_to_world(preview_grid_pos, size)
	valid_placement = _can_move_to(preview_grid_pos) if is_instance_valid(moving_building) \
		else is_valid_placement(preview_grid_pos)
	_apply_material_recursive(
		placement_preview,
		_preview_valid_mat if valid_placement else _preview_invalid_mat
	)

## Builds where the ghost stands.
func confirm_placement() -> bool:
	if not is_placing:
		return false
	if is_instance_valid(moving_building):
		return _finish_move(preview_grid_pos)
	if not place_building(current_placement_id, preview_grid_pos):
		return false
	# Walls stay in placement mode: repaint the ghost, its cell is now taken.
	if is_placing:
		_last_grid_center = Vector2i(-9999, -9999)
		_refresh_preview()
	return true

func _create_grid_overlay():
	if grid_overlay:
		grid_overlay.queue_free()

	grid_overlay = MeshInstance3D.new()
	grid_overlay.name = "GridOverlay"

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	grid_overlay.material_override = material
	grid_overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	if buildings_container:
		buildings_container.add_child(grid_overlay)

	_last_grid_center = Vector2i(-9999, -9999)

func _update_grid_overlay():
	if not grid_overlay or not camera:
		return

	var center_grid := preview_grid_pos
	if center_grid == _last_grid_center:
		return
	_last_grid_center = center_grid

	var cells_radius := int(ceil(grid_overlay_radius / grid_cell_size.x))

	var mesh := ImmediateMesh.new()
	grid_overlay.mesh = mesh
	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)

	var center_world := Vector3(
		center_grid.x * grid_cell_size.x + grid_cell_size.x / 2.0,
		0.05,
		center_grid.y * grid_cell_size.z + grid_cell_size.z / 2.0
	)

	var fade_start := grid_overlay_radius * 0.5
	var is_wall_placement := current_placement_id == "wall"
	var has_fortress := WallManager and WallManager.has_initial_fortress()

	for x in range(-cells_radius, cells_radius + 1):
		for z in range(-cells_radius, cells_radius + 1):
			var cell_pos := Vector2i(center_grid.x + x, center_grid.y + z)
			var cell_world := Vector3(
				cell_pos.x * grid_cell_size.x,
				0.05,
				cell_pos.y * grid_cell_size.z
			)

			var cell_center := cell_world + Vector3(grid_cell_size.x / 2.0, 0, grid_cell_size.z / 2.0)
			var dist := Vector2(cell_center.x - center_world.x, cell_center.z - center_world.z).length()
			if dist > grid_overlay_radius:
				continue

			var alpha_mult := 1.0
			if dist > fade_start:
				alpha_mult = 1.0 - ((dist - fade_start) / (grid_overlay_radius - fade_start))
				alpha_mult = clamp(alpha_mult, 0.0, 1.0)

			var cell_color: Color
			if placed_buildings.has(cell_pos):
				cell_color = grid_occupied_color
			elif has_fortress:
				var is_buildable := WallManager.is_position_buildable(cell_pos)
				if is_buildable:
					cell_color = grid_overlay_color
				elif is_wall_placement and WallManager._is_touching_wall(cell_pos):
					cell_color = grid_wall_expansion_color
				else:
					cell_color = grid_unbuildable_color
			else:
				cell_color = grid_overlay_color

			cell_color.a *= alpha_mult
			mesh.surface_set_color(cell_color)

			var c0 := cell_world
			var c1 := cell_world + Vector3(grid_cell_size.x, 0, 0)
			var c2 := cell_world + Vector3(grid_cell_size.x, 0, grid_cell_size.z)
			var c3 := cell_world + Vector3(0, 0, grid_cell_size.z)

			mesh.surface_add_vertex(c0); mesh.surface_add_vertex(c1)
			mesh.surface_add_vertex(c1); mesh.surface_add_vertex(c2)
			mesh.surface_add_vertex(c2); mesh.surface_add_vertex(c3)
			mesh.surface_add_vertex(c3); mesh.surface_add_vertex(c0)

	mesh.surface_end()

func is_valid_placement(grid_pos: Vector2i) -> bool:
	if placed_buildings.has(grid_pos):
		return false

	var def := get_building_definition(current_placement_id)
	var size: Array = def.get("size", [1, 1])

	for x in size[0]:
		for y in size[1]:
			var check_pos := Vector2i(grid_pos.x + x, grid_pos.y + y)
			if placed_buildings.has(check_pos):
				return false

	if is_instance_valid(WallManager) and WallManager.has_initial_fortress():
		return WallManager.can_place_building(grid_pos, current_placement_id)

	return true

func place_building(building_id: String, grid_pos: Vector2i) -> bool:
	if not is_valid_placement(grid_pos):
		return false
	if not ResearchManager.is_unlocked(building_id):
		return false
	if not can_build_more(building_id):
		return false

	var def := get_building_definition(building_id)
	var cost: Dictionary = def.get("cost", {})
	if not ResourceManager.spend(cost):
		return false

	var scene_path: String = def.get("scene_path", "")
	var building: Node3D

	if scene_path != "" and ResourceLoader.exists(scene_path):
		var scene := load(scene_path)
		building = scene.instantiate()
		building.set_meta("wall_scene_path", scene_path)
	else:
		building = _create_placeholder_building(def)

	var size: Array = def.get("size", [1, 1])
	building.position = grid_to_world(grid_pos, size)

	if building.has_method("initialize"):
		var init_data: Dictionary = def.duplicate()
		init_data["id"] = building_id
		building.initialize(init_data)

	if building.has_method("set_grid_position"):
		building.set_grid_position(grid_pos)

	if buildings_container:
		buildings_container.add_child(building)

	for x in size[0]:
		for y in size[1]:
			var occupy_pos := Vector2i(grid_pos.x + x, grid_pos.y + y)
			placed_buildings[occupy_pos] = building

	if building_id == "wall":
		wall_positions[grid_pos] = building
		_update_wall_and_neighbors(grid_pos)
		if is_instance_valid(WallManager):
			WallManager.check_new_enclosure(grid_pos)
		building_placed.emit(building, grid_pos)
		# Walls keep placement mode active for continuous building.
		return true

	building_placed.emit(building, grid_pos)
	end_placement()
	return true

func _create_placeholder_building(def: Dictionary) -> Node3D:
	var building := Node3D.new()
	var mesh_instance := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()

	var size: Array = def.get("size", [1, 1])
	box_mesh.size = Vector3(
		size[0] * grid_cell_size.x,
		2.0,
		size[1] * grid_cell_size.z
	)

	mesh_instance.mesh = box_mesh
	mesh_instance.position.y = box_mesh.size.y * 0.5
	building.add_child(mesh_instance)
	return building

# ============================================
# GRID UTILITIES
# ============================================

func world_to_grid(world_pos: Vector3) -> Vector2i:
	return Vector2i(
		int(floor(world_pos.x / grid_cell_size.x)),
		int(floor(world_pos.z / grid_cell_size.z))
	)

func grid_to_world(grid_pos: Vector2i, building_size: Array = [1, 1]) -> Vector3:
	var size_x: int = building_size[0] if building_size.size() > 0 else 1
	var size_z: int = building_size[1] if building_size.size() > 1 else 1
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

	if not ("building_id" in building):
		push_error("BuildingManager: Building at %s has no building_id" % grid_pos)
		return false
	var building_id: String = building.building_id

	var was_wall: bool = wall_positions.has(grid_pos)
	var wall_neighbors_to_update: Array = []
	if was_wall:
		if is_instance_valid(WallManager) and not WallManager.can_destroy_wall(grid_pos):
			WallManager.wall_breach_prevented.emit(grid_pos)
			return false
		wall_neighbors_to_update = _get_wall_neighbors(grid_pos)
		wall_positions.erase(grid_pos)

	var cells_to_remove: Array = []
	for pos in placed_buildings:
		if placed_buildings[pos] == building:
			cells_to_remove.append(pos)
	for pos in cells_to_remove:
		placed_buildings.erase(pos)

	if building.has_method("destroy"):
		building.destroy()
	else:
		building.queue_free()

	if was_wall:
		for neighbor_pos in wall_neighbors_to_update:
			_update_wall_appearance(neighbor_pos)
		if is_instance_valid(WallManager):
			WallManager.expand_buildable_area()

	building_removed.emit(building_id, grid_pos)
	return true

func get_all_buildings() -> Array:
	var seen := {}
	var result := []
	for building in placed_buildings.values():
		if not is_instance_valid(building):
			continue
		var id: int = building.get_instance_id()
		if seen.has(id):
			continue
		seen[id] = true
		result.append(building)
	return result

# ============================================
# WALL AUTO-TILING
# ============================================

func _get_wall_neighbors(grid_pos: Vector2i) -> Array:
	var neighbors: Array = []
	var directions := [
		Vector2i(0, -1),
		Vector2i(1, 0),
		Vector2i(0, 1),
		Vector2i(-1, 0)
	]
	for dir in directions:
		var check_pos: Vector2i = grid_pos + dir
		if wall_positions.has(check_pos):
			neighbors.append(check_pos)
	return neighbors

func _get_wall_neighbor_mask(grid_pos: Vector2i) -> Dictionary:
	return {
		"north": wall_positions.has(grid_pos + Vector2i(0, -1)),
		"east":  wall_positions.has(grid_pos + Vector2i(1, 0)),
		"south": wall_positions.has(grid_pos + Vector2i(0, 1)),
		"west":  wall_positions.has(grid_pos + Vector2i(-1, 0))
	}

func _should_be_straight_wall(grid_pos: Vector2i) -> Dictionary:
	var mask := _get_wall_neighbor_mask(grid_pos)
	var neighbor_count := 0
	for has_neighbor in mask.values():
		if has_neighbor:
			neighbor_count += 1

	if neighbor_count == 2:
		if mask["east"] and mask["west"]:
			return {"is_straight": true, "rotation": PI / 2.0}
		if mask["north"] and mask["south"]:
			return {"is_straight": true, "rotation": 0.0}

	return {"is_straight": false, "rotation": _get_corner_rotation(mask)}

func _get_corner_rotation(mask: Dictionary) -> float:
	var neighbor_count := 0
	for has_neighbor in mask.values():
		if has_neighbor:
			neighbor_count += 1

	if neighbor_count == 0:
		return 0.0
	elif neighbor_count == 1:
		if mask["north"]:
			return PI
		elif mask["east"]:
			return -PI / 2.0
		elif mask["south"]:
			return 0.0
		elif mask["west"]:
			return PI / 2.0
	elif neighbor_count == 2:
		if mask["north"] and mask["east"]:
			return -PI / 2.0
		elif mask["east"] and mask["south"]:
			return 0.0
		elif mask["south"] and mask["west"]:
			return PI / 2.0
		elif mask["west"] and mask["north"]:
			return PI
	return 0.0

func _update_wall_and_neighbors(grid_pos: Vector2i):
	_update_wall_appearance(grid_pos)
	for neighbor_pos in _get_wall_neighbors(grid_pos):
		_update_wall_appearance(neighbor_pos)

func _update_wall_appearance(grid_pos: Vector2i):
	if not wall_positions.has(grid_pos):
		return

	var old_wall = wall_positions[grid_pos]
	var wall_info := _should_be_straight_wall(grid_pos)

	var target_scene_path := WALL_STRAIGHT_SCENE if wall_info["is_straight"] else WALL_CORNER_SCENE
	var current_scene_path: String = ""
	if old_wall.has_meta("wall_scene_path"):
		current_scene_path = old_wall.get_meta("wall_scene_path")

	if current_scene_path != target_scene_path:
		var new_wall = _replace_wall(grid_pos, target_scene_path, wall_info["rotation"])
		if new_wall:
			wall_positions[grid_pos] = new_wall
			placed_buildings[grid_pos] = new_wall
	else:
		old_wall.rotation.y = wall_info["rotation"]

func _replace_wall(grid_pos: Vector2i, scene_path: String, rotation_y: float) -> Node3D:
	var old_wall = wall_positions.get(grid_pos)
	if not old_wall:
		return null

	if not ResourceLoader.exists(scene_path):
		push_error("Wall scene not found: " + scene_path)
		return null

	var scene := load(scene_path)
	var new_wall: Node3D = scene.instantiate()

	new_wall.position = old_wall.position
	new_wall.rotation.y = rotation_y
	new_wall.set_meta("wall_scene_path", scene_path)

	# Preserve initial-wall marker across auto-tile replacements.
	if old_wall.has_meta("is_initial_wall"):
		new_wall.set_meta("is_initial_wall", true)

	var def := get_building_definition("wall")
	if new_wall.has_method("initialize"):
		var init_data: Dictionary = def.duplicate()
		init_data["id"] = "wall"
		new_wall.initialize(init_data)
	if new_wall.has_method("set_grid_position"):
		new_wall.set_grid_position(grid_pos)

	if buildings_container:
		buildings_container.add_child(new_wall)

	wall_replaced.emit(new_wall, grid_pos)
	old_wall.queue_free()
	return new_wall

func _update_all_walls():
	for grid_pos in wall_positions:
		_update_wall_appearance(grid_pos)

# ============================================
# BUILDING UPGRADES
# ============================================

func get_upgrade_info(building_id: String) -> Dictionary:
	var def := get_building_definition(building_id)
	var upgrades_to: String = def.get("upgrades_to", "")
	if upgrades_to == "":
		return {}

	var upgrade_cost: Dictionary = def.get("upgrade_cost", {})
	var target_def := get_building_definition(upgrades_to)
	return {
		"upgrades_to": upgrades_to,
		"upgrade_cost": upgrade_cost,
		"target_name": target_def.get("name", upgrades_to),
		"target_production": target_def.get("production", null)
	}

## What this building turns into when upgraded: the merge result if it merges,
## otherwise the paid upgrade target ("" if it can't be upgraded).
func get_upgrade_target_id(building: Node3D) -> String:
	if not building or not ("building_id" in building):
		return ""
	var def := get_building_definition(building.building_id)
	if has_merge_path(building):
		return def.get("merge_into", "")
	return def.get("upgrades_to", "")

## False while the research for the upgrade/merge result is still missing.
func is_upgrade_unlocked(building: Node3D) -> bool:
	var target_id := get_upgrade_target_id(building)
	return target_id == "" or ResearchManager.is_unlocked(target_id)

func can_upgrade_building(building: Node3D) -> bool:
	if not building or not ("building_id" in building):
		return false
	var upgrade_info := get_upgrade_info(building.building_id)
	if upgrade_info.is_empty():
		return false
	if not ResearchManager.is_unlocked(upgrade_info.get("upgrades_to", "")):
		return false
	return ResourceManager.can_afford(upgrade_info.get("upgrade_cost", {}))

func upgrade_building(building: Node3D) -> Node3D:
	if not building or not ("building_id" in building):
		return null

	var old_id: String = building.building_id
	var upgrade_info := get_upgrade_info(old_id)
	if upgrade_info.is_empty():
		push_warning("BuildingManager: No upgrade path for " + old_id)
		return null

	var new_id: String = upgrade_info.get("upgrades_to", "")
	var new_def := get_building_definition(new_id)
	if new_def.is_empty():
		push_warning("BuildingManager: Unknown upgrade target " + new_id)
		return null
	if not ResearchManager.is_unlocked(new_id):
		push_warning("BuildingManager: %s has not been researched" % new_id)
		return null

	var grid_pos: Vector2i = building.grid_position
	var old_def := get_building_definition(old_id)
	# Use the building's real footprint: a merged building can be rotated, so its
	# tiles may be the definition's size turned 90 degrees.
	var old_footprint := get_building_footprint(building)
	var old_size: Array = [old_footprint.x, old_footprint.y]
	var new_size: Array = new_def.get("size", [1, 1])
	# Same authored shape = same model footprint: keep tiles and rotation as they are.
	var keeps_shape: bool = new_size == old_def.get("size", [1, 1])
	if keeps_shape:
		new_size = old_size

	# Validate expanded footprint BEFORE spending anything.
	if new_size != old_size:
		for x in new_size[0]:
			for y in new_size[1]:
				var check_pos := Vector2i(grid_pos.x + x, grid_pos.y + y)
				if placed_buildings.has(check_pos) and placed_buildings[check_pos] != building:
					push_warning("BuildingManager: Upgrade blocked — expanded footprint occupied at %s" % check_pos)
					return null

	var upgrade_cost: Dictionary = upgrade_info.get("upgrade_cost", {})
	if not ResourceManager.spend(upgrade_cost):
		push_warning("BuildingManager: Cannot afford upgrade for " + old_id)
		return null

	# Recompute world position from grid pos so size changes re-centre correctly.
	var new_world_pos := grid_to_world(grid_pos, new_size)

	# Detach old building from tracking (without destroying yet).
	var occupied_cells: Array = []
	for pos in placed_buildings:
		if placed_buildings[pos] == building:
			occupied_cells.append(pos)
	for pos in occupied_cells:
		placed_buildings.erase(pos)

	if building.has_method("_stop_production"):
		building._stop_production()

	var scene_path: String = new_def.get("scene_path", "")
	var new_building: Node3D
	if scene_path != "" and ResourceLoader.exists(scene_path):
		var scene := load(scene_path)
		new_building = scene.instantiate()
	else:
		new_building = _create_placeholder_building(new_def)

	new_building.position = new_world_pos
	if keeps_shape:
		new_building.rotation.y = building.rotation.y
		if "footprint_size" in new_building and "footprint_size" in building:
			new_building.footprint_size = building.footprint_size

	if new_building.has_method("initialize"):
		var init_data: Dictionary = new_def.duplicate()
		init_data["id"] = new_id
		new_building.initialize(init_data)
	if new_building.has_method("set_grid_position"):
		new_building.set_grid_position(grid_pos)

	if buildings_container:
		buildings_container.add_child(new_building)

	for x in new_size[0]:
		for y in new_size[1]:
			var occupy_pos := Vector2i(grid_pos.x + x, grid_pos.y + y)
			placed_buildings[occupy_pos] = new_building

	building.queue_free()
	building_upgraded.emit(old_id, new_building, grid_pos)
	return new_building

# ============================================
# BUILDING MERGING
# ============================================
# Two buildings with the same id merge into the building named by "merge_into".
#   * Output: source output + partner output + "merge_bonus"
#     (two Lv.2 farms at 2.5 each -> one Lv.3 farm at 5.5).
#   * Space: the merged building takes over BOTH footprints. The two footprints
#     must together form a perfect rectangle, and that rectangle must match the
#     target's "size" in the data (either way round). Only partners that give
#     exactly the footprint the target model was made for are highlighted.
#   * Orientation: the model is rotated so its long side lines up with the two
#     originals, and (of the rotations that fit) the one whose FRONT faces the
#     camera is picked. Models face local +Z by default; add
#     "front_offset_deg" to the target's data if a model faces another way.
# Optional "merge_cost" (a cost dictionary) on the source definition.

const _NEIGHBOR_DIRS := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]

func has_merge_path(building: Node3D) -> bool:
	if not building or not ("building_id" in building):
		return false
	var target_id: String = get_building_definition(building.building_id).get("merge_into", "")
	return target_id != "" and not get_building_definition(target_id).is_empty()


func get_merge_info(building: Node3D) -> Dictionary:
	var def := get_building_definition(building.building_id)
	var target_id: String = def.get("merge_into", "")
	var target_def := get_building_definition(target_id)
	var bonus: float = float(def.get("merge_bonus", 0.0))
	var own_amount: float = building.production_amount if "production_amount" in building else 0.0
	return {
		"target_id": target_id,
		"target_name": target_def.get("name", target_id),
		"cost": def.get("merge_cost", {}),
		"bonus": bonus,
		# What the result will produce, assuming the partner matches this building
		"result_amount": own_amount * 2.0 + bonus
	}


## Size in tiles of a placed building. Merged buildings remember their own footprint;
## everything else uses the "size" from its definition.
func get_building_footprint(building: Node3D) -> Vector2i:
	if "footprint_size" in building and building.footprint_size != Vector2i.ZERO:
		return building.footprint_size
	var size: Array = get_building_definition(building.building_id).get("size", [1, 1])
	return Vector2i(int(size[0]), int(size[1]))


func get_building_cells(building: Node3D) -> Array:
	var cells: Array = []
	var footprint := get_building_footprint(building)
	for x in footprint.x:
		for y in footprint.y:
			cells.append(Vector2i(building.grid_position.x + x, building.grid_position.y + y))
	return cells


## Works out what merging `source` and `partner` would look like.
## Returns {} if the two can't merge, otherwise {anchor, footprint, rotation}.
func _get_merge_result(source: Node3D, partner: Node3D) -> Dictionary:
	var target_def := get_building_definition(get_building_definition(source.building_id).get("merge_into", ""))
	if target_def.is_empty():
		return {}

	# The two footprints together must be a full rectangle (no gaps, no L-shapes).
	var cells: Array = get_building_cells(source) + get_building_cells(partner)
	var min_pos: Vector2i = cells[0]
	var max_pos: Vector2i = cells[0]
	for cell in cells:
		min_pos = Vector2i(mini(min_pos.x, cell.x), mini(min_pos.y, cell.y))
		max_pos = Vector2i(maxi(max_pos.x, cell.x), maxi(max_pos.y, cell.y))
	var footprint := max_pos - min_pos + Vector2i.ONE
	if footprint.x * footprint.y != cells.size():
		return {}

	# It must also be the shape the target model was made for (as authored, or turned 90 degrees).
	var target_size: Array = target_def.get("size", [1, 1])
	var authored := Vector2i(int(target_size[0]), int(target_size[1]))
	var allowed_rotations: Array = []
	if footprint == authored:
		allowed_rotations.append_array([0.0, PI])
	if footprint == Vector2i(authored.y, authored.x):
		allowed_rotations.append_array([PI / 2.0, -PI / 2.0])
	if allowed_rotations.is_empty():
		return {}

	# Of the rotations that fit, face the camera with the model's front.
	var to_camera := Vector3(1, 0, 1).normalized()
	if camera:
		to_camera = camera.global_transform.basis.z
		to_camera.y = 0.0
		to_camera = to_camera.normalized()
	var front_angle := deg_to_rad(float(target_def.get("front_offset_deg", 0.0)))
	var front_local := Vector3(sin(front_angle), 0.0, cos(front_angle))

	var best_rotation: float = allowed_rotations[0]
	var best_dot := -2.0
	for rot in allowed_rotations:
		var dot := (Basis(Vector3.UP, rot) * front_local).dot(to_camera)
		if dot > best_dot + 0.001:  # ties keep the earlier (unrotated) option
			best_dot = dot
			best_rotation = rot

	return {"anchor": min_pos, "footprint": footprint, "rotation": best_rotation}


## Finished buildings of the same type that this building can merge with right now.
func get_merge_candidates(building: Node3D) -> Array:
	var result: Array = []
	if not has_merge_path(building) or not ("grid_position" in building):
		return result
	if building.has_method("is_constructed") and not building.is_constructed():
		return result

	var seen := {}
	for cell in get_building_cells(building):
		for dir in _NEIGHBOR_DIRS:
			var other = placed_buildings.get(cell + dir, null)
			if other == null or other == building or not is_instance_valid(other):
				continue
			if seen.has(other.get_instance_id()):
				continue
			seen[other.get_instance_id()] = true
			if not ("building_id" in other) or other.building_id != building.building_id:
				continue
			if other.has_method("is_constructed") and not other.is_constructed():
				continue
			if _get_merge_result(building, other).is_empty():
				continue
			result.append(other)
	return result


## Enters merge mode: lights up every valid partner. Returns false if there is none.
func start_merge(building: Node3D) -> bool:
	if is_placing or is_merging:
		return false
	if not is_upgrade_unlocked(building):
		return false
	var candidates := get_merge_candidates(building)
	if candidates.is_empty():
		return false
	if not ResourceManager.can_afford(get_merge_info(building).get("cost", {})):
		return false

	is_merging = true
	merge_source = building
	merge_candidates = candidates
	for candidate in candidates:
		if candidate.has_method("set_merge_candidate"):
			candidate.set_merge_candidate(true)
	merge_started.emit(building, candidates)
	return true


func cancel_merge():
	if not is_merging:
		return
	_clear_merge_state()
	merge_cancelled.emit()


func _clear_merge_state():
	for candidate in merge_candidates:
		if is_instance_valid(candidate) and candidate.has_method("set_merge_candidate"):
			candidate.set_merge_candidate(false)
	is_merging = false
	merge_source = null
	merge_candidates = []


## Merges the current merge source with `partner`. Returns the new building (or null).
func try_merge_with(partner: Node3D) -> Node3D:
	if not is_merging or not is_instance_valid(merge_source) or not merge_candidates.has(partner):
		return null
	var source := merge_source

	var layout := _get_merge_result(source, partner)
	if layout.is_empty():
		return null

	var info := get_merge_info(source)
	var new_id: String = info["target_id"]
	var new_def := get_building_definition(new_id)

	if not ResourceManager.spend(info["cost"]):
		return null

	var anchor: Vector2i = layout["anchor"]
	var footprint: Vector2i = layout["footprint"]
	var new_amount: float = float(info["bonus"])
	if "production_amount" in source:
		new_amount += source.production_amount
	if "production_amount" in partner:
		new_amount += partner.production_amount

	_clear_merge_state()

	for old_building in [source, partner]:
		_detach_from_grid(old_building)
		if old_building.has_method("_stop_production"):
			old_building._stop_production()

	var scene_path: String = new_def.get("scene_path", "")
	var new_building: Node3D
	if scene_path != "" and ResourceLoader.exists(scene_path):
		new_building = load(scene_path).instantiate()
	else:
		new_building = _create_placeholder_building(new_def)

	# Centre of the combined footprint, turned to line up with it and face the camera
	new_building.position = grid_to_world(anchor, [footprint.x, footprint.y])
	new_building.rotation.y = layout["rotation"]

	if new_building.has_method("initialize"):
		var init_data: Dictionary = new_def.duplicate()
		init_data["id"] = new_id
		new_building.initialize(init_data)
	if new_building.has_method("set_grid_position"):
		new_building.set_grid_position(anchor)
	if "footprint_size" in new_building:
		new_building.footprint_size = footprint
	# After initialize(), so the combined output replaces the data default
	if "production_amount" in new_building and new_building.produces_resource != "":
		new_building.production_amount = new_amount

	if buildings_container:
		buildings_container.add_child(new_building)

	for x in footprint.x:
		for y in footprint.y:
			placed_buildings[Vector2i(anchor.x + x, anchor.y + y)] = new_building

	source.queue_free()
	partner.queue_free()
	building_merged.emit(new_building, anchor)
	return new_building


func _detach_from_grid(building: Node3D):
	var cells: Array = []
	for pos in placed_buildings:
		if placed_buildings[pos] == building:
			cells.append(pos)
	for pos in cells:
		placed_buildings.erase(pos)

# ============================================
# SAVE/LOAD
# ============================================

func get_save_data() -> Array:
	var data: Array = []
	for building in get_all_buildings():
		if building.has_method("get_save_data"):
			data.append(building.get_save_data())
	return data

func load_save_data(data: Array):
	for building in get_all_buildings():
		if is_instance_valid(building):
			building.queue_free()
	placed_buildings.clear()
	wall_positions.clear()

	for building_data in data:
		var building_id: String = building_data.get("building_id", "")
		var pos_data: Dictionary = building_data.get("grid_position", {"x": 0, "y": 0})
		var grid_pos := Vector2i(pos_data["x"], pos_data["y"])
		_load_building(building_id, grid_pos, building_data)

	_update_all_walls()

func _load_building(building_id: String, grid_pos: Vector2i, save_data: Dictionary):
	var def := get_building_definition(building_id)
	var scene_path: String = def.get("scene_path", "")
	var building: Node3D

	if scene_path != "" and ResourceLoader.exists(scene_path):
		var scene := load(scene_path)
		building = scene.instantiate()
		building.set_meta("wall_scene_path", scene_path)
	else:
		building = _create_placeholder_building(def)

	var size: Array = def.get("size", [1, 1])
	# Merged buildings saved their own footprint (and rotation, restored in load_save_data)
	# (Only when it is a real footprint: normal buildings save 0 here, meaning "use the definition".)
	if int(save_data.get("footprint_x", 0)) > 0 and int(save_data.get("footprint_y", 0)) > 0:
		size = [int(save_data["footprint_x"]), int(save_data["footprint_y"])]
	building.position = grid_to_world(grid_pos, size)

	if building.has_method("initialize"):
		var init_data: Dictionary = def.duplicate()
		init_data["id"] = building_id
		building.initialize(init_data)
	if building.has_method("set_grid_position"):
		building.set_grid_position(grid_pos)
	if building.has_method("load_save_data"):
		building.load_save_data(save_data)

	if buildings_container:
		buildings_container.add_child(building)

	for x in size[0]:
		for y in size[1]:
			var occupy_pos := Vector2i(grid_pos.x + x, grid_pos.y + y)
			placed_buildings[occupy_pos] = building

	if building_id == "wall":
		wall_positions[grid_pos] = building
