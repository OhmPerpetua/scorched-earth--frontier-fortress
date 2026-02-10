extends Node3D

# BuildableGroundManager - Generates a ground mesh that precisely covers the buildable area
# Creates quads only for tiles that are inside the walls, no grass visible inside

const GRAVEL_SHADER_PATH := "res://Shaders/Gravel ground.gdshader"

var ground_mesh_instance: MeshInstance3D = null
var shader_material: ShaderMaterial = null
var grid_cell_size: Vector3 = Vector3(10, 10, 10)

# Height offset to render above grass but below buildings
const GROUND_Y_OFFSET := 0.1

func _ready():
	_setup_material()
	
	# Find existing gravel ground mesh in parent (we'll replace its mesh)
	_find_ground_mesh()
	
	# Connect to WallManager signal
	if WallManager:
		WallManager.buildable_area_changed.connect(_on_buildable_area_changed)
		# Initial update if area already exists
		if WallManager.buildable_area.size() > 0:
			call_deferred("_regenerate_ground_mesh")

func _find_ground_mesh():
	"""Find the existing Gravel ground mesh in the scene"""
	var parent = get_parent()
	if parent:
		ground_mesh_instance = parent.get_node_or_null("Gravel ground")
		if ground_mesh_instance:
			# Apply our shader material
			ground_mesh_instance.material_override = shader_material
			# Reset transform - we'll generate mesh at correct positions
			ground_mesh_instance.transform = Transform3D.IDENTITY
			ground_mesh_instance.position.y = GROUND_Y_OFFSET
			print("BuildableGroundManager: Found existing Gravel ground mesh")
		else:
			# Create our own mesh instance if none exists
			ground_mesh_instance = MeshInstance3D.new()
			ground_mesh_instance.name = "Gravel ground"
			ground_mesh_instance.material_override = shader_material
			ground_mesh_instance.position.y = GROUND_Y_OFFSET
			ground_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(ground_mesh_instance)
			print("BuildableGroundManager: Created new Gravel ground mesh")

func _setup_material():
	shader_material = ShaderMaterial.new()
	
	if ResourceLoader.exists(GRAVEL_SHADER_PATH):
		var shader = load(GRAVEL_SHADER_PATH)
		shader_material.shader = shader
	else:
		push_warning("BuildableGroundManager: Gravel shader not found")

func _on_buildable_area_changed(_new_area: Array):
	_regenerate_ground_mesh()

func _regenerate_ground_mesh():
	if not ground_mesh_instance:
		_find_ground_mesh()
		if not ground_mesh_instance:
			return
	
	# Get grid cell size from BuildingManager
	if BuildingManager:
		grid_cell_size = BuildingManager.grid_cell_size
	
	# Get all positions that should be covered by gravel
	var all_positions = _get_all_covered_positions()
	if all_positions.size() == 0:
		ground_mesh_instance.mesh = null
		return
	
	# Generate mesh with quads for each tile
	var mesh = _generate_tile_mesh(all_positions)
	ground_mesh_instance.mesh = mesh
	print("BuildableGroundManager: Generated mesh with ", all_positions.size(), " tiles")

func _get_all_covered_positions() -> Dictionary:
	"""Get all positions that should be covered by gravel (buildable + adjacent walls)"""
	var positions = {}
	
	# Add all buildable positions
	for pos in WallManager.buildable_area.keys():
		positions[pos] = true
	
	# Add wall positions that are adjacent to buildable area (gravel goes under walls)
	for wall_pos in BuildingManager.wall_positions.keys():
		if _is_adjacent_to_buildable(wall_pos):
			positions[wall_pos] = true
	
	return positions

func _is_adjacent_to_buildable(wall_pos: Vector2i) -> bool:
	"""Check if a wall position is adjacent to buildable area"""
	var neighbors = [
		wall_pos + Vector2i(1, 0),
		wall_pos + Vector2i(-1, 0),
		wall_pos + Vector2i(0, 1),
		wall_pos + Vector2i(0, -1)
	]
	
	for neighbor in neighbors:
		if WallManager.buildable_area.has(neighbor):
			return true
	return false

func _generate_tile_mesh(positions: Dictionary) -> ArrayMesh:
	"""Generate a mesh with one quad per tile"""
	var surface_tool = SurfaceTool.new()
	surface_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	
	for pos in positions.keys():
		_add_cell_quad(surface_tool, pos)
	
	surface_tool.generate_normals()
	surface_tool.generate_tangents()
	
	return surface_tool.commit()

func _add_cell_quad(st: SurfaceTool, grid_pos: Vector2i):
	"""Add a quad for a single grid cell"""
	var world_x = grid_pos.x * grid_cell_size.x
	var world_z = grid_pos.y * grid_cell_size.z
	var size_x = grid_cell_size.x
	var size_z = grid_cell_size.z
	
	# Calculate UV based on world position for seamless tiling
	var uv_scale = 0.02  # Adjust for texture tiling
	var uv_x = world_x * uv_scale
	var uv_z = world_z * uv_scale
	var uv_size_x = size_x * uv_scale
	var uv_size_z = size_z * uv_scale
	
	# Quad vertices (y = 0 since mesh is positioned at GROUND_Y_OFFSET)
	var v0 = Vector3(world_x, 0, world_z)
	var v1 = Vector3(world_x + size_x, 0, world_z)
	var v2 = Vector3(world_x + size_x, 0, world_z + size_z)
	var v3 = Vector3(world_x, 0, world_z + size_z)
	
	var uv0 = Vector2(uv_x, uv_z)
	var uv1 = Vector2(uv_x + uv_size_x, uv_z)
	var uv2 = Vector2(uv_x + uv_size_x, uv_z + uv_size_z)
	var uv3 = Vector2(uv_x, uv_z + uv_size_z)
	
	# Triangle 1: v0, v1, v2
	st.set_uv(uv0)
	st.add_vertex(v0)
	st.set_uv(uv1)
	st.add_vertex(v1)
	st.set_uv(uv2)
	st.add_vertex(v2)
	
	# Triangle 2: v0, v2, v3
	st.set_uv(uv0)
	st.add_vertex(v0)
	st.set_uv(uv2)
	st.add_vertex(v2)
	st.set_uv(uv3)
	st.add_vertex(v3)

func update_ground():
	"""Public method to force ground mesh update"""
	_regenerate_ground_mesh()
