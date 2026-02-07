extends Node

# BuildingManager - Handles building placement, data, and management
# Add to Project > Project Settings > Autoload as "BuildingManager"

signal building_placed(building: Node3D, grid_pos: Vector2i)
signal building_removed(building_id: String, grid_pos: Vector2i)
signal building_upgraded(old_building_id: String, new_building: Node3D, grid_pos: Vector2i)
signal placement_cancelled()
signal placement_started(building_id: String)

const BUILDINGS_DATA_PATH := "res://Data/buildings_data.json"

# Building definitions loaded from JSON
var building_definitions: Dictionary = {}  # Directly buildable buildings
var upgrade_definitions: Dictionary = {}   # Upgrade-only buildings (not directly buildable)
var categories: Dictionary = {}

# Placed buildings tracking
var placed_buildings: Dictionary = {}  # grid_pos -> Building node

# Placement mode
var is_placing: bool = false
var current_placement_id: String = ""
var placement_preview: Node3D = null
var valid_placement: bool = false

# Grid settings (should match your GridMap)
var grid_cell_size: Vector3 = Vector3(10, 10, 10)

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

func cancel_placement():
	# Guard against recursive calls
	if not is_placing:
		return
	
	is_placing = false
	current_placement_id = ""
	
	if placement_preview:
		placement_preview.queue_free()
		placement_preview = null
	
	placement_cancelled.emit()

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
		var world_pos = grid_to_world(grid_pos)
		placement_preview.position = world_pos
		
		# Check if valid placement
		valid_placement = is_valid_placement(grid_pos)
		
		# Update preview color
		var color = Color(0, 1, 0, 0.5) if valid_placement else Color(1, 0, 0, 0.5)
		_set_preview_material(placement_preview, color)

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
	
	# Could add more checks: terrain type, resources nearby, etc.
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
	else:
		# Fallback: create placeholder
		building = _create_placeholder_building(def)
	
	# Position building
	var world_pos = grid_to_world(grid_pos)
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
	
	# Track placement
	var size = def.get("size", [1, 1])
	for x in range(size[0]):
		for y in range(size[1]):
			var occupy_pos = Vector2i(grid_pos.x + x, grid_pos.y + y)
			placed_buildings[occupy_pos] = building
	
	building_placed.emit(building, grid_pos)
	
	# End placement mode
	cancel_placement()
	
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
	var x = int(floor(world_pos.x / grid_cell_size.x))
	var z = int(floor(world_pos.z / grid_cell_size.z))
	return Vector2i(x, z)

func grid_to_world(grid_pos: Vector2i) -> Vector3:
	return Vector3(
		grid_pos.x * grid_cell_size.x + grid_cell_size.x / 2,
		0,
		grid_pos.y * grid_cell_size.z + grid_cell_size.z / 2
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
	
	building_removed.emit(building_id, grid_pos)
	
	return true

func get_all_buildings() -> Array:
	var unique_buildings = []
	for building in placed_buildings.values():
		if building not in unique_buildings:
			unique_buildings.append(building)
	return unique_buildings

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
		building.queue_free()
	placed_buildings.clear()
	
	# Recreate buildings
	for building_data in data:
		var building_id = building_data.get("building_id", "")
		var pos_data = building_data.get("grid_position", {"x": 0, "y": 0})
		var grid_pos = Vector2i(pos_data["x"], pos_data["y"])
		
		# Place without spending resources
		_load_building(building_id, grid_pos, building_data)

func _load_building(building_id: String, grid_pos: Vector2i, save_data: Dictionary):
	var def = get_building_definition(building_id)
	var scene_path = def.get("scene_path", "")
	var building: Node3D
	
	if scene_path != "" and ResourceLoader.exists(scene_path):
		var scene = load(scene_path)
		building = scene.instantiate()
	else:
		building = _create_placeholder_building(def)
	
	var world_pos = grid_to_world(grid_pos)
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
	
	var size = def.get("size", [1, 1])
	for x in range(size[0]):
		for y in range(size[1]):
			var occupy_pos = Vector2i(grid_pos.x + x, grid_pos.y + y)
			placed_buildings[occupy_pos] = building
