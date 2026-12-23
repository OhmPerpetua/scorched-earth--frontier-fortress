extends Node

# SaveManager - Handles game save/load and offline production
# Add to Project > Project Settings > Autoload as "SaveManager"

signal game_saved()
signal game_loaded()
signal offline_production_calculated(resources_gained: Dictionary, time_away: float)

const SAVE_PATH := "user://game_save.json"
const TEMP_SAVE_PATH := "user://game_save.tmp"
const MAX_OFFLINE_HOURS := 24.0

# Safety copies. BACKUP is the save as it was when this play session started,
# BACKUP2 the one from the session before. CORRUPT keeps a damaged save for inspection.
const BACKUP_PATH := "user://game_save.bak"
const BACKUP2_PATH := "user://game_save.bak2"
const CORRUPT_PATH := "user://game_save.corrupt.json"

@export var autosave_interval: float = 60.0
var autosave_enabled: bool = true

var _autosave_timer: Timer = null
var _is_saving: bool = false

# Saving is blocked until load_game() has run to the very end. Before that the
# in-memory state is just the defaults, and writing it would wipe the real save
# (e.g. closing the window or alt-tabbing while still on a menu). If loading
# aborts halfway because of a script error this stays false, protecting the file.
var _save_allowed: bool = false
var _blocked_warning_shown: bool = false

# Cache of last known-good buildings data.
# Used to prevent an invalid-state autosave from wiping the buildings list.
var _cached_buildings_data: Array = []

# True after the initial disk load has completed. On subsequent
# main_world._ready() calls (scene re-entry), we can keep the autoload
# resource state in memory instead of re-reading disk.
var _initial_load_done: bool = false

# Save data structure
var save_data: Dictionary = {
	"version": 1,
	"last_save_timestamp": 0,
	"buildings": [],
	"resources": {}
}

func _ready():
	_setup_autosave_timer()
	# Don't auto-quit on Android Back — we need to save first.
	get_tree().set_auto_accept_quit(false)
	# Android Back quits by default; we route it to the current scene instead.
	get_tree().quit_on_go_back = false

func _setup_autosave_timer():
	_autosave_timer = Timer.new()
	_autosave_timer.name = "AutosaveTimer"
	_autosave_timer.wait_time = autosave_interval
	_autosave_timer.one_shot = false
	_autosave_timer.autostart = true
	_autosave_timer.timeout.connect(_on_autosave_timeout)
	add_child(_autosave_timer)

func _on_autosave_timeout():
	if not autosave_enabled:
		return
	if _is_saving:
		return
	# [SCENE-SAFETY] Only save when we can write valid building data,
	# OR when at least resources can be saved. save_game() handles the
	# partial-write internally.
	save_game()

# ============================================
# VALIDITY GUARDS
# ============================================

func _can_save_buildings() -> bool:
	"""True only when the main world is loaded and its container is valid."""
	if not is_instance_valid(BuildingManager):
		return false
	if BuildingManager.buildings_container == null:
		return false
	if not is_instance_valid(BuildingManager.buildings_container):
		return false
	return true

# ============================================
# NOTIFICATIONS
# ============================================

func _notification(what: int):
	if what == NOTIFICATION_APPLICATION_PAUSED:
		if not _is_saving:
			save_game()

	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		if not _is_saving:
			save_game()

	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		# Deferred: the scene cannot be changed while a notification is propagating.
		_handle_back_request.call_deferred()

	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if not _is_saving:
			save_game()
		get_tree().quit()

## The current scene handles Back if it has handle_back_request() and returns
## true. Otherwise there is nothing left to close, so save and leave the game.
func _handle_back_request() -> void:
	var scene := get_tree().current_scene
	if scene and scene.has_method("handle_back_request") and scene.handle_back_request():
		return
	save_game()
	get_tree().quit()

# ============================================
# SAVE
# ============================================

