extends Node

# UpgradeManager - Global Autoload Singleton
# Permanent upgrades bought in the military buildings' upgrade menus.
# Add to Project > Project Settings > Autoload as "UpgradeManager".
#
# Every upgrade "track" has two numbers:
#   owned_level  - highest level the player has bought (only ever goes up)
#   active_level - level currently applied, 0..owned_level (player can lower it)
#
# Minigames should only ever read the ACTIVE level:
#   UpgradeManager.get_active_level("cannon_reload")
#   UpgradeManager.get_active_value("cannon_reload", 0.0)
#
# ---------------------------------------------------------------------------
# upgrades_data.json format
# ---------------------------------------------------------------------------
# "menus": {
#     "<building_id>": { "title": "Cannon Workshop", "tracks": ["track_id", ...] }
# }
# "tracks": {
#     "<track_id>": {
#         "name": "Reload Speed",
#         "description": "Shorter delay between shots.",
#         "group": "Cannon",                     (optional, header in the menu)
#         "costs": [ {"hardwood": 5, "steel": 10}, {"hardwood": 10, "steel": 25} ],
#         "values": [0.1, 0.2],                  (optional, one number per level)
#         "effects": ["-10% reload", "-20% reload"]   (optional, text per level)
#     }
# }
# The number of levels is the number of entries in "costs".

signal upgrade_purchased(track_id: String, new_owned_level: int)
signal active_level_changed(track_id: String, new_active_level: int)
signal upgrades_loaded()

const UPGRADES_DATA_PATH := "res://Data/upgrades_data.json"
const SAVE_PATH := "user://upgrades_save.json"

# building_id -> {"title": String, "tracks": Array}
var menus: Dictionary = {}
# track_id -> definition (see format above)
var tracks: Dictionary = {}

var owned_levels: Dictionary = {}   # track_id -> int
var active_levels: Dictionary = {}  # track_id -> int


func _ready() -> void:
	_load_definitions()
	load_upgrades()


# ============================================
# DEFINITIONS
# ============================================

func _load_definitions() -> void:
	if not FileAccess.file_exists(UPGRADES_DATA_PATH):
		push_warning("UpgradeManager: No upgrades_data.json found")
		return

	var file := FileAccess.open(UPGRADES_DATA_PATH, FileAccess.READ)
	if not file:
		push_error("UpgradeManager: Could not open upgrades_data.json")
		return
	var json_text := file.get_as_text()
	file.close()

	var json := JSON.new()
	if json.parse(json_text) != OK:
		push_error("UpgradeManager: Failed to parse upgrades_data.json: " + json.get_error_message())
		return

	var data = json.get_data()
	if data is Dictionary:
		menus = data.get("menus", {})
		tracks = data.get("tracks", {})


# ============================================
# MENU QUERIES (used by the UI)
# ============================================

func has_menu(building_id: String) -> bool:
	return menus.has(building_id)


func get_menu_title(building_id: String) -> String:
	return menus.get(building_id, {}).get("title", building_id.capitalize())


func get_track_ids_for_building(building_id: String) -> Array:
	var result: Array = []
	for track_id in menus.get(building_id, {}).get("tracks", []):
		if tracks.has(track_id):
			result.append(track_id)
		else:
			push_warning("UpgradeManager: Menu '%s' lists unknown track '%s'" % [building_id, track_id])
	return result


# ============================================
# TRACK QUERIES
# ============================================

func get_track(track_id: String) -> Dictionary:
	return tracks.get(track_id, {})


func get_max_level(track_id: String) -> int:
	return get_track(track_id).get("costs", []).size()


func get_owned_level(track_id: String) -> int:
	return int(owned_levels.get(track_id, 0))


func get_active_level(track_id: String) -> int:
	return int(active_levels.get(track_id, 0))


## Cost of the NEXT level, or an empty Dictionary when the track is maxed out.
func get_next_level_cost(track_id: String) -> Dictionary:
	var costs: Array = get_track(track_id).get("costs", [])
	var owned := get_owned_level(track_id)
	if owned >= costs.size():
		return {}
	return costs[owned]


func is_maxed(track_id: String) -> bool:
	return get_owned_level(track_id) >= get_max_level(track_id)


## Per-level text for the given level ("" if the track has none).
func get_effect_text(track_id: String, level: int) -> String:
	var effects: Array = get_track(track_id).get("effects", [])
	if level < 1 or level > effects.size():
		return ""
	return str(effects[level - 1])


## Numeric value of the ACTIVE level (the "values" array), or default_value at level 0.
func get_active_value(track_id: String, default_value: float = 0.0) -> float:
	var level := get_active_level(track_id)
	var values: Array = get_track(track_id).get("values", [])
	if level < 1 or level > values.size():
		return default_value
	return float(values[level - 1])


# ============================================
# ACTIONS
# ============================================

func can_purchase(track_id: String) -> bool:
	if not tracks.has(track_id) or is_maxed(track_id):
		return false
	return ResourceManager.can_afford(get_next_level_cost(track_id))


## Buys the next level. A freshly bought level becomes active automatically.
func purchase(track_id: String) -> bool:
	if not can_purchase(track_id):
		return false
	if not ResourceManager.spend(get_next_level_cost(track_id)):
		return false

	var new_level := get_owned_level(track_id) + 1
	owned_levels[track_id] = new_level
	active_levels[track_id] = new_level
	save_upgrades()
	upgrade_purchased.emit(track_id, new_level)
	active_level_changed.emit(track_id, new_level)
	return true


## Sets the applied level. Clamped to 0..owned_level, free to change at any time.
func set_active_level(track_id: String, level: int) -> void:
	var clamped := clampi(level, 0, get_owned_level(track_id))
	if clamped == get_active_level(track_id):
		return
	active_levels[track_id] = clamped
	save_upgrades()
	active_level_changed.emit(track_id, clamped)


# ============================================
# SAVE / LOAD
# ============================================

func get_save_data() -> Dictionary:
	return {
		"version": 1,
		"owned": owned_levels,
		"active": active_levels
	}


func load_save_data(data: Dictionary) -> void:
	owned_levels = {}
	active_levels = {}
	var owned: Dictionary = data.get("owned", {})
	var active: Dictionary = data.get("active", {})
	for track_id in owned.keys():
		# JSON returns whole numbers as floats - store ints.
		var level := int(owned[track_id])
		owned_levels[track_id] = level
		active_levels[track_id] = clampi(int(active.get(track_id, level)), 0, level)
	upgrades_loaded.emit()


func save_upgrades() -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if not file:
		push_error("UpgradeManager: Could not save upgrades")
		return
	file.store_string(JSON.stringify(get_save_data(), "\t"))
	file.close()


func load_upgrades() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		upgrades_loaded.emit()
		return
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if not file:
		return
	var json_text := file.get_as_text()
	file.close()

	var json := JSON.new()
	if json.parse(json_text) != OK:
		push_warning("UpgradeManager: Failed to parse upgrades save, starting fresh")
		upgrades_loaded.emit()
		return
	var data = json.get_data()
	if data is Dictionary:
		load_save_data(data)


## New game: forget all purchased upgrades.
func reset_upgrades() -> void:
	owned_levels.clear()
	active_levels.clear()
	save_upgrades()
	upgrades_loaded.emit()


func delete_save() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)
