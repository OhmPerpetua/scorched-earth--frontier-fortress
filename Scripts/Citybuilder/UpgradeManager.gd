extends Node

# UpgradeManager - Global Autoload Singleton
# Permanent upgrades bought in the military buildings' upgrade menus.
# Add to Project > Project Settings > Autoload as "UpgradeManager".
#
# Every upgrade "track" has two numbers:
#   owned_level  - highest level the player has bought (only ever goes up)
#   active_level - level currently applied, 0..owned_level (player can lower it)
#
# Minigames should only ever read the ACTIVE level / stats:
#   UpgradeManager.get_active_level("cannon_blast")
#   UpgradeManager.get_active_stat("cannon_blast", "blast_radius")   # 0.0 at level 0
#
# ---------------------------------------------------------------------------
# upgrades_data.json format
# ---------------------------------------------------------------------------
# "menus": {
#     "<building_id>": { "title": "Cannon Workshop", "tracks": ["track_id", ...] }
# }
# "tracks": {                                   one track = one card in the menu
#     "<track_id>": {
#         "name": "Blast Radius",
#         "flavor": "Heavier powder charges...",     short flavor text on the card
#         "image_text": "BLAST",                     placeholder picture text (or "image": "res://Textures/...png")
#         "group": "Cannon",                         optional small tag at the top of the card
#         "costs": [ {"hardwood": 2, "steel": 10}, ... ],   one entry per level
#         "stats": [                                 numbers shown (and previewed) on the card
#             { "id": "blast_radius", "name": "Blast Radius",
#               "format": "+{v}%",                   {v} is replaced by the number
#               "base": 0,                           value at level 0 (default 0)
#               "values": [5, 10, 15] }              value at level 1, 2, 3 ...
#         ]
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


## The stats shown on a card (see the format above). Empty array if the track has none.
func get_stats(track_id: String) -> Array:
	return get_track(track_id).get("stats", [])


## Number of one stat at a level (level 0 = the stat's "base").
func get_stat_value(track_id: String, stat_index: int, level: int) -> float:
	var stats := get_stats(track_id)
	if stat_index < 0 or stat_index >= stats.size():
		return 0.0
	var stat: Dictionary = stats[stat_index]
	var values: Array = stat.get("values", [])
	if level < 1 or level > values.size():
		return float(stat.get("base", 0.0))
	return float(values[level - 1])


## The same number written the way the card shows it, e.g. "+10%".
func get_stat_text(track_id: String, stat_index: int, level: int) -> String:
	var stats := get_stats(track_id)
	if stat_index < 0 or stat_index >= stats.size():
		return ""
	var value := get_stat_value(track_id, stat_index, level)
	var number := str(int(value)) if is_equal_approx(value, roundf(value)) else str(snappedf(value, 0.01))
	return str(stats[stat_index].get("format", "{v}")).replace("{v}", number)


## What the ACTIVE level gives for one stat (looked up by its "id"). This is what minigames read.
func get_active_stat(track_id: String, stat_id: String, default_value: float = 0.0) -> float:
	var stats := get_stats(track_id)
	for i in stats.size():
		if stats[i].get("id", "") == stat_id:
			return get_stat_value(track_id, i, get_active_level(track_id))
	return default_value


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
