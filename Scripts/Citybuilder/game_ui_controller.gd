extends CanvasLayer

# ============================================================================
# Main Game UI Controller (scene-based version)
#
# All layout lives in game_ui.tscn (anchors, containers, theme). This script
# only wires up behaviour: signals, slide animations, resource/building data.
# Edit the look in the editor, not here.
#
# Public API and signals are the same as the old controller.
# ============================================================================

signal building_selected(building_type: String)
signal building_cancelled
signal resource_updated(resource_name: String, amount: int)
signal building_move_requested(building: Node3D)
signal building_destroy_confirmed(building: Node3D)
signal building_deselected()
## Emitted when the mouse enters/leaves a scrollable UI area (camera should block zoom).
signal ui_scroll_active(is_active: bool)

enum UIState { MAIN, BUILDING_MODE, BUILDING_SELECTED }
enum SlideDirection { LEFT, RIGHT, TOP, BOTTOM }

@export_group("Scaling")
## Scale the whole UI to the window (UI is laid out for reference_size).
@export var auto_scale: bool = true
@export var reference_size: Vector2 = Vector2(1920, 1080)
@export var min_ui_scale: float = 0.5
@export var max_ui_scale: float = 3.0

@export_group("Animation")
@export var slide_duration: float = 0.3
@export var button_hover_scale: float = 1.08

@export_group("Inventory")
@export var inventory_columns: int = 3

@export_group("Tooltip")
@export var tooltip_offset: Vector2 = Vector2(15, 15)
@export var touch_hold_threshold: float = 0.5

@export_group("Minigames")
## One scene path per button in the Deployment menu (in order). Empty = button disabled.
@export var minigame_scenes: Array[String] = ["res://Scenes/Minigame 1/Minigame1.tscn"]

# ---------------------------------------------------------------------------
# Node references (all defined in the .tscn with "Access as Unique Name")
# ---------------------------------------------------------------------------
@onready var ui_root: Control = %UIRoot
@onready var templates: Control = %Templates

# Panels / slide-able elements
@onready var resource_bar: Control = %ResourceBar
@onready var settings_button: Button = %SettingsButton
@onready var inventory_panel: Control = %InventoryPanel
@onready var button_bar: Control = %ButtonBar
@onready var build_bar: Control = %BuildBar
@onready var cancel_button: Button = %CancelButton
@onready var build_info_panel: Control = %BuildInfo
@onready var building_selection_panel: Control = %BuildingSelection
@onready var settings_menu: Control = %SettingsMenu
@onready var research_menu: Control = %ResearchMenu
@onready var deployment_menu: Control = %DeploymentMenu
@onready var confirm_dialog: Control = %ConfirmDialog
@onready var dimmer: Control = %Dimmer

# Main buttons
@onready var build_button: Button = %BuildButton
@onready var research_button: Button = %ResearchButton
@onready var deployment_button: Button = %DeploymentButton

# Containers filled with data
@onready var resource_list: Container = %ResourceList
@onready var inventory_scroll: ScrollContainer = %InventoryScroll
@onready var inventory_content: Container = %InventoryContent
@onready var build_scroll: ScrollContainer = %BuildScroll
@onready var building_list: Container = %BuildingList
@onready var minigame_list: Container = %MinigameList

# Build info panel
@onready var build_info_name: Label = %BuildInfoName
@onready var build_info_desc: Label = %BuildInfoDesc
@onready var build_info_cost: Label = %BuildInfoCost

# Building selection panel
@onready var building_name_label: Label = %BuildingNameLabel
@onready var level_label: Label = %LevelLabel
@onready var production_label: Label = %ProductionLabel
@onready var upgrade_cost_label: Label = %UpgradeCostLabel
@onready var upgrade_button: Button = %UpgradeButton
@onready var move_button: Button = %MoveButton
@onready var destroy_button: Button = %DestroyButton
@onready var confirm_cancel_button: Button = %ConfirmCancelButton
@onready var confirm_ok_button: Button = %ConfirmOkButton

