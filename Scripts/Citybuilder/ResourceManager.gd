extends Node

# ResourceManager - Global Autoload Singleton
# Handles all resource data, persistence, and provides global access
# Add to Project > Project Settings > Autoload as "ResourceManager"

signal resource_changed(resource_id: String, old_amount: int, new_amount: int)
signal resources_loaded()
signal resources_saved()

const SAVE_PATH := "user://resources_save.json"
const RESOURCES_DATA_PATH := "res://Data/resources_data.json"

# Resource definitions loaded from JSON
var resource_definitions: Dictionary = {}

# Current resource amounts (runtime state)
var resources: Dictionary = {}

# Categories for UI organization
var categories: Dictionary = {}

func _ready():
	_load_resource_definitions()
	# Just apply default amounts - SaveManager will load actual saved values
	_apply_default_amounts()

# ============================================
# RESOURCE DEFINITIONS (from data file)
# ============================================

func _load_resource_definitions():
	"""Load resource definitions from JSON data file"""
	if not FileAccess.file_exists(RESOURCES_DATA_PATH):
		push_warning("ResourceManager: No resources_data.json found, using defaults")
		_create_default_definitions()
		return
	
	var file = FileAccess.open(RESOURCES_DATA_PATH, FileAccess.READ)
	if file:
		var json_text = file.get_as_text()
		file.close()
		
		var json = JSON.new()
		var error = json.parse(json_text)
		if error == OK:
			var data = json.get_data()
			_parse_definitions(data)
		else:
			push_error("ResourceManager: Failed to parse resources_data.json: " + json.get_error_message())
			_create_default_definitions()
	else:
		push_error("ResourceManager: Could not open resources_data.json")
		_create_default_definitions()

func _parse_definitions(data: Dictionary):
	"""Parse loaded JSON data into resource definitions"""
	if data.has("categories"):
		categories = data["categories"]
	
	if data.has("resources"):
		for res_id in data["resources"].keys():
			var res_data = data["resources"][res_id]
			resource_definitions[res_id] = {
				"id": res_id,
				"name": res_data.get("name", res_id.capitalize()),
				"description": res_data.get("description", ""),
				"icon_path": res_data.get("icon_path", ""),
				"category": res_data.get("category", "basic"),
				"default_amount": int(res_data.get("default_amount", 0)),   # JSON numbers are floats
				"max_amount": int(res_data.get("max_amount", -1)),  # -1 = unlimited
				"show_in_bar": res_data.get("show_in_bar", false),
				"bar_priority": res_data.get("bar_priority", 100),
				"color": _parse_color(res_data.get("color", "#FFFFFF"))
			}
			
			# Initialize resource amount if not already set
			if not resources.has(res_id):
				resources[res_id] = int(res_data.get("default_amount", 0))

func _parse_color(color_string: String) -> Color:
	"""Parse hex color string to Color"""
	if color_string.begins_with("#"):
		return Color.html(color_string)
	return Color.WHITE

