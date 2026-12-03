extends Node

# ResearchManager - Global Autoload Singleton
# The research tree. A building (or building upgrade / merge result) can only be
# built until the research that unlocks it has been completed.
# Add to Project > Project Settings > Autoload as "ResearchManager".
#
# Asking "may the player use this?" (building ids and upgrade/merge target ids
# share one namespace in buildings_data.json):
#     ResearchManager.is_unlocked("farm2")
#
# ---------------------------------------------------------------------------
# research_data.json format
# ---------------------------------------------------------------------------
# "starting_unlocks": ["farm", "mine", ...]      unlocked from the start
# "categories": { "<id>": {"name": "Economy", "order": 1} }
# "research": {
#     "<research_id>": {
#         "name": "...", "description": "...", "category": "<category id>",
#         "cost":     {"iron_ore": 100},          paid when researching
#         "requires": ["<research_id>", ...],     must be researched first
#         "unlocks":  ["<building or upgrade id>", ...]
#     }
# }

signal research_completed(research_id: String)
## Emitted after any change (researched, loaded, reset) so UIs can refresh.
signal research_state_changed()

const DATA_PATH := "res://Data/research_data.json"

var starting_unlocks: Array = []
var categories: Dictionary = {}
var research: Dictionary = {}       # research_id -> definition

var researched: Dictionary = {}     # research_id -> true
var _unlock_source: Dictionary = {} # building/upgrade id -> research_id that unlocks it
var _depth_cache: Dictionary = {}


func _ready() -> void:
	_load_data()
	# After every autoload (BuildingManager included) has finished loading.
	call_deferred("_validate_against_buildings")


# ============================================
# DATA
# ============================================

func _load_data() -> void:
	if not FileAccess.file_exists(DATA_PATH):
		push_warning("ResearchManager: %s not found - nothing is researchable, only starting buildings work" % DATA_PATH)
		return

	var file := FileAccess.open(DATA_PATH, FileAccess.READ)
	if not file:
		push_error("ResearchManager: Could not open " + DATA_PATH)
		return
	var json_text := file.get_as_text()
	file.close()

	var json := JSON.new()
	if json.parse(json_text) != OK:
		push_error("ResearchManager: Failed to parse research_data.json: " + json.get_error_message())
		return

	var data = json.get_data()
	if not data is Dictionary:
		return

	starting_unlocks = data.get("starting_unlocks", [])
	categories = data.get("categories", {})
	research = data.get("research", {})

	_unlock_source.clear()
	_depth_cache.clear()
	for research_id in research:
		for unlocked_id in research[research_id].get("unlocks", []):
			if not _unlock_source.has(unlocked_id):
				_unlock_source[unlocked_id] = research_id


## Warns about buildings nobody can ever unlock (typo in the data), instead of
## silently making them unobtainable.
func _validate_against_buildings() -> void:
	if not is_instance_valid(BuildingManager):
		return
	var ids: Array = BuildingManager.building_definitions.keys() + BuildingManager.upgrade_definitions.keys()
	for id in ids:
		if not starting_unlocks.has(id) and not _unlock_source.has(id):
			push_warning("ResearchManager: '%s' is not a starting unlock and no research unlocks it - it can never be built" % id)
	for research_id in research:
		for req in research[research_id].get("requires", []):
			if not research.has(req):
				push_warning("ResearchManager: '%s' requires unknown research '%s'" % [research_id, req])


# ============================================
# UNLOCK QUERIES
# ============================================

func is_unlocked(def_id: String) -> bool:
	if starting_unlocks.has(def_id):
		return true
	var source: String = _unlock_source.get(def_id, "")
	return source != "" and researched.has(source)


## Research that unlocks this building/upgrade ("" if it is a starting unlock or has none).
func get_research_for(def_id: String) -> String:
	return _unlock_source.get(def_id, "")


# ============================================
# RESEARCH QUERIES
# ============================================

func get_research(research_id: String) -> Dictionary:
	return research.get(research_id, {})


func get_research_name(research_id: String) -> String:
	return get_research(research_id).get("name", research_id.capitalize())


func get_cost(research_id: String) -> Dictionary:
	return get_research(research_id).get("cost", {})


func is_researched(research_id: String) -> bool:
	return researched.has(research_id)


func get_missing_prerequisites(research_id: String) -> Array:
	var missing: Array = []
	for req in get_research(research_id).get("requires", []):
		if not researched.has(req):
			missing.append(req)
	return missing


func prerequisites_met(research_id: String) -> bool:
	return get_missing_prerequisites(research_id).is_empty()


func can_research(research_id: String) -> bool:
	if not research.has(research_id) or is_researched(research_id):
		return false
	if not prerequisites_met(research_id):
		return false
	return ResourceManager.can_afford(get_cost(research_id))


## How deep in the tree (0 = no prerequisites). Used to indent the list.
func get_depth(research_id: String, _guard: int = 0) -> int:
	if _depth_cache.has(research_id):
		return _depth_cache[research_id]
	if _guard > 32:  # circular "requires" in the data
		return 0
	var depth := 0
	for req in get_research(research_id).get("requires", []):
		if research.has(req):
			depth = maxi(depth, get_depth(req, _guard + 1) + 1)
	_depth_cache[research_id] = depth
	return depth


func get_category_name(category_id: String) -> String:
	return categories.get(category_id, {}).get("name", category_id.capitalize())


## Category ids, in the order they should be listed.
func get_category_ids() -> Array:
	var ids: Array = categories.keys()
	ids.sort_custom(func(a, b): return int(categories[a].get("order", 99)) < int(categories[b].get("order", 99)))
	return ids


## Research ids of one category, shallowest first.
func get_research_ids_in_category(category_id: String) -> Array:
	var ids: Array = []
	for research_id in research:
		if research[research_id].get("category", "") == category_id:
			ids.append(research_id)
	ids.sort_custom(func(a, b):
		var da := get_depth(a)
		var db := get_depth(b)
		if da != db:
			return da < db
		return str(a) < str(b))
	return ids


# ============================================
# ACTIONS
# ============================================

func research_tech(research_id: String) -> bool:
	if not can_research(research_id):
		return false
	if not ResourceManager.spend(get_cost(research_id)):
		return false
	researched[research_id] = true
	research_completed.emit(research_id)
	research_state_changed.emit()
	return true


# ============================================
# SAVE / LOAD (stored inside the main game save by SaveManager)
# ============================================

func get_save_data() -> Dictionary:
	return {"researched": researched.keys()}


func load_save_data(data: Dictionary) -> void:
	researched.clear()
	for research_id in data.get("researched", []):
		if research.has(research_id):  # ignore research that no longer exists
			researched[research_id] = true
	research_state_changed.emit()


func reset_research() -> void:
	researched.clear()
	research_state_changed.emit()