# Settings
@onready var volume_slider: HSlider = %VolumeSlider

# Tooltip
@onready var tooltip: Control = %Tooltip
@onready var tooltip_title: Label = %TooltipTitle
@onready var tooltip_desc: Label = %TooltipDesc
@onready var tooltip_cost: Label = %TooltipCost
@onready var touch_hold_timer: Timer = %TouchHoldTimer

# Templates (hidden nodes in the scene that get duplicated for dynamic content)
@onready var tpl_resource_item: Control = %ResourceItemTemplate
@onready var tpl_inventory_item: Control = %InventoryItemTemplate
@onready var tpl_category_header: Label = %CategoryHeaderTemplate
@onready var tpl_category_grid: GridContainer = %CategoryGridTemplate
@onready var tpl_building_button: Button = %BuildingButtonTemplate

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------
var current_state: UIState = UIState.MAIN
var ui_scale: float = 1.0
var selected_building: String = ""
var selected_placed_building: Node3D = null
var awaiting_destroy_confirm: bool = false
var mouse_over_scrollable: bool = false

var panels: Dictionary = {}            # key -> {node, dir, rest, amount, shown, tween}
var _bar_labels: Dictionary = {}       # resource id -> Label (top bar)
var _inv_labels: Dictionary = {}       # resource id -> Label (inventory)
var _building_buttons: Dictionary = {} # building id -> Button
var _hold_tooltip_shown: bool = false


func _ready() -> void:
	add_to_group("ui_controller")

	templates.visible = false
	tooltip.visible = false
	dimmer.visible = false

	_register_panels()
	_connect_static_buttons()

	_build_resource_bar()
	_build_inventory()
	_build_building_bar()
	_setup_minigame_buttons()

	# Hover effect on every static button (dynamic ones get it when created)
	for b in ui_root.find_children("*", "Button", true, false):
		if not templates.is_ancestor_of(b):
			_setup_hover(b as Button)

	# Misc wiring
	touch_hold_timer.wait_time = touch_hold_threshold
	touch_hold_timer.one_shot = true
	touch_hold_timer.timeout.connect(_on_touch_hold_timeout)

	build_scroll.gui_input.connect(_on_build_scroll_input)
	resource_bar.gui_input.connect(_on_resource_bar_gui_input)
	_set_ignore_mouse_recursive(resource_bar)

	volume_slider.value = db_to_linear(AudioServer.get_bus_volume_db(0))
	volume_slider.value_changed.connect(func(v: float): AudioServer.set_bus_volume_db(0, linear_to_db(v)))

	ResourceManager.resource_changed.connect(_on_resource_changed)
	ResourceManager.resources_loaded.connect(_on_resources_loaded)

	get_viewport().size_changed.connect(_update_ui_transform)
	_update_ui_transform()

	_show_main_ui(false)


# ============================================
# SCALING
# ============================================

func _update_ui_transform() -> void:
	var vp: Vector2 = get_viewport().get_visible_rect().size
	if vp.x <= 0.0 or vp.y <= 0.0:
		return
	if auto_scale:
		ui_scale = clampf(minf(vp.x / reference_size.x, vp.y / reference_size.y), min_ui_scale, max_ui_scale)
	else:
		ui_scale = 1.0
	# Scale the root and enlarge it by the inverse, so anchored children always
	# fill the whole window (no letterboxing).
	ui_root.scale = Vector2(ui_scale, ui_scale)
	ui_root.position = Vector2.ZERO
	ui_root.size = vp / ui_scale


# ============================================
# PANEL REGISTRATION + SLIDE ANIMATION
# ============================================
# Panels are positioned in the editor. The script remembers their authored
# offsets ("rest") and slides them off-screen in the given direction.