func _create_default_definitions():
	"""Fallback definitions if no data file exists"""
	resource_definitions = {
		"iron_ore": {"id": "iron_ore", "name": "Iron Ore", "description": "Raw ore dug out of the ground. Your currency and main building material.", "category": "currency", "default_amount": 300, "show_in_bar": true, "bar_priority": 1, "color": Color.html("#B87333")},
		"mushrooms": {"id": "mushrooms", "name": "Mushrooms", "category": "basic", "default_amount": 100, "show_in_bar": true, "bar_priority": 2, "color": Color.html("#E8C9A0")},
		"water": {"id": "water", "name": "Water", "category": "basic", "default_amount": 100, "show_in_bar": true, "bar_priority": 3, "color": Color.html("#4FA3D9")},
		"steel": {"id": "steel", "name": "Steel", "category": "refined", "default_amount": 0, "show_in_bar": true, "bar_priority": 4, "color": Color.html("#B8C2CC")},
		"population": {"id": "population", "name": "Population", "category": "special", "default_amount": 10, "max_amount": 1000, "show_in_bar": true, "bar_priority": 5, "color": Color.LIGHT_BLUE},
		"hardwood": {"id": "hardwood", "name": "Hardwood", "category": "special", "default_amount": 0, "show_in_bar": false, "bar_priority": 7, "color": Color.SIENNA},
		"neural_fibers": {"id": "neural_fibers", "name": "Neural Fibers", "description": "Conductive fibers from the ivy plant.", "category": "special", "default_amount": 0, "show_in_bar": false, "bar_priority": 8, "color": Color.MEDIUM_SEA_GREEN},
		"spore_sacs": {"id": "spore_sacs", "name": "Spore Sacs", "description": "Swollen sacs of volatile spores harvested from plantoid swarmers.", "category": "special", "default_amount": 0, "show_in_bar": false, "bar_priority": 9, "color": Color.OLIVE_DRAB},
		"luminous_pollen": {"id": "luminous_pollen", "name": "Luminous Pollen", "description": "Faintly glowing pollen shed by airborne plantoids.", "category": "special", "default_amount": 0, "show_in_bar": false, "bar_priority": 10, "color": Color.GREEN_YELLOW},
		"titan_heart": {"id": "titan_heart", "name": "Titan Heart", "description": "A massive, complex organ responsible for pumping nutrients through the bodies of Yaggsdryl class plantoids.", "category": "special", "default_amount": 0, "show_in_bar": false, "bar_priority": 11, "color": Color.CRIMSON}
	}
	
	for res_id in resource_definitions.keys():
		if not resources.has(res_id):
			resources[res_id] = resource_definitions[res_id].get("default_amount", 0)
	
	categories = {
		"currency": {"name": "Currency", "order": 1},
		"basic": {"name": "Basic Resources", "order": 2},
		"refined": {"name": "Refined Materials", "order": 3},
		"special": {"name": "Special Resources", "order": 4}
	}

# ============================================
# SAVE / LOAD (Persistence)
# ============================================

func save_resources():
	"""Save current resources to user data"""
	var save_data = {
		"version": 1,
		"timestamp": Time.get_unix_time_from_system(),
		"resources": resources
	}
	
	var file = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(save_data, "\t"))
		file.close()
		resources_saved.emit()
		print("ResourceManager: Resources saved")
	else:
		push_error("ResourceManager: Could not save resources")

func load_resources():
	"""Load resources from save file, or use defaults"""
	if not FileAccess.file_exists(SAVE_PATH):
		print("ResourceManager: No save file, using default amounts")
		_apply_default_amounts()
		resources_loaded.emit()
		return
	
	var file = FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file:
		var json_text = file.get_as_text()
		file.close()
		
		var json = JSON.new()
		var error = json.parse(json_text)
		if error == OK:
			var data = json.get_data()
			if data.has("resources"):
				# JSON has no int type: whole numbers come back as floats. Store ints.
				resources = {}
				for res_id in data["resources"]:
					var amount = data["resources"][res_id]
					# Skip resources that no longer exist (e.g. from before the economy rework)
					if not resource_definitions.has(res_id):
						continue
					if typeof(amount) == TYPE_INT or typeof(amount) == TYPE_FLOAT:
						resources[res_id] = int(amount)
				# Ensure all defined resources exist
				for res_id in resource_definitions.keys():
					if not resources.has(res_id):
						resources[res_id] = resource_definitions[res_id].get("default_amount", 0)
				print("ResourceManager: Resources loaded from save")
		else:
			push_warning("ResourceManager: Failed to parse save, using defaults")
			_apply_default_amounts()
	
	resources_loaded.emit()

func _apply_default_amounts():
	"""Set all resources to their default amounts"""
	for res_id in resource_definitions.keys():
		resources[res_id] = resource_definitions[res_id].get("default_amount", 0)

func reset_resources():
	"""Reset all resources to defaults (new game)"""
	_apply_default_amounts()
	save_resources()

func delete_save():
	"""Delete save file"""
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)
		print("ResourceManager: Save deleted")

# ============================================
# RESOURCE ACCESS API
# ============================================

func get_amount(resource_id: String) -> int:
	"""Get current amount of a resource"""
	return resources.get(resource_id, 0)

