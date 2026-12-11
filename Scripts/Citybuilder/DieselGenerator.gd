extends Building

# Diesel Generator
# Adjacent production buildings get the "boost" bonus from buildings_data.json
# while the generator is running. The player pays to switch it on for one full
# real-time day ("activation" in the data file).
#
# The end time is stored as a unix timestamp, so the day keeps running while the
# player is inside a minigame or has the game closed.

const DEFAULT_DURATION := 86400.0

var powered_until: float = 0.0

@onready var light: Node3D = get_node_or_null("Light")


func _process(_delta: float) -> void:
	if light:
		light.visible = state == BuildingState.ACTIVE and is_powered()


func is_powered() -> bool:
	return Time.get_unix_time_from_system() < powered_until


func get_remaining_seconds() -> float:
	return maxf(0.0, powered_until - Time.get_unix_time_from_system())


func is_effect_active() -> bool:
	return state == BuildingState.ACTIVE and is_powered()


func _get_activation_cost() -> Dictionary:
	return definition.get("activation", {}).get("cost", {})


func _get_duration() -> float:
	return float(definition.get("activation", {}).get("duration", DEFAULT_DURATION))


func get_actions() -> Array:
	if state != BuildingState.ACTIVE:
		return []
	if is_powered():
		return [{"text": "Running", "enabled": false}]
	var cost := _get_activation_cost()
	return [{
		"text": "Power on for 1 day (%s)" % BuildingEffects.format_cost(cost),
		"enabled": ResourceManager.can_afford(cost)
	}]


func perform_action(index: int) -> void:
	if index != 0 or state != BuildingState.ACTIVE or is_powered():
		return
	if not ResourceManager.spend(_get_activation_cost()):
		return
	powered_until = Time.get_unix_time_from_system() + _get_duration()
	_play_animation("working")


func get_status_text() -> String:
	if state != BuildingState.ACTIVE:
		return ""
	if not is_powered():
		return "Generator: off"
	var total := int(ceil(get_remaining_seconds()))
	var hours := floori(total / 3600.0)
	var minutes := floori((total % 3600) / 60.0)
	return "Generator: on (%dh %02dm left)" % [hours, minutes]


# ---- save / load ----

func get_save_data() -> Dictionary:
	var data := super.get_save_data()
	data["powered_until"] = powered_until
	return data


func load_save_data(data: Dictionary) -> void:
	super.load_save_data(data)
	powered_until = float(data.get("powered_until", 0.0))