func _register_panels() -> void:
	_register_panel("resource_bar", resource_bar, SlideDirection.TOP)
	_register_panel("inventory", inventory_panel, SlideDirection.TOP)
	_register_panel("button_bar", button_bar, SlideDirection.BOTTOM)
	_register_panel("settings_btn", settings_button, SlideDirection.RIGHT)
	_register_panel("build_bar", build_bar, SlideDirection.BOTTOM)
	_register_panel("cancel_btn", cancel_button, SlideDirection.RIGHT)
	_register_panel("build_info", build_info_panel, SlideDirection.LEFT)
	_register_panel("settings_menu", settings_menu, SlideDirection.RIGHT)
	_register_panel("research_menu", research_menu, SlideDirection.TOP)
	_register_panel("deployment_menu", deployment_menu, SlideDirection.BOTTOM)
	_register_panel("building_selection", building_selection_panel, SlideDirection.LEFT)
	_register_panel("confirm_dialog", confirm_dialog, SlideDirection.TOP)

	# Every panel can have a button called "CloseButton" - hook them up automatically.
	for key in panels.keys():
		var node: Control = panels[key]["node"]
		var close_btn := node.find_child("CloseButton", true, false) as Button
		if close_btn == null:
			continue
		if key == "building_selection":
			close_btn.pressed.connect(_deselect_building)
		else:
			close_btn.pressed.connect(_hide_panel.bind(key))


func _register_panel(key: String, node: Control, dir: SlideDirection) -> void:
	panels[key] = {
		"node": node,
		"dir": dir,
		"rest": Vector4(node.offset_left, node.offset_top, node.offset_right, node.offset_bottom),
		"amount": 0.0,   # 0 = shown, 1 = hidden
		"shown": true,
		"tween": null,
	}


func _slide_vector(dir: int) -> Vector2:
	var s: Vector2 = ui_root.size
	match dir:
		SlideDirection.LEFT:
			return Vector2(-s.x, 0)
		SlideDirection.RIGHT:
			return Vector2(s.x, 0)
		SlideDirection.TOP:
			return Vector2(0, -s.y)
		_:
			return Vector2(0, s.y)


# amount: 0.0 = fully shown, 1.0 = fully hidden (bound arg `key` comes last)
func _apply_slide(amount: float, key: String) -> void:
	var p: Dictionary = panels[key]
	var node: Control = p["node"]
	var rest: Vector4 = p["rest"]
	var d: Vector2 = _slide_vector(p["dir"]) * amount
	node.offset_left = rest.x + d.x
	node.offset_top = rest.y + d.y
	node.offset_right = rest.z + d.x
	node.offset_bottom = rest.w + d.y
	p["amount"] = amount