func save_game():
	"""Save game state atomically. Resources always saved; buildings only
	if the main world is currently loaded (otherwise the cached last-known-good
	building data is preserved)."""
	if _is_saving:
		return
	if not _save_allowed:
		if not _blocked_warning_shown:
			push_warning("SaveManager: Not saving - the game has not finished loading, so this would overwrite your save with default data")
			_blocked_warning_shown = true
		return
	_is_saving = true

	save_data["version"] = 1
	save_data["last_save_timestamp"] = Time.get_unix_time_from_system()
	save_data["resources"] = ResourceManager.resources.duplicate()
	save_data["tokens"] = TokenManager.get_save_data()
	save_data["research"] = ResearchManager.get_save_data()

	if _can_save_buildings():
		var buildings_data := BuildingManager.get_save_data()
		var wall_data := WallManager.get_save_data()
		save_data["buildings"] = buildings_data
		save_data["wall_system"] = wall_data
		_cached_buildings_data = buildings_data
	else:
		# Main world not active (e.g., we're in a minigame scene).
		# Do NOT overwrite the buildings/wall data — keep the previous snapshot
		# so autosaves during minigame cannot wipe placed buildings.
		if save_data.has("buildings") and save_data["buildings"].is_empty():
			save_data["buildings"] = _cached_buildings_data
		# wall_system is left untouched.
		print("SaveManager: Main world inactive — preserving previous building data")

	var json_text := JSON.stringify(save_data, "\t")

	# Atomic write: temp file, verify, then rename.
	var temp_file := FileAccess.open(TEMP_SAVE_PATH, FileAccess.WRITE)
	if not temp_file:
		push_error("SaveManager: Could not open temp save file!")
		_is_saving = false
		return

	temp_file.store_string(json_text)
	temp_file.close()

	if not FileAccess.file_exists(TEMP_SAVE_PATH):
		push_error("SaveManager: Temp save file was not created!")
		_is_saving = false
		return

	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)

	var err := DirAccess.rename_absolute(TEMP_SAVE_PATH, SAVE_PATH)
	if err != OK:
		push_warning("SaveManager: Rename failed, falling back to copy")
		var src := FileAccess.open(TEMP_SAVE_PATH, FileAccess.READ)
		var dst := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		if src and dst:
			dst.store_string(src.get_as_text())
			dst.close()
			src.close()
			DirAccess.remove_absolute(TEMP_SAVE_PATH)
		else:
			push_error("SaveManager: Could not finalize save file!")
			_is_saving = false
			return

	print("SaveManager: Game saved at ", Time.get_datetime_string_from_system())
	_is_saving = false
	game_saved.emit()

# ============================================
# LOAD
# ============================================

func _is_valid_save_file(path: String) -> bool:
	"""True if the file exists and holds a complete JSON object."""
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return false
	var text := file.get_as_text()
	file.close()
	if text.is_empty():
		return false
	var json := JSON.new()
	if json.parse(text) != OK:
		return false
	return typeof(json.get_data()) == TYPE_DICTIONARY

func _promote_temp_save() -> void:
	"""Replace the main save with the (already validated) temp save."""
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)
	if DirAccess.rename_absolute(TEMP_SAVE_PATH, SAVE_PATH) == OK:
		return
	# Rename failed: copy instead so the validated data is not lost.
	var src := FileAccess.open(TEMP_SAVE_PATH, FileAccess.READ)
	var dst := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if src and dst:
		dst.store_string(src.get_as_text())
		dst.close()
		src.close()
		DirAccess.remove_absolute(TEMP_SAVE_PATH)
	else:
		push_error("SaveManager: Could not promote temp save file!")

