extends Node

# SaveManager - Handles game save/load and offline production
# Add to Project > Project Settings > Autoload as "SaveManager"

signal game_saved()
signal game_loaded()
signal offline_production_calculated(resources_gained: Dictionary, time_away: float)

const SAVE_PATH := "user://game_save.json"
const TEMP_SAVE_PATH := "user://game_save.tmp"
const MAX_OFFLINE_HOURS := 24.0  # Maximum hours of offline production (prevent abuse)

# 60s to rozsądny kompromis: nie pisze za często na dysk, a max 60s postępu
# zostanie utracone, jeśli system zabije aplikację bez ostrzeżenia.
@export var autosave_interval: float = 60.0

# [MOBILE-FIX] Czy autosave jest aktywny (można wyłączyć w menu opcji)
var autosave_enabled: bool = true

# [MOBILE-FIX] Timer do autosave
var _autosave_timer: Timer = null

# [MOBILE-FIX] Flaga blokująca zapis, gdy gra jest w trakcie zapisu
var _is_saving: bool = false

# Save data structure
var save_data: Dictionary = {
	"version": 1,
	"last_save_timestamp": 0,
	"buildings": [],
	"resources": {}
}

func _ready():
	# [MOBILE-FIX] Skonfiguruj Timer autosave
	_setup_autosave_timer()
	
	# [MOBILE-FIX] WAŻNE: Wyłącz automatyczne wyjście przy NOTIFICATION_WM_GO_BACK_REQUEST.
	# Dzięki temu możemy zapisać grę ZANIM system ją zamknie.
	# Bez tego Godot domyślnie kończy działanie przyciskiem Back na Androidzie.
	get_tree().set_auto_accept_quit(false)
	
	# Wczytaj ustawienie autosave (opcjonalnie, jeśli masz system opcji)
	# autosave_enabled = _load_autosave_setting()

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
	# [MOBILE-FIX] Zapisuj tylko jeśli BuildingManager jest gotowy
	if not BuildingManager or not BuildingManager.has_method("get_save_data"):
		return
	print("SaveManager: Autosave triggered")
	save_game()

# ============================================
# NOTIFICATIONS - Mobile-safe saving
# ============================================

func _notification(what: int):
	# [MOBILE-FIX] Android/iOS: zapisuj gdy aplikacja wychodzi w tło.
	# To jest GŁÓWNY punkt zapisu na mobile. Nawet jeśli system zabije
	# aplikację później, mamy świeży save.
	if what == NOTIFICATION_APPLICATION_PAUSED:
		print("SaveManager: App paused - saving...")
		if not _is_saving:
			save_game()
	
	# [MOBILE-FIX] Dodatkowe zabezpieczenie: focus out (np. gdy gracz
	# przełącza się na inne okno na tablecie w trybie multi-window).
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		if not _is_saving:
			save_game()
	
	# [MOBILE-FIX] Android: przycisk Back. Domyślnie Godot zamyka aplikację,
	# ale my wyłączyliśmy auto_accept_quit, więc musimy sami zadbać o save
	# i ostatecznie o quit.
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		print("SaveManager: Back button pressed - saving and quitting...")
		if not _is_saving:
			save_game()
		# Po zapisie zamykamy aplikację
		get_tree().quit()
	
	# Desktop: klasyczny close request (X w oknie)
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		print("SaveManager: WM close request - saving...")
		if not _is_saving:
			save_game()
		get_tree().quit()

# ============================================
# SAVE GAME - Atomic write
# ============================================

