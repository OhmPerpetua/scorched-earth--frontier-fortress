extends Node

# BuildingEffects - Autoload singleton
# Add to Project > Project Settings > Autoload as "BuildingEffects"
# (after BuildingManager and ResourceManager).
#
# Reads the optional effect keys from buildings_data.json and answers
# "what do all the placed buildings add up to?":
#
#   "storage":          {"mushrooms": 500}  raises the cap of a resource
#   "population_bonus": 5                  adds population capacity
#   "boost":            {"target_resources": ["mushrooms"], "bonus": 0.25,
#                         "requires_power": false}
#                                          boosts ADJACENT producers of those
#                                          resources ("any" = every producer)
#   "global_bonus":     {"mushrooms": 0.25, "all": 0.1}
#                                          boosts that output on every building
#   "research_discount": 0.15              cheaper research (see below)
#
# Only finished buildings count (still under construction = no effect).

const BASE_POPULATION_CAPACITY := 10
const EFFECT_KEYS := ["storage", "population_bonus", "boost", "global_bonus", "research_discount"]
const REFRESH_MSEC := 1000
const NEIGHBOR_DIRS := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]

# Buildings that have at least one effect key. Rebuilt at most once a second,
# so a freshly built silo can take up to a second to count.
var _providers: Array = []
var _providers_time: int = -REFRESH_MSEC


func _ready() -> void:
	# Whenever the set of buildings changes, look at them again right away
	BuildingManager.building_placed.connect(func(_b, _p): invalidate())
	BuildingManager.building_removed.connect(func(_id, _p): invalidate())
	BuildingManager.building_upgraded.connect(func(_old, _new, _p): invalidate())
	BuildingManager.building_merged.connect(func(_b, _p): invalidate())


## Force the next query to look at the buildings again.
func invalidate() -> void:
	_providers_time = -REFRESH_MSEC


func _get_providers() -> Array:
	var now := Time.get_ticks_msec()
	if now - _providers_time < REFRESH_MSEC:
		return _providers
	_providers_time = now
	_providers = []
	for building in BuildingManager.get_all_buildings():
		if not is_instance_valid(building) or building.is_queued_for_deletion():
			continue
		if not ("definition" in building):
			continue
		var def: Dictionary = building.definition
		for key in EFFECT_KEYS:
			if def.has(key):
				_providers.append(building)
				break
	return _providers


func _is_finished(building) -> bool:
	return is_instance_valid(building) and not building.is_queued_for_deletion() \
		and building.has_method("is_constructed") and building.is_constructed()


# ============================================
# STORAGE / POPULATION
# ============================================

## Cap of a resource, -1 = unlimited. `json_max` is "max_amount" from resources_data.json.
## Silos add to the cap of capped resources; population is limited by housing.
func get_cap(resource_id: String, json_max: int) -> int:
	if resource_id == "population":
		var capacity := get_population_capacity()
		return capacity if json_max < 0 else mini(capacity, json_max)
	if json_max < 0:
		return -1
	var cap := json_max
	for building in _get_providers():
		if _is_finished(building):
			var storage: Dictionary = building.definition.get("storage", {})
			cap += int(storage.get(resource_id, 0))
	return cap


func get_population_capacity() -> int:
	var capacity := BASE_POPULATION_CAPACITY
	for building in _get_providers():
		if _is_finished(building):
			capacity += int(building.definition.get("population_bonus", 0))
	return capacity


## Free space left for a resource (-1 = unlimited).
func get_room(resource_id: String) -> int:
	var json_max: int = int(ResourceManager.get_definition(resource_id).get("max_amount", -1))
	var cap := get_cap(resource_id, json_max)
	if cap < 0:
		return -1
	return maxi(0, cap - ResourceManager.get_amount(resource_id))


## True when the resource is at its cap (producers idle instead of wasting input).
func is_output_full(resource_id: String) -> bool:
	if resource_id == "":
		return false
	var json_max: int = int(ResourceManager.get_definition(resource_id).get("max_amount", -1))
	var cap := get_cap(resource_id, json_max)
	return cap >= 0 and ResourceManager.get_amount(resource_id) >= cap


