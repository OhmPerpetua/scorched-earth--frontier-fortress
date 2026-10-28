extends Camera3D

var drag_active := false
var last_pos := Vector2.ZERO
var drag_speed := 0.05
var zoom_speed := 2.0  # Adjust this to control zoom sensitivity

# Block zoom when UI scroll is active
var zoom_blocked := false

# [FIX] Referencja do UI controllera - używana do sprawdzania czy mysz jest nad UI
var ui_controller: Node = null

func _ready():
	# Connect to UI controller signal if it exists
	_connect_to_ui_controller()

func _connect_to_ui_controller():
	# Try to find the GameUIController and connect to its signal
	await get_tree().process_frame  # Wait for scene to be ready
	ui_controller = get_tree().get_first_node_in_group("ui_controller")
	if ui_controller and ui_controller.has_signal("ui_scroll_active"):
		ui_controller.ui_scroll_active.connect(_on_ui_scroll_active)
	else:
		# Alternative: try to find by node name in parent
		var parent = get_parent()
		if parent:
			var ui = parent.get_node_or_null("GameUIController")
			if ui and ui.has_signal("ui_scroll_active"):
				ui_controller = ui
				ui.ui_scroll_active.connect(_on_ui_scroll_active)

func _on_ui_scroll_active(is_active: bool):
	zoom_blocked = is_active

# [FIX] Sprawdza, czy mysz/touch jest aktualnie nad jakimkolwiek UI.
# Najpierw szybki hint z sygnału (zoom_blocked), potem dokładne sprawdzenie
# przez is_mouse_over_ui() z kontrolera UI. Dzięki temu działa nawet, jeśli
# sygnał ui_scroll_active z jakiegoś powodu nie poleciał.
func _is_mouse_over_ui() -> bool:
	if zoom_blocked:
		return true
	if ui_controller and ui_controller.has_method("is_mouse_over_ui"):
		return ui_controller.is_mouse_over_ui()
	return false

# [FIX] Zmienione z _input na _unhandled_input.
# _unhandled_input odpala się PO GUI, więc eventy skonsumowane przez UI
# (set_input_as_handled) już tu nie trafią. Dodatkowo sprawdzamy
# _is_mouse_over_ui() jako drugą linię obrony - na wypadek gdyby UI nie
# skonsumowało motion eventu (np. scroll inventory).
func _unhandled_input(event: InputEvent) -> void:
	# --- DRAG (mysz) ---
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		if _is_mouse_over_ui():
			return
		_move(event.relative)
	
	# --- DRAG (touch) ---
	elif event is InputEventScreenDrag:
		if _is_mouse_over_ui():
			return
		_move(event.relative)
	
	# --- ZOOM (mysz) ---
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if _is_mouse_over_ui():
				return
			_zoom(event)
			get_viewport().set_input_as_handled()
	
	# --- ZOOM (pinch gesture - mobile) ---
	elif event is InputEventMagnifyGesture:
		if _is_mouse_over_ui():
			return
		_zoom(event)
		get_viewport().set_input_as_handled()

func _move(delta: Vector2) -> void:
	# Przeciąganie myszki
	# wektory kierunku kamery
	var right = global_transform.basis.x
	var forward = -global_transform.basis.z
	# ignorujemy komponent Y (żeby kamera nie wchodziła pod/ponad plan)
	right.y = 0
	forward.y = 0
	right = right.normalized()
	forward = forward.normalized()
	# ruch: delta.x → przesunięcie w prawo, delta.y → przesunięcie w przód
	var move = (-delta.x * drag_speed) * right + (delta.y * drag_speed) * forward
	global_translate(move)

func _zoom(event: InputEvent) -> void:
	# Don't zoom if UI scroll is active
	if zoom_blocked:
		return
	
	#Znajdź przud kamery
	var forward = -global_transform.basis.z
	
	# Zoom kółkiem myszki
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			global_translate(forward * zoom_speed)  # Move forward (zoom in)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			global_translate(-forward * zoom_speed)  # Move backward (zoom out)
	
	# Zoom mobilny
	if event is InputEventMagnifyGesture:
		global_translate(forward * event.factor * zoom_speed)