func set_amount(resource_id: String, amount: int):
	"""Set resource to specific amount"""
	if not resource_definitions.has(resource_id):
		push_warning("ResourceManager: Unknown resource '" + resource_id + "'")
		return
	
	var old_amount = resources.get(resource_id, 0)
	# Silos raise the cap, housing limits population (see BuildingEffects)
	var max_amt: int = BuildingEffects.get_cap(resource_id, int(resource_definitions[resource_id].get("max_amount", -1)))
	
	if max_amt >= 0:
		# Only limits increases: a missing silo (e.g. inside a minigame) never eats what you already have
		if amount > old_amount:
			amount = max(old_amount, min(amount, max_amt))
	amount = int(max(0, amount))
	
	resources[resource_id] = amount
	resource_changed.emit(resource_id, old_amount, amount)

func add_amount(resource_id: String, amount: int):
	"""Add to a resource (can be negative to subtract)"""
	var current = get_amount(resource_id)
	set_amount(resource_id, current + amount)

func subtract_amount(resource_id: String, amount: int) -> bool:
	"""Subtract from resource. Returns false if insufficient."""
	if get_amount(resource_id) < amount:
		return false
	add_amount(resource_id, -amount)
	return true

func can_afford(costs: Dictionary) -> bool:
	"""Check if player can afford a set of costs"""
	for resource_id in costs.keys():
		if get_amount(resource_id) < costs[resource_id]:
			return false
	return true

func spend(costs: Dictionary) -> bool:
	"""Spend resources if affordable. Returns success."""
	if not can_afford(costs):
		return false
	
	for resource_id in costs.keys():
		subtract_amount(resource_id, costs[resource_id])
	return true

func add_multiple(gains: Dictionary):
	"""Add multiple resources at once"""
	for resource_id in gains.keys():
		add_amount(resource_id, gains[resource_id])

# ============================================
# RESOURCE INFO API
# ============================================

func get_definition(resource_id: String) -> Dictionary:
	"""Get full definition for a resource"""
	return resource_definitions.get(resource_id, {})

func get_all_resource_ids() -> Array:
	"""Get list of all resource IDs"""
	return resource_definitions.keys()

func get_resources_for_bar() -> Array:
	"""Get resources marked to show in top bar, sorted by priority"""
	var bar_resources = []
	for res_id in resource_definitions.keys():
		var def = resource_definitions[res_id]
		if def.get("show_in_bar", false):
			bar_resources.append({
				"id": res_id,
				"priority": def.get("bar_priority", 100)
			})
	
	bar_resources.sort_custom(func(a, b): return a["priority"] < b["priority"])
	
	var result = []
	for item in bar_resources:
		result.append(item["id"])
	return result

func get_resources_by_category(category: String) -> Array:
	"""Get all resources in a category"""
	var result = []
	for res_id in resource_definitions.keys():
		if resource_definitions[res_id].get("category", "") == category:
			result.append(res_id)
	return result

func get_all_categories() -> Array:
	"""Get all category IDs sorted by order"""
	var cat_list = []
	for cat_id in categories.keys():
		cat_list.append({
			"id": cat_id,
			"order": categories[cat_id].get("order", 100)
		})
	cat_list.sort_custom(func(a, b): return a["order"] < b["order"])
	
	var result = []
	for item in cat_list:
		result.append(item["id"])
	return result

func get_category_name(category_id: String) -> String:
	"""Get display name for a category"""
	if categories.has(category_id):
		return categories[category_id].get("name", category_id.capitalize())
	return category_id.capitalize()

func get_icon_path(resource_id: String) -> String:
	"""Get icon texture path for a resource"""
	if resource_definitions.has(resource_id):
		return resource_definitions[resource_id].get("icon_path", "")
	return ""

func get_color(resource_id: String) -> Color:
	"""Get display color for a resource"""
	if resource_definitions.has(resource_id):
		return resource_definitions[resource_id].get("color", Color.WHITE)
	return Color.WHITE

# ============================================
# UTILITY
# ============================================

func _notification(what):
	# Auto-save when game is closing
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_resources()