func _set_panel_shown(key: String, shown: bool, animated: bool = true) -> void:
	if not panels.has(key):
		return
	var p: Dictionary = panels[key]
	if animated and p["shown"] == shown:
		return

	var old_tween = p["tween"]
	if old_tween is Tween and old_tween.is_valid():
		old_tween.kill()

	var node: Control = p["node"]
	p["shown"] = shown
	if key == "confirm_dialog":
		dimmer.visible = shown

	var target: float = 0.0 if shown else 1.0
	if shown:
		node.visible = true

	if not animated:
		_apply_slide(target, key)
		node.visible = shown
		return

	var tween := create_tween()
	tween.set_ease(Tween.EASE_OUT if shown else Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
	tween.tween_method(_apply_slide.bind(key), float(p["amount"]), target, slide_duration)
	if not shown:
		tween.tween_callback(func():
			if not panels[key]["shown"]:
				node.visible = false
		)
	p["tween"] = tween


func _show_panel(key: String) -> void:
	_set_panel_shown(key, true)


func _hide_panel(key: String) -> void:
	_set_panel_shown(key, false)


func _toggle_panel(key: String) -> void:
	if panels.has(key):
		_set_panel_shown(key, not panels[key]["shown"])


func _set_panels(shown: Array, hidden: Array, animated: bool) -> void:
	for key in hidden:
		_set_panel_shown(key, false, animated)
	for key in shown:
		_set_panel_shown(key, true, animated)


# ============================================
# STATIC BUTTON WIRING
# ============================================

func _connect_static_buttons() -> void:
	build_button.pressed.connect(_on_main_button_pressed.bind("build"))
	research_button.pressed.connect(_on_main_button_pressed.bind("research"))
	deployment_button.pressed.connect(_on_main_button_pressed.bind("deployment"))
	settings_button.pressed.connect(_toggle_panel.bind("settings_menu"))
	cancel_button.pressed.connect(_on_cancel_building)

	upgrade_button.pressed.connect(_on_upgrade_building)
	upgrade_button.mouse_entered.connect(_show_upgrade_tooltip_content)
	upgrade_button.mouse_exited.connect(hide_tooltip)
	upgrade_button.button_down.connect(_on_upgrade_button_down)
	upgrade_button.button_up.connect(_on_upgrade_button_up)

	move_button.pressed.connect(_on_move_building)
	destroy_button.pressed.connect(_on_destroy_building_request)
	confirm_cancel_button.pressed.connect(_on_destroy_cancel)
	confirm_ok_button.pressed.connect(_on_destroy_confirm)


func _on_main_button_pressed(button_name: String) -> void:
	match button_name:
		"build":
			_show_building_ui()
		"research":
			_toggle_panel("research_menu")
		"deployment":
			_toggle_panel("deployment_menu")


func _setup_hover(btn: Button) -> void:
	# Guarded so a button can't be hooked twice (building buttons are hooked when
	# created AND picked up again by the static-button loop in _ready).
	var on_enter := _on_button_hover.bind(btn, true)
	var on_exit := _on_button_hover.bind(btn, false)
	if not btn.mouse_entered.is_connected(on_enter):
		btn.mouse_entered.connect(on_enter)
	if not btn.mouse_exited.is_connected(on_exit):
		btn.mouse_exited.connect(on_exit)


func _on_button_hover(btn: Button, hovering: bool) -> void:
	if not is_instance_valid(btn):
		return
	if btn.disabled:
		hovering = false
	btn.pivot_offset = btn.size / 2.0
	if btn.has_meta("hover_tween"):
		var old = btn.get_meta("hover_tween")
		if old is Tween and old.is_valid():
			old.kill()
	var target := Vector2.ONE * (button_hover_scale if hovering else 1.0)
	var tween := create_tween()
	tween.tween_property(btn, "scale", target, 0.1)
	btn.set_meta("hover_tween", tween)


func _on_resource_bar_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		get_viewport().set_input_as_handled()
		_toggle_panel("inventory")


func _on_build_scroll_input(event: InputEvent) -> void:
	# Mouse wheel scrolls the build bar horizontally
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			build_scroll.scroll_horizontal -= 90
			build_scroll.accept_event()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			build_scroll.scroll_horizontal += 90
			build_scroll.accept_event()


# ============================================
# DYNAMIC CONTENT (built from the templates in the scene)
# ============================================

func _build_resource_bar() -> void:
	_clear_children(resource_list)
	_bar_labels.clear()
	for res_name in ResourceManager.get_resources_for_bar():
		var item := tpl_resource_item.duplicate() as Control
		item.name = str(res_name) + "_display"
		var color: Color = ResourceManager.get_color(res_name)
		_apply_icon(item.get_node("Icon") as TextureRect, res_name, color)
		var label := item.get_node("AmountLabel") as Label
		label.text = str(ResourceManager.get_amount(res_name))
		label.add_theme_color_override("font_color", color)
		_bar_labels[res_name] = label
		resource_list.add_child(item)
		_set_ignore_mouse_recursive(item)


func _build_inventory() -> void:
	_clear_children(inventory_content)
	_inv_labels.clear()

	for category_id in ResourceManager.get_all_categories():
		var category_resources: Array = ResourceManager.get_resources_by_category(category_id)
		if category_resources.is_empty():
			continue

		var header := tpl_category_header.duplicate() as Label
		header.text = "── " + ResourceManager.get_category_name(category_id) + " ──"
		inventory_content.add_child(header)

		var grid := tpl_category_grid.duplicate() as GridContainer
		grid.columns = inventory_columns
		inventory_content.add_child(grid)

		for res_name in category_resources:
			var item := tpl_inventory_item.duplicate() as Control
			item.name = str(res_name) + "_inventory_item"
			var color: Color = ResourceManager.get_color(res_name)
			var res_def: Dictionary = ResourceManager.get_definition(res_name)
			_apply_icon(item.get_node("HBox/Icon") as TextureRect, res_name, color)
			var name_label := item.get_node("HBox/Info/NameLabel") as Label
			name_label.text = res_def.get("name", str(res_name).capitalize())
			name_label.add_theme_color_override("font_color", color)
			var amount_label := item.get_node("HBox/Info/AmountLabel") as Label
			amount_label.text = str(ResourceManager.get_amount(res_name))
			_inv_labels[res_name] = amount_label
			grid.add_child(item)

	# Items must not eat the mouse, otherwise wheel/hover over the ScrollContainer breaks
	_set_ignore_mouse_recursive(inventory_content)


func _build_building_bar() -> void:
	_clear_children(building_list)
	_building_buttons.clear()
	for building_id in BuildingManager.get_all_building_ids():
		var def: Dictionary = BuildingManager.get_building_definition(building_id)
		var btn := tpl_building_button.duplicate() as Button
		btn.name = "Building_" + str(building_id)
		btn.text = "%s\n%s" % [def.get("name", str(building_id).capitalize()), _format_cost(def.get("cost", {}))]
		btn.pressed.connect(_on_building_button_pressed.bind(building_id))
		building_list.add_child(btn)
		_setup_hover(btn)
		_building_buttons[building_id] = btn
	_refresh_building_buttons()


func _setup_minigame_buttons() -> void:
	var idx := 0
	for child in minigame_list.get_children():
		if child is Button:
			var path: String = minigame_scenes[idx] if idx < minigame_scenes.size() else ""
			child.disabled = (path == "")
			child.pressed.connect(_open_minigame.bind(path))
			idx += 1


func _refresh_building_buttons() -> void:
	for building_id in _building_buttons.keys():
		var def: Dictionary = BuildingManager.get_building_definition(building_id)
		var affordable: bool = ResourceManager.can_afford(def.get("cost", {}))
		(_building_buttons[building_id] as Button).modulate = Color.WHITE if affordable else Color(1.0, 0.65, 0.65)


func _apply_icon(icon: TextureRect, res_name: String, color: Color) -> void:
	var icon_path: String = ResourceManager.get_icon_path(res_name)
	if icon_path != "" and ResourceLoader.exists(icon_path):
		icon.texture = load(icon_path)
	icon.modulate = color


func _format_cost(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for res in cost.keys():
		parts.append("%s %s" % [str(cost[res]), str(res).capitalize()])
	return ", ".join(parts)


func _clear_children(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


func _set_ignore_mouse_recursive(node: Node) -> void:
	for child in node.get_children():
		if child is Control:
			(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		_set_ignore_mouse_recursive(child)


# ============================================
# TOOLTIP
# ============================================

func _process(_delta: float) -> void:
	# Follow mouse (positions are in ui_root space)
	if tooltip.visible:
		_position_tooltip()

	# Tell the camera when the mouse is over something scrollable
	var hovered := get_viewport().gui_get_hovered_control()
	var over := false
	if hovered != null:
		over = inventory_scroll.is_ancestor_of(hovered) or hovered == inventory_scroll \
			or build_scroll.is_ancestor_of(hovered) or hovered == build_scroll
	if over != mouse_over_scrollable:
		mouse_over_scrollable = over
		ui_scroll_active.emit(over)


func _position_tooltip() -> void:
	var mouse_pos: Vector2 = ui_root.get_local_mouse_position()
	var tsize: Vector2 = tooltip.size
	var pos: Vector2 = mouse_pos + tooltip_offset
	if pos.x + tsize.x > ui_root.size.x:
		pos.x = mouse_pos.x - tsize.x - 10.0
	if pos.y + tsize.y > ui_root.size.y:
		pos.y = mouse_pos.y - tsize.y - 10.0
	tooltip.position = pos


func show_tooltip(title: String, description: String, cost_text: String = "", cost_color: Color = Color(0.4, 0.9, 0.4)) -> void:
	tooltip_title.text = title
	tooltip_desc.text = description
	tooltip_desc.visible = description != ""
	tooltip_cost.text = cost_text
	tooltip_cost.visible = cost_text != ""
	tooltip_cost.add_theme_color_override("font_color", cost_color)
	tooltip.visible = true
	tooltip.reset_size()
	_position_tooltip()


func hide_tooltip() -> void:
	tooltip.visible = false
	touch_hold_timer.stop()


func _on_touch_hold_timeout() -> void:
	_hold_tooltip_shown = true
	_show_upgrade_tooltip_content()


func _on_upgrade_button_down() -> void:
	_hold_tooltip_shown = false
	if DisplayServer.is_touchscreen_available():
		touch_hold_timer.start(touch_hold_threshold)


func _on_upgrade_button_up() -> void:
	touch_hold_timer.stop()
	hide_tooltip()


func _show_upgrade_tooltip_content() -> void:
	if not selected_placed_building or not "building_id" in selected_placed_building:
		return

	var upgrade_info: Dictionary = BuildingManager.get_upgrade_info(selected_placed_building.building_id)
	if upgrade_info.is_empty():
		show_tooltip("Max Level", "This building cannot be upgraded further.")
		return

	var target_name: String = upgrade_info.get("target_name", "Unknown")
	var cost: Dictionary = upgrade_info.get("upgrade_cost", {})
	var target_prod = upgrade_info.get("target_production", null)

	var desc := "Upgrade to " + target_name
	if target_prod and target_prod is Dictionary:
		var res: String = target_prod.get("resource", "")
		var amt = target_prod.get("amount", 0)
		var interval = target_prod.get("interval", 1.0)
		if res != "":
			desc += "\nProduces: " + str(amt / interval) + " " + res.capitalize() + "/s"

	var affordable: bool = ResourceManager.can_afford(cost)
	show_tooltip("Upgrade Available", desc, "Cost: " + _format_cost(cost),
		Color(0.4, 0.9, 0.4) if affordable else Color(0.9, 0.4, 0.4))


# ============================================
# STATE TRANSITIONS
# ============================================

func _show_main_ui(animated: bool = true) -> void:
	current_state = UIState.MAIN
	selected_placed_building = null
	_set_panels(
		["resource_bar", "button_bar", "settings_btn"],
		["inventory", "deployment_menu", "research_menu", "settings_menu",
		 "build_bar", "cancel_btn", "build_info", "building_selection", "confirm_dialog"],
		animated)


func _show_building_ui() -> void:
	current_state = UIState.BUILDING_MODE
	selected_placed_building = null
	_set_panels(
		["build_bar", "cancel_btn", "build_info"],
		["resource_bar", "button_bar", "inventory", "settings_btn", "building_selection",
		 "confirm_dialog", "settings_menu", "research_menu", "deployment_menu"],
		true)


func _show_building_selection_ui(building: Node3D) -> void:
	if selected_placed_building and selected_placed_building != building:
		if selected_placed_building.has_method("deselect"):
			selected_placed_building.deselect()

	current_state = UIState.BUILDING_SELECTED
	selected_placed_building = building

	if "is_selected" in building:
		building.is_selected = true
	if building.has_method("_set_highlight"):
		building._set_highlight(true)

	_set_panels(
		["resource_bar", "settings_btn", "building_selection"],
		["button_bar", "inventory", "settings_menu", "research_menu", "deployment_menu"],
		true)

	_update_building_selection_info(building)


func _update_building_selection_info(building: Node3D) -> void:
	var display_name := "Building"
	var level := 1
	var produces_resource := ""
	var production_amount = 0
	var production_interval = 1.0

	if "building_name" in building:
		display_name = building.building_name
	if "level" in building:
		level = building.level
	if "produces_resource" in building:
		produces_resource = building.produces_resource
	if "production_amount" in building:
		production_amount = building.production_amount
	if "production_interval" in building:
		production_interval = building.production_interval

	building_name_label.text = display_name
	level_label.text = "Level " + str(level)

	if produces_resource != "" and production_amount > 0:
		var rate = production_amount / production_interval
		production_label.text = "Produces: " + str(snappedf(rate, 0.01)) + " " + produces_resource.capitalize() + "/s"
	else:
		production_label.text = "Produces: ---"

	# Upgrade info
	if "building_id" in building:
		var upgrade_info: Dictionary = BuildingManager.get_upgrade_info(building.building_id)
		if not upgrade_info.is_empty():
			var cost: Dictionary = upgrade_info.get("upgrade_cost", {})
			var affordable: bool = ResourceManager.can_afford(cost)
			upgrade_cost_label.text = "Upgrade: " + _format_cost(cost)
			upgrade_cost_label.add_theme_color_override("font_color",
				Color(0.4, 0.9, 0.4) if affordable else Color(0.9, 0.4, 0.4))
			upgrade_button.disabled = not affordable
		else:
			upgrade_cost_label.text = "Max Level"
			upgrade_cost_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
			upgrade_button.disabled = true


func _deselect_building() -> void:
	if selected_placed_building and selected_placed_building.has_method("deselect"):
		selected_placed_building.deselect()
	selected_placed_building = null
	awaiting_destroy_confirm = false
	hide_tooltip()
	building_deselected.emit()
	_show_main_ui()


func _on_upgrade_building() -> void:
	if _hold_tooltip_shown:
		# The press was a long-press used to read the tooltip on mobile
		_hold_tooltip_shown = false
		return
	if not selected_placed_building:
		return
	if not BuildingManager.can_upgrade_building(selected_placed_building):
		print("Cannot upgrade: insufficient resources or no upgrade path")
		return

	if selected_placed_building.has_method("deselect"):
		selected_placed_building.deselect()

	var new_building = BuildingManager.upgrade_building(selected_placed_building)
	if new_building:
		selected_placed_building = new_building
		_update_building_selection_info(new_building)
		if new_building.has_method("select"):
			new_building.select()


func _on_move_building() -> void:
	if not selected_placed_building:
		return
	building_move_requested.emit(selected_placed_building)
	_hide_panel("building_selection")


func _on_destroy_building_request() -> void:
	if not selected_placed_building:
		return
	awaiting_destroy_confirm = true
	_show_panel("confirm_dialog")


func _on_destroy_cancel() -> void:
	awaiting_destroy_confirm = false
	_hide_panel("confirm_dialog")


func _on_destroy_confirm() -> void:
	if not selected_placed_building:
		_hide_panel("confirm_dialog")
		return
	awaiting_destroy_confirm = false
	var building_to_destroy := selected_placed_building
	building_destroy_confirmed.emit(building_to_destroy)
	selected_placed_building = null
	hide_tooltip()
	_show_main_ui()


# ============================================
# BUILD MODE
# ============================================

func _on_building_button_pressed(building_id: String) -> void:
	selected_building = building_id
	building_selected.emit(building_id)
	_update_building_info(building_id)


func _on_cancel_building() -> void:
	selected_building = ""
	building_cancelled.emit()
	_show_main_ui()


func _update_building_info(building_id: String) -> void:
	var def: Dictionary = BuildingManager.get_building_definition(building_id)
	var cost: Dictionary = def.get("cost", {})
	build_info_name.text = def.get("name", building_id.capitalize())
	build_info_desc.text = def.get("description", "")
	build_info_cost.text = "Cost: " + _format_cost(cost)
	build_info_cost.add_theme_color_override("font_color",
		Color(0.4, 0.9, 0.4) if ResourceManager.can_afford(cost) else Color(0.9, 0.4, 0.4))


func _open_minigame(scene_path: String) -> void:
	if scene_path != "" and ResourceLoader.exists(scene_path):
		# Snapshot buildings + resources NOW: coming back, the main world is rebuilt
		# from the save, so anything built since the last autosave would be lost.
		SaveManager.save_game()
		get_tree().change_scene_to_file(scene_path)
	else:
		push_error("Minigame scene not found: " + scene_path)


# ============================================
# RESOURCES (delegated to ResourceManager)
# ============================================

func update_resource(resource_name: String, amount: int) -> void:
	ResourceManager.set_amount(resource_name, amount)

func add_resource(resource_name: String, amount: int) -> void:
	ResourceManager.add_amount(resource_name, amount)

func can_afford(costs: Dictionary) -> bool:
	return ResourceManager.can_afford(costs)

func spend_resources(costs: Dictionary) -> bool:
	return ResourceManager.spend(costs)


func _on_resource_changed(resource_name: String, _old_amount: int, new_amount: int) -> void:
	resource_updated.emit(resource_name, new_amount)
	_refresh_resource_display(resource_name)
	_refresh_building_buttons()
	if current_state == UIState.BUILDING_SELECTED and is_instance_valid(selected_placed_building):
		_update_building_selection_info(selected_placed_building)


func _on_resources_loaded() -> void:
	for resource_id in ResourceManager.get_all_resource_ids():
		_refresh_resource_display(resource_id)
	_refresh_building_buttons()


func _refresh_resource_display(resource_name: String) -> void:
	var text := str(ResourceManager.get_amount(resource_name))
	if _bar_labels.has(resource_name):
		(_bar_labels[resource_name] as Label).text = text
	if _inv_labels.has(resource_name):
		(_inv_labels[resource_name] as Label).text = text


# ============================================
# INPUT
# ============================================

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if awaiting_destroy_confirm:
			_on_destroy_cancel()
		elif current_state == UIState.BUILDING_SELECTED:
			_deselect_building()
		elif current_state == UIState.BUILDING_MODE:
			_on_cancel_building()
		else:
			for key in ["settings_menu", "research_menu", "deployment_menu", "inventory"]:
				_hide_panel(key)

	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_B:
				if current_state == UIState.MAIN:
					_show_building_ui()
				elif current_state == UIState.BUILDING_MODE:
					_on_cancel_building()
			KEY_I:
				if current_state == UIState.MAIN:
					_toggle_panel("inventory")
			KEY_D:
				if current_state == UIState.MAIN:
					_toggle_panel("deployment_menu")
			KEY_R:
				if current_state == UIState.MAIN:
					_toggle_panel("research_menu")


# ============================================
# PUBLIC API
# ============================================

func enter_building_mode() -> void:
	_show_building_ui()

func exit_building_mode() -> void:
	_on_cancel_building()

func is_in_building_mode() -> bool:
	return current_state == UIState.BUILDING_MODE

func is_building_selected() -> bool:
	return current_state == UIState.BUILDING_SELECTED

func select_placed_building(building: Node3D) -> void:
	if current_state == UIState.BUILDING_MODE:
		return
	_show_building_selection_ui(building)

func deselect_placed_building() -> void:
	_deselect_building()

func get_current_selected_placed_building() -> Node3D:
	return selected_placed_building

func get_selected_building() -> String:
	return selected_building

func get_building_cost(building_name: String) -> Dictionary:
	return BuildingManager.get_building_cost(building_name)

## True when the mouse/touch is over any visible UI control that stops input.
## Layout-only nodes have mouse_filter = Ignore, so empty areas don't count.
func is_mouse_over_ui() -> bool:
	return get_viewport().gui_get_hovered_control() != null