func save_game():
	"""Save entire game state using atomic write (temp file + rename)"""
	if _is_saving:
		return
	_is_saving = true
	
	save_data["version"] = 1
	save_data["last_save_timestamp"] = Time.get_unix_time_from_system()
	
	# Save resources
	save_data["resources"] = ResourceManager.resources.duplicate()
	
	# Save buildings
	save_data["buildings"] = BuildingManager.get_save_data()
	
	# Save wall system state
	save_data["wall_system"] = WallManager.get_save_data()
	
	# [MOBILE-FIX] Atomic write: najpierw zapisujemy do pliku tymczasowego,
	# potem podmieniamy. Dzięki temu jeśli proces zostanie zabity w trakcie
	# zapisu, stary save pozostaje nietknięty.
	var json_text = JSON.stringify(save_data, "\t")
	
	# Krok 1: zapis do pliku tymczasowego
	var temp_file = FileAccess.open(TEMP_SAVE_PATH, FileAccess.WRITE)
	if not temp_file:
		push_error("SaveManager: Could not open temp save file!")
		_is_saving = false
		return
	
	temp_file.store_string(json_text)
	temp_file.close()
	
	# Krok 2: weryfikacja, że plik tymczasowy istnieje i ma sens
	if not FileAccess.file_exists(TEMP_SAVE_PATH):
		push_error("SaveManager: Temp save file was not created!")
		_is_saving = false
		return
	
	# Krok 3: usuń stary save i przemianuj temp na właściwy
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)
	
	var err = DirAccess.rename_absolute(TEMP_SAVE_PATH, SAVE_PATH)
	if err != OK:
		# Fallback: jeśli rename się nie uda, kopiujemy przez odczyt/zapis
		push_warning("SaveManager: Rename failed, falling back to copy")
		var src = FileAccess.open(TEMP_SAVE_PATH, FileAccess.READ)
		var dst = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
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
# LOAD GAME
# ============================================

func load_game():
	"""Load game and calculate offline production"""
	# [MOBILE-FIX] Jeśli istnieje plik tymczasowy (np. proces został zabity
	# w trakcie zapisu), spróbuj go najpierw odzyskać.
	if FileAccess.file_exists(TEMP_SAVE_PATH):
		print("SaveManager: Temp save file found - recovering...")
		if FileAccess.file_exists(SAVE_PATH):
			DirAccess.remove_absolute(SAVE_PATH)
		DirAccess.rename_absolute(TEMP_SAVE_PATH, SAVE_PATH)
	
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
# OFFLINE PRODUCTION (bez zmian)
# ============================================

func _calculate_offline_production():
	"""Calculate resources earned while game was closed"""
	if not save_data.has("last_save_timestamp"):
		return
	
	var last_timestamp: float = save_data["last_save_timestamp"]
	var current_timestamp: float = Time.get_unix_time_from_system()
	var seconds_away: float = current_timestamp - last_timestamp
	
	if seconds_away <= 0:
		return
	
	var max_offline_seconds = MAX_OFFLINE_HOURS * 3600.0
	seconds_away = min(seconds_away, max_offline_seconds)
	
	if seconds_away < 10:
		return
	
	var resources_gained: Dictionary = {}
	
	var buildings = BuildingManager.get_all_buildings()
	for building in buildings:
		if not is_instance_valid(building):
			continue
		
		var produces_resource = ""
		var production_amount = 0
		var production_interval = 1.0
		
		if "produces_resource" in building:
			produces_resource = building.produces_resource
		if "production_amount" in building:
			production_amount = building.production_amount
		if "production_interval" in building:
			production_interval = building.production_interval
		
		if produces_resource == "" or production_amount <= 0:
			continue
		if "state" in building and building.state != Building.BuildingState.ACTIVE:
			continue
		
		var ticks = floor(seconds_away / production_interval)
		var total_produced = int(ticks * production_amount)
		
		if total_produced > 0:
			if not resources_gained.has(produces_resource):
				resources_gained[produces_resource] = 0
			resources_gained[produces_resource] += total_produced
	
	for res_id in resources_gained.keys():
		var amount = resources_gained[res_id]
		ResourceManager.add_amount(res_id, amount)
		print("SaveManager: Offline production - ", res_id, ": +", amount)
	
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
	if FileAccess.file_exists(TEMP_SAVE_PATH):
		DirAccess.remove_absolute(TEMP_SAVE_PATH)

func has_save() -> bool:
	"""Check if save file exists"""
	return FileAccess.file_exists(SAVE_PATH)

func force_save():
	"""Force an immediate save (call from menu, etc)"""
	save_game()

# [MOBILE-FIX] Publiczne API do sterowania autosave z menu opcji
func set_autosave_enabled(enabled: bool):
	autosave_enabled = enabled
	if _autosave_timer:
		if enabled:
			_autosave_timer.start(autosave_interval)
		else:
			_autosave_timer.stop()

func set_autosave_interval(seconds: float):
	autosave_interval = max(10.0, seconds)  # Minimum 10s, żeby nie zabić wydajności
	if _autosave_timer:
		_autosave_timer.wait_time = autosave_interval