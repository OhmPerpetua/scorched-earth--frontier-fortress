extends Camera3D

@export_group("Height limits")
## Lowest the camera can go (keep it above your tallest building and the ground).
@export var min_height: float = 5.0
## Highest the camera can go (higher shows more of the map edges).
@export var max_height: float = 30.0

@export_group("Map bounds")
## Centre of the allowed square (world X, Z).
@export var bounds_center: Vector2 = Vector2.ZERO
## Half the side of the square. The point the camera looks at can never leave it.
@export var bounds_half_size: float = 110.0
## Width of the zone inside the edge where the camera starts pushing back.
@export var soft_margin: float = 25.0
## How hard it pulls back, in world units per second, at the very edge.
@export var return_speed: float = 40.0
## How much dragging outward is slowed at the edge (0 = not at all, 1 = fully blocked).
@export_range(0.0, 1.0) var drag_resistance: float = 0.9

var drag_active := false
var last_pos := Vector2.ZERO
var drag_speed := 0.05
var zoom_speed := 2.0  # Adjust this to control zoom sensitivity
## World units moved per 1.0 change of the pinch factor (e.g. spreading to 2x).
@export var pinch_zoom_strength: float = 20.0

# Fingers currently on the screen, so a pinch does not also drag the camera.
var _touches := {}
## Set while a building ghost is being dragged: the camera must stay still.
var drag_locked := false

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
# Tracked in _input so a finger lifted over the UI is not missed.
func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = true
		else:
			_touches.erase(event.index)


func _unhandled_input(event: InputEvent) -> void:
	# Two or more fingers = pinch: no dragging (including the emulated mouse).
	if _touches.size() >= 2 and (event is InputEventMouseMotion or event is InputEventScreenDrag):
		return

	if drag_locked and (event is InputEventMouseMotion or event is InputEventScreenDrag):
		return

	# --- DRAG (mysz) ---
	# A finger also produces emulated mouse motion; it is handled below as a screen drag,
	# so only a real mouse may move the camera here.
	if event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION \
			and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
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
	move = _apply_edge_resistance(move)
	global_translate(move)
	_clamp_to_bounds()

func _zoom(event: InputEvent) -> void:
	# Don't zoom if UI scroll is active
	if zoom_blocked:
		return
	
	#Znajdź przud kamery
	var forward = -global_transform.basis.z
	
	# Zoom kółkiem myszki
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_zoom_by(forward * zoom_speed)  # Move forward (zoom in)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_zoom_by(-forward * zoom_speed)  # Move backward (zoom out)
	
	# Zoom mobilny
	if event is InputEventMagnifyGesture:
		# factor > 1: fingers apart (zoom in), factor < 1: pinch (zoom out)
		_zoom_by(forward * (event.factor - 1.0) * pinch_zoom_strength)


# ============================================
# LIMITS: height and map bounds
# ============================================

## Zoom step that stops exactly at the height limits (keeps the direction, no sliding sideways).
func _zoom_by(step: Vector3) -> void:
	var new_y := global_position.y + step.y
	var limited_y := clampf(new_y, min_height, max_height)
	if not is_equal_approx(new_y, limited_y) and absf(step.y) > 0.0001:
		step *= clampf((limited_y - global_position.y) / step.y, 0.0, 1.0)
	global_translate(step)


## The point on the ground (y = 0) at the centre of the screen. The bounds apply to this
## point, so they behave the same at every zoom level.
func _get_focus() -> Vector3:
	var forward := -global_transform.basis.z
	if forward.y > -0.01:
		return global_position
	return global_position + forward * (-global_position.y / forward.y)


func _get_focus_offset() -> Vector3:
	return _get_focus() - Vector3(bounds_center.x, 0.0, bounds_center.y)


## 0 = free, 1 = at the edge of the square.
func _edge_ratio(offset: float) -> float:
	var start := maxf(bounds_half_size - soft_margin, 0.0)
	return clampf((absf(offset) - start) / maxf(soft_margin, 0.001), 0.0, 1.0)


## Dragging towards the edge gets harder the closer you are.
func _apply_edge_resistance(move: Vector3) -> Vector3:
	var offset := _get_focus_offset()
	if offset.x * move.x > 0.0:
		move.x *= 1.0 - _edge_ratio(offset.x) * drag_resistance
	if offset.z * move.z > 0.0:
		move.z *= 1.0 - _edge_ratio(offset.z) * drag_resistance
	return move


## The camera pulls itself back in, harder the closer it is to the edge.
func _process(delta: float) -> void:
	var offset := _get_focus_offset()
	var pull := Vector3.ZERO
	var ratio_x := _edge_ratio(offset.x)
	var ratio_z := _edge_ratio(offset.z)
	if ratio_x > 0.0:
		pull.x = -signf(offset.x) * ratio_x * ratio_x * return_speed * delta
	if ratio_z > 0.0:
		pull.z = -signf(offset.z) * ratio_z * ratio_z * return_speed * delta
	if pull != Vector3.ZERO:
		global_translate(pull)
	_clamp_to_bounds()


## Last line of defence: the focus point can never be outside the square.
func _clamp_to_bounds() -> void:
	var offset := _get_focus_offset()
	var fix := Vector3(
		clampf(offset.x, -bounds_half_size, bounds_half_size) - offset.x,
		0.0,
		clampf(offset.z, -bounds_half_size, bounds_half_size) - offset.z)
	if fix != Vector3.ZERO:
		global_translate(fix)
