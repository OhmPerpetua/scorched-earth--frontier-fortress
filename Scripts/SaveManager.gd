extends Node

# SaveManager - Handles game save/load and offline production
# Add to Project > Project Settings > Autoload as "SaveManager"

signal game_saved()
signal game_loaded()
signal offline_production_calculated(resources_gained: Dictionary, time_away: float)

const SAVE_PATH := "user://game_save.json"
const MAX_OFFLINE_HOURS := 24.0  # Maximum hours of offline production (prevent abuse)

# Save data structure
var save_data: Dictionary = {
	"version": 1,
	"last_save_timestamp": 0,
	"buildings": [],
	"resources": {}
}

func _ready():
	# Don't auto-load here - wait for main scene to call load_game()
	# This ensures BuildingManager.buildings_container is set first
	pass

func _notification(what: int):
	# Save when game is closing
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game()
		get_tree().quit()

# ============================================
# SAVE GAME
# ============================================

func save_game():
	"""Save entire game state"""
	save_data["version"] = 1
	save_data["last_save_timestamp"] = Time.get_unix_time_from_system()
	
	# Save resources
	save_data["resources"] = ResourceManager.resources.duplicate()
	
	# Save buildings
	save_data["buildings"] = BuildingManager.get_save_data()
	
	# Save wall system state
	save_data["wall_system"] = WallManager.get_save_data()
	
	# Write to file
	var file = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(save_data, "\t"))
		file.close()
		print("SaveManager: Game saved at ", Time.get_datetime_string_from_system())
		game_saved.emit()
	else:
		push_error("SaveManager: Could not save game!")

# ============================================
# LOAD GAME
# ============================================

func load_game():
	"""Load game and calculate offline production"""
	if not FileAccess.file_exists(SAVE_PATH):
		print("SaveManager: No save file found, starting fresh")
		game_loaded.emit()
		return
	
	var file = FileAccess.open(SAVE_PATH, FileAccess.READ)
	if not file:
		push_error("SaveManager: Could not open save file")
		game_loaded.emit()
		return
	
	var json_text = file.get_as_text()
	file.close()
	
	var json = JSON.new()
	var error = json.parse(json_text)
	if error != OK:
		push_error("SaveManager: Failed to parse save file")
		game_loaded.emit()
		return
	
	save_data = json.get_data()
	
	# Load resources first
	if save_data.has("resources"):
		for res_id in save_data["resources"].keys():
			ResourceManager.resources[res_id] = save_data["resources"][res_id]
		# Emit signal so UI refreshes
		ResourceManager.resources_loaded.emit()
	
	# Load buildings
	if save_data.has("buildings"):
		BuildingManager.load_save_data(save_data["buildings"])
	
	# Load wall system state
	if save_data.has("wall_system"):
		WallManager.load_save_data(save_data["wall_system"])
	
	# Calculate offline production
	_calculate_offline_production()
	
	print("SaveManager: Game loaded")
	game_loaded.emit()

# ============================================
# OFFLINE PRODUCTION
# ============================================

func _calculate_offline_production():
	"""Calculate resources earned while game was closed"""
	if not save_data.has("last_save_timestamp"):
		return
	
	var last_timestamp: float = save_data["last_save_timestamp"]
	var current_timestamp: float = Time.get_unix_time_from_system()
	var seconds_away: float = current_timestamp - last_timestamp
	
	# Sanity check - don't calculate if time is weird (clock changed, etc)
	if seconds_away <= 0:
		return
	
	# Cap offline time to prevent abuse
	var max_offline_seconds = MAX_OFFLINE_HOURS * 3600.0
	seconds_away = min(seconds_away, max_offline_seconds)
	
	# Only calculate if away for more than 10 seconds
	if seconds_away < 10:
		return
	
	var resources_gained: Dictionary = {}
	
	# Get all buildings and calculate their production
	var buildings = BuildingManager.get_all_buildings()
	for building in buildings:
		if not is_instance_valid(building):
			continue
		
		# Check if building produces resources
		var produces_resource = ""
		var production_amount = 0
		var production_interval = 1.0
		
		if "produces_resource" in building:
			produces_resource = building.produces_resource
		if "production_amount" in building:
			production_amount = building.production_amount
		if "production_interval" in building:
			production_interval = building.production_interval
		
		# Skip non-producing or constructing buildings
		if produces_resource == "" or production_amount <= 0:
			continue
		if "state" in building and building.state != Building.BuildingState.ACTIVE:
			continue
		
		# Calculate production ticks during offline time
		var ticks = floor(seconds_away / production_interval)
		var total_produced = int(ticks * production_amount)
		
		if total_produced > 0:
			if not resources_gained.has(produces_resource):
				resources_gained[produces_resource] = 0
			resources_gained[produces_resource] += total_produced
	
	# Apply offline production to resources
	for res_id in resources_gained.keys():
		var amount = resources_gained[res_id]
		ResourceManager.add_amount(res_id, amount)
		print("SaveManager: Offline production - ", res_id, ": +", amount)
	
	# Emit signal for UI to show offline earnings popup
	if resources_gained.size() > 0:
		var hours_away = seconds_away / 3600.0
		offline_production_calculated.emit(resources_gained, seconds_away)
		print("SaveManager: You were away for ", snapped(hours_away, 0.1), " hours")

# ============================================
# UTILITY
# ============================================

func get_time_since_last_save() -> float:
	"""Returns seconds since last save"""
	if not save_data.has("last_save_timestamp"):
		return 0.0
	return Time.get_unix_time_from_system() - save_data["last_save_timestamp"]

func delete_save():
	"""Delete save file (for new game)"""
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)
		print("SaveManager: Save deleted")

func has_save() -> bool:
	"""Check if save file exists"""
	return FileAccess.file_exists(SAVE_PATH)

func force_save():
	"""Force an immediate save (call from menu, etc)"""
	save_game()