# ============================================
# PRODUCTION BOOSTS
# ============================================

## 1.0 = normal. Adds adjacent boosters (irrigation tower, generator, ...) and
## global bonuses (sawmill, labs, reactor).
func get_production_multiplier(building) -> float:
	var res: String = building.produces_resource
	if res == "":
		return 1.0
	var bonus := 0.0
	for provider in _get_providers():
		if provider == building or not _is_finished(provider):
			continue
		var def: Dictionary = provider.definition

		if res != "population":
			var global_bonus: Dictionary = def.get("global_bonus", {})
			bonus += float(global_bonus.get(res, 0.0)) + float(global_bonus.get("all", 0.0))

		var boost: Dictionary = def.get("boost", {})
		if boost.is_empty():
			continue
		if provider.has_method("is_effect_active") and not provider.is_effect_active():
			continue
		var targets: Array = boost.get("target_resources", [])
		if not (targets.has("any") or targets.has(res)):
			continue
		if _are_adjacent(provider, building):
			bonus += float(boost.get("bonus", 0.0))
	return 1.0 + bonus


func _are_adjacent(a, b) -> bool:
	var cells_b := {}
	for cell in BuildingManager.get_building_cells(b):
		cells_b[cell] = true
	for cell in BuildingManager.get_building_cells(a):
		for dir in NEIGHBOR_DIRS:
			if cells_b.has(cell + dir):
				return true
	return false


# ============================================
# RESEARCH
# ============================================

## Multiply research costs by this (Research Lab). Call it where ResearchManager
## takes the cost, e.g.  ResourceManager.spend(BuildingEffects.scale_cost(cost))
func get_research_cost_multiplier() -> float:
	var discount := 0.0
	for building in _get_providers():
		if _is_finished(building):
			discount += float(building.definition.get("research_discount", 0.0))
	return maxf(0.1, 1.0 - discount)


func scale_cost(cost: Dictionary) -> Dictionary:
	var mult := get_research_cost_multiplier()
	var result := {}
	for id in cost:
		result[id] = maxi(1, ceili(float(cost[id]) * mult))
	return result


# ============================================
# UI TEXT
# ============================================

func format_cost(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for id in cost:
		parts.append("%d %s" % [int(cost[id]), _res_name(id)])
	return ", ".join(parts)


func _res_name(id: String) -> String:
	if id == "all" or id == "any":
		return "all resources"
	return str(ResourceManager.get_definition(id).get("name", id.capitalize()))


## Short description of what a building does, for the selection panel.
func get_effect_text(building) -> String:
	if not ("definition" in building):
		return ""
	var def: Dictionary = building.definition
	var lines: Array[String] = []

	if def.has("storage"):
		var parts: Array[String] = []
		for id in def["storage"]:
			parts.append("+%d %s" % [int(def["storage"][id]), _res_name(id)])
		lines.append("Storage: " + ", ".join(parts))

	if def.has("population_bonus"):
		lines.append("Housing: +%d people" % int(def["population_bonus"]))

	if def.has("boost"):
		var boost: Dictionary = def["boost"]
		var targets: Array = boost.get("target_resources", [])
		var names: Array[String] = []
		for id in targets:
			names.append("any production" if id == "any" else _res_name(id))
		var text := "Adjacent %s: +%d%% output" % [", ".join(names), roundi(float(boost.get("bonus", 0.0)) * 100.0)]
		if boost.get("requires_power", false):
			text += " (needs power)"
		lines.append(text)

	if def.has("global_bonus"):
		for id in def["global_bonus"]:
			lines.append("+%d%% %s output" % [roundi(float(def["global_bonus"][id]) * 100.0), _res_name(id)])

	if def.has("research_discount"):
		lines.append("Research cost: -%d%%" % roundi(float(def["research_discount"]) * 100.0))

	return "\n".join(lines)
