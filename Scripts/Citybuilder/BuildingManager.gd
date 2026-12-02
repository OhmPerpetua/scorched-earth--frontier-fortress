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
var valid_placement: bool = false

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

func cancel_placement():
	if not is_placing:
		return
	_cleanup_placement()
	placement_cancelled.emit()

func end_placement():
	"""End placement without closing the building menu (after placing a building)."""
	if not is_placing:
		return
	_cleanup_placement()

func _cleanup_placement():
	is_placing = false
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
		_update_placement_preview()
		_update_grid_overlay()

func _update_placement_preview():
	if not camera or not placement_preview:
		return

	var mouse_pos := camera.get_viewport().get_mouse_position()
	var ray_origin := camera.project_ray_origin(mouse_pos)
	var ray_dir := camera.project_ray_normal(mouse_pos)
	var intersection = Plane(Vector3.UP, 0).intersects_ray(ray_origin, ray_dir)
	if not intersection:
		return

	var grid_pos := world_to_grid(intersection)
	if grid_pos == _last_preview_grid_pos:
		return
	_last_preview_grid_pos = grid_pos

	var def := get_building_definition(current_placement_id)
	var size: Array = def.get("size", [1, 1])
	placement_preview.position = grid_to_world(grid_pos, size)

	valid_placement = is_valid_placement(grid_pos)
	_apply_material_recursive(
		placement_preview,
		_preview_valid_mat if valid_placement else _preview_invalid_mat
	)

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

	var mouse_pos := camera.get_viewport().get_mouse_position()
	var ray_origin := camera.project_ray_origin(mouse_pos)
	var ray_dir := camera.project_ray_normal(mouse_pos)
	var intersection = Plane(Vector3.UP, 0).intersects_ray(ray_origin, ray_dir)
	if not intersection:
		return

	var center_grid := world_to_grid(intersection)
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

func try_place_building() -> bool:
	if not is_placing or not valid_placement or not camera:
		return false

	var mouse_pos := camera.get_viewport().get_mouse_position()
	var ray_origin := camera.project_ray_origin(mouse_pos)
	var ray_dir := camera.project_ray_normal(mouse_pos)
	var intersection = Plane(Vector3.UP, 0).intersects_ray(ray_origin, ray_dir)
	if not intersection:
		return false

	var grid_pos := world_to_grid(intersection)
	return place_building(current_placement_id, grid_pos)

func place_building(building_id: String, grid_pos: Vector2i) -> bool:
	if not is_valid_placement(grid_pos):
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

func can_upgrade_building(building: Node3D) -> bool:
	if not building or not ("building_id" in building):
		return false
	var upgrade_info := get_upgrade_info(building.building_id)
	if upgrade_info.is_empty():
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

	var grid_pos: Vector2i = building.grid_position
	var old_def := get_building_definition(old_id)
	var old_size: Array = old_def.get("size", [1, 1])
	var new_size: Array = new_def.get("size", [1, 1])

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
