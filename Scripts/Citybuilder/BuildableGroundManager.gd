extends Node3D

# BuildableGroundManager
# ----------------------
# Generates a single ground mesh that precisely covers the buildable area
# (buildable tiles + wall tiles adjacent to buildable tiles), with one quad
# per covered tile. Uses shared vertices + an index buffer for efficiency.
#
# UVs are world-position-based, so shared vertices tile seamlessly.

const GRAVEL_SHADER_PATH := "res://Shaders/Gravel ground.gdshader"

@export var uv_scale: float = 0.02
@export var ground_y_offset: float = 0.1

var ground_mesh_instance: MeshInstance3D = null
var shader_material: Material = null  # ShaderMaterial or StandardMaterial3D fallback
var grid_cell_size: Vector3 = Vector3(10, 10, 10)

var _regen_queued: bool = false

# ============================================
# LIFECYCLE
# ============================================

func _ready():
	_setup_material()
	_find_ground_mesh()

	if is_instance_valid(WallManager):
		WallManager.buildable_area_changed.connect(_on_buildable_area_changed)
		if not WallManager.buildable_area.is_empty():
			call_deferred("_regenerate_ground_mesh")

# ============================================
# SETUP
# ============================================

func _setup_material():
	if ResourceLoader.exists(GRAVEL_SHADER_PATH):
		var mat := ShaderMaterial.new()
		mat.shader = load(GRAVEL_SHADER_PATH)
		shader_material = mat
	else:
		push_warning("BuildableGroundManager: Gravel shader not found at " + GRAVEL_SHADER_PATH)
		var fallback := StandardMaterial3D.new()
		fallback.albedo_color = Color(0.45, 0.40, 0.35)
		fallback.roughness = 1.0
		shader_material = fallback

func _find_ground_mesh():
	var parent := get_parent()
	if not parent:
		return

	ground_mesh_instance = parent.get_node_or_null("Gravel ground")
	if ground_mesh_instance:
		ground_mesh_instance.material_override = shader_material
		ground_mesh_instance.transform = Transform3D.IDENTITY
		ground_mesh_instance.position.y = ground_y_offset
	else:
		ground_mesh_instance = MeshInstance3D.new()
		ground_mesh_instance.name = "Gravel ground"
		ground_mesh_instance.material_override = shader_material
		ground_mesh_instance.position.y = ground_y_offset
		parent.add_child(ground_mesh_instance)

	ground_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# ============================================
# REGENERATION
# ============================================

func _on_buildable_area_changed(_new_area: Array):
	_queue_regen()

func _queue_regen():
	if _regen_queued:
		return
	_regen_queued = true
	await get_tree().process_frame
	_regen_queued = false
	_regenerate_ground_mesh()

func _regenerate_ground_mesh():
	if not is_instance_valid(WallManager) or not is_instance_valid(BuildingManager):
		push_warning("BuildableGroundManager: WallManager or BuildingManager missing")
		return

	if not ground_mesh_instance:
		_find_ground_mesh()
		if not ground_mesh_instance:
			return

	grid_cell_size = BuildingManager.grid_cell_size

	var all_positions := _get_all_covered_positions()
	if all_positions.is_empty():
		ground_mesh_instance.mesh = null
		ground_mesh_instance.visible = false
		return

	ground_mesh_instance.visible = true
	ground_mesh_instance.mesh = _generate_tile_mesh(all_positions)

# ============================================
# POSITION COLLECTION
# ============================================

func _get_all_covered_positions() -> Dictionary:
	"""Buildable tiles plus any wall tiles adjacent to buildable tiles."""
	var positions := {}

	for pos: Vector2i in WallManager.buildable_area:
		positions[pos] = true

	for wall_pos: Vector2i in BuildingManager.wall_positions:
		if positions.has(wall_pos):
			continue
		if _is_adjacent_to_buildable(wall_pos):
			positions[wall_pos] = true

	return positions

func _is_adjacent_to_buildable(wall_pos: Vector2i) -> bool:
	return (
		WallManager.buildable_area.has(wall_pos + Vector2i(1, 0)) or
		WallManager.buildable_area.has(wall_pos + Vector2i(-1, 0)) or
		WallManager.buildable_area.has(wall_pos + Vector2i(0, 1)) or
		WallManager.buildable_area.has(wall_pos + Vector2i(0, -1))
	)

# ============================================
# MESH GENERATION
# ============================================

func _generate_tile_mesh(positions: Dictionary) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var vertex_map := {}  # Vector3 (world position) -> vertex index

	var size_x := grid_cell_size.x
	var size_z := grid_cell_size.z
	var up := Vector3.UP

	for pos: Vector2i in positions:
		var x := pos.x * size_x
		var z := pos.y * size_z

		var corners := [
			Vector3(x,          0.0, z),
			Vector3(x + size_x, 0.0, z),
			Vector3(x + size_x, 0.0, z + size_z),
			Vector3(x,          0.0, z + size_z),
		]

		var quad_idx := [-1, -1, -1, -1]
		for i in 4:
			var c: Vector3 = corners[i]
			if not vertex_map.has(c):
				vertex_map[c] = vertices.size()
				vertices.append(c)
				normals.append(up)
				uvs.append(Vector2(c.x, c.z) * uv_scale)
			quad_idx[i] = vertex_map[c]

		indices.append(quad_idx[0])
		indices.append(quad_idx[1])
		indices.append(quad_idx[2])
		indices.append(quad_idx[0])
		indices.append(quad_idx[2])
		indices.append(quad_idx[3])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX]  = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

# ============================================
# PUBLIC API
# ============================================

func update_ground():
	_queue_regen()