## The parsed save at `path`, or {} if it is missing, unreadable or not a JSON object.
func _read_save_file(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return {}
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	if text.is_empty() or json.parse(text) != OK:
		return {}
	var data = json.get_data()
	return data if data is Dictionary else {}


## Keeps copies of the save as this session found it (two sessions deep).
func _snapshot_save_at_startup() -> void:
	if FileAccess.file_exists(BACKUP_PATH):
		DirAccess.copy_absolute(BACKUP_PATH, BACKUP2_PATH)
	DirAccess.copy_absolute(SAVE_PATH, BACKUP_PATH)


func load_game():
	"""Load game and calculate offline production."""

	# Nothing may be saved until this function has run to the end.
	_save_allowed = false
	_blocked_warning_shown = false

	# Recover interrupted write. The temp file is only trusted if it is a complete,
	# parseable save - a half-written one must never replace a good main save.
	if FileAccess.file_exists(TEMP_SAVE_PATH):
		if _is_valid_save_file(TEMP_SAVE_PATH):
			print("SaveManager: Complete temp save found - recovering...")
			_promote_temp_save()
		else:
			push_warning("SaveManager: Temp save is incomplete - discarding it, keeping main save")
			DirAccess.remove_absolute(TEMP_SAVE_PATH)

	var loaded: Dictionary = {}
	var loaded_from_main := false
	if FileAccess.file_exists(SAVE_PATH):
		loaded = _read_save_file(SAVE_PATH)
		loaded_from_main = not loaded.is_empty()
		if loaded.is_empty():
			# Damaged save: keep it for inspection, then fall back to the newest good backup.
			push_error("SaveManager: The save file is damaged - copy kept as %s, trying backups" % CORRUPT_PATH)
			DirAccess.copy_absolute(SAVE_PATH, CORRUPT_PATH)
			for backup_path in [BACKUP_PATH, BACKUP2_PATH]:
				loaded = _read_save_file(backup_path)
				if not loaded.is_empty():
					push_warning("SaveManager: Restored the game from " + backup_path)
					break

	if loaded.is_empty():
		print("SaveManager: No usable save found, starting fresh")
		_initial_load_done = true
		_save_allowed = true
		game_loaded.emit()
		return

	save_data = loaded

	# [SCENE-REENTRY] On second and subsequent main_world._ready() calls
	# (i.e., returning from a minigame), only rebuild building NODES.
	# Do NOT overwrite runtime resources - they may have been modified
	# during the minigame (rewards, costs) and the autoload state is
	# already the source of truth.
	if _initial_load_done:
		print("SaveManager: Scene re-entry - rebuilding building nodes only")
		if save_data.has("buildings"):
			BuildingManager.load_save_data(save_data["buildings"])
		if save_data.has("wall_system"):
			WallManager.load_save_data(save_data["wall_system"])
		_save_allowed = true
		game_loaded.emit()
		return

	_initial_load_done = true

	# Safety copy of the save exactly as this session found it.
	if loaded_from_main:
		_snapshot_save_at_startup()

	# Load resources.
	if save_data.has("resources"):
		for res_id in save_data["resources"]:
			# Resources that no longer exist (e.g. scrap before the economy rework) are dropped.
			if not ResourceManager.resource_definitions.has(res_id):
				continue
			# JSON has no int type: whole numbers come back as floats. Store ints.
			var amount = save_data["resources"][res_id]
			if typeof(amount) == TYPE_INT or typeof(amount) == TYPE_FLOAT:
				ResourceManager.resources[res_id] = int(amount)
		ResourceManager.resources_loaded.emit()

	# Load tokens first: research and construction measure their progress against them.
	if save_data.has("tokens"):
		TokenManager.load_save_data(save_data["tokens"])

	# Load research (what the player has unlocked).
	if save_data.has("research"):
		ResearchManager.load_save_data(save_data["research"])

	# Load buildings (recreates nodes).
	var saved_building_count := 0
	if save_data.has("buildings"):
		saved_building_count = save_data["buildings"].size()
		_cached_buildings_data = save_data["buildings"]
		BuildingManager.load_save_data(save_data["buildings"])

	# Load wall system.
	if save_data.has("wall_system"):
		WallManager.load_save_data(save_data["wall_system"])

	_calculate_offline_production()

	var created_count: int = BuildingManager.get_all_buildings().size()
	print("SaveManager: Game loaded - %d of %d saved buildings created, %d researched, %d tokens" % [
		created_count, saved_building_count, ResearchManager.researched.size(), TokenManager.tokens_total])

	# A save full of buildings that produced none means loading went wrong. Keep saving
	# blocked so the good file on disk is not overwritten with an empty world.
	if saved_building_count > 0 and created_count == 0:
		push_error("SaveManager: The save lists %d buildings but none could be created - saving stays blocked so the file is not overwritten. Check the errors above." % saved_building_count)
		game_loaded.emit()
		return

	_save_allowed = true
	game_loaded.emit()

# ============================================
# OFFLINE PRODUCTION (unchanged behaviour)
# ============================================

func _calculate_offline_production():
	if not save_data.has("last_save_timestamp"):
		return

	var last_timestamp: float = save_data["last_save_timestamp"]
	var current_timestamp: float = Time.get_unix_time_from_system()
	var seconds_away: float = current_timestamp - last_timestamp

	if seconds_away <= 0:
		return

	var max_offline_seconds := MAX_OFFLINE_HOURS * 3600.0
	seconds_away = min(seconds_away, max_offline_seconds)

	if seconds_away < 10:
		return

	# Buildings were just rebuilt from the save: make sure boosts/caps see them
	BuildingEffects.invalidate()

	var resources_gained: Dictionary = {}   # net change per resource, for the report
	var consumers: Array = []               # buildings that eat inputs (smelters), handled second

	for building in BuildingManager.get_all_buildings():
		if not is_instance_valid(building):
			continue

		var produces_resource := ""
		var production_amount := 0.0
		var production_interval := 1.0

		if "produces_resource" in building:
			produces_resource = building.produces_resource
		if "production_amount" in building:
			production_amount = float(building.production_amount)
		if "production_interval" in building:
			production_interval = building.production_interval

		if produces_resource == "" or production_amount <= 0:
			continue
		if "state" in building and building.state != Building.BuildingState.ACTIVE:
			continue

		# Irrigation towers, running generators and global bonuses
		if building is Building:
			production_amount *= BuildingEffects.get_production_multiplier(building)

		var ticks := floorf(seconds_away / production_interval)
		if ticks <= 0:
			continue

		var consumes: Dictionary = building.consumes if "consumes" in building else {}
		if not consumes.is_empty():
			consumers.append({"resource": produces_resource, "amount": production_amount,
				"ticks": ticks, "consumes": consumes})
			continue

		_add_offline_gain(resources_gained, produces_resource, int(floor(ticks * production_amount)))

	# Second pass: buildings that need inputs can only run as long as the inputs last
	# (mines above already added their ore, so smelters can use it).
	for consumer in consumers:
		var run_ticks: float = consumer["ticks"]
		for res_id in consumer["consumes"]:
			var per_tick: float = float(consumer["consumes"][res_id])
			if per_tick > 0:
				run_ticks = minf(run_ticks, floorf(ResourceManager.get_amount(res_id) / per_tick))
		# Output with a limit (population needs housing): don't burn inputs on output that won't fit
		var room := BuildingEffects.get_room(consumer["resource"])
		if room >= 0:
			run_ticks = minf(run_ticks, floorf(room / float(consumer["amount"])))
		if run_ticks <= 0:
			continue

		var spent: Dictionary = {}
		for res_id in consumer["consumes"]:
			spent[res_id] = int(round(float(consumer["consumes"][res_id]) * run_ticks))
		if not ResourceManager.spend(spent):
			continue
		for res_id in spent:
			_add_offline_gain(resources_gained, res_id, -int(spent[res_id]), false)
		_add_offline_gain(resources_gained, consumer["resource"], int(floor(run_ticks * float(consumer["amount"]))))

	# Report only what actually grew
	for res_id in resources_gained.keys():
		if resources_gained[res_id] <= 0:
			resources_gained.erase(res_id)

	if resources_gained.size() > 0:
		var hours_away := seconds_away / 3600.0
		offline_production_calculated.emit(resources_gained, seconds_away)
		print("SaveManager: You were away for ", snapped(hours_away, 0.1), " hours")

## Records a gain in the report and applies it to the stock straight away.
func _add_offline_gain(report: Dictionary, res_id: String, amount: int, apply: bool = true) -> void:
	if amount == 0:
		return
	report[res_id] = int(report.get(res_id, 0)) + amount
	if apply:
		ResourceManager.add_amount(res_id, amount)
		print("SaveManager: Offline production - ", res_id, ": +", amount)

# ============================================
# UTILITY
# ============================================

func get_time_since_last_save() -> float:
	if not save_data.has("last_save_timestamp"):
		return 0.0
	return Time.get_unix_time_from_system() - save_data["last_save_timestamp"]

func delete_save():
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)
		print("SaveManager: Save deleted")
	if FileAccess.file_exists(TEMP_SAVE_PATH):
		DirAccess.remove_absolute(TEMP_SAVE_PATH)
	for extra_path in [BACKUP_PATH, BACKUP2_PATH, CORRUPT_PATH]:
		if FileAccess.file_exists(extra_path):
			DirAccess.remove_absolute(extra_path)
	# Reset session state so the next load is a fresh, full load.
	_save_allowed = false
	_initial_load_done = false
	_cached_buildings_data = []
	# Research and minigame upgrades are part of the same progress: start over too.
	TokenManager.reset_tokens()
	ResearchManager.reset_research()
	UpgradeManager.reset_upgrades()

func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)

func force_save():
	save_game()

func set_autosave_enabled(enabled: bool):
	autosave_enabled = enabled
	if _autosave_timer:
		if enabled:
			_autosave_timer.start(autosave_interval)
		else:
			_autosave_timer.stop()

func set_autosave_interval(seconds: float):
	autosave_interval = max(10.0, seconds)
	if _autosave_timer:
		_autosave_timer.wait_time = autosave_interval
