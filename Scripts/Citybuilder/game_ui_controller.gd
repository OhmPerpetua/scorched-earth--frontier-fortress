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
@export var reference_size: Vector2 = Vector2(1280, 720)
## Extra UI scale on phones, where the screen is physically small.
@export var mobile_ui_boost: float = 1.2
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
## Building that must be FINISHED before each minigame button works (same order as the buttons).
@export var minigame_required_buildings: Array[String] = ["", "armory", "small_mech_bay", "medium_mech_bay", "large_mech_bay"]
var _minigame_buttons: Array[Button] = []

## DEBUG ONLY: opens every minigame regardless of buildings. Set to false for release.
const DEBUG_UNLOCK_ALL_MINIGAMES := true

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
@onready var placement_buttons: Control = %PlacementButtons
@onready var placement_confirm: Button = %PlacementConfirm
@onready var placement_cancel: Button = %PlacementCancel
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

# Upgrade menu (military buildings)
@onready var upgrade_menu: Control = %UpgradeMenu
@onready var upgrade_menu_title: Label = %UpgradeMenuTitle
@onready var upgrade_scroll: ScrollContainer = %UpgradeScroll
@onready var upgrade_list: Container = %UpgradeList
@onready var upgrades_button: Button = %UpgradesButton
@onready var action_button_1: Button = %ActionButton1
@onready var action_button_2: Button = %ActionButton2
var _action_refresh_timer: float = 0.0

# Merge prompt
@onready var merge_prompt: Control = %MergePrompt
@onready var merge_prompt_label: Label = %MergePromptLabel
@onready var merge_cancel_button: Button = %MergeCancelButton

# Research menu
@onready var research_tabs: TabContainer = %ResearchTabs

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
@onready var tpl_upgrade_card: Control = %UpgradeCardTemplate
@onready var tpl_upgrade_stat_row: Control = %UpgradeStatRowTemplate
@onready var tpl_dot_lit: Control = %UpgradeDotLit
@onready var tpl_dot_owned: Control = %UpgradeDotOwned
@onready var tpl_dot_dim: Control = %UpgradeDotDim
@onready var tpl_research_tab: Control = %ResearchTabTemplate
@onready var tpl_research_node: Control = %ResearchNodeTemplate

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
var _upgrade_rows: Dictionary = {}     # track id -> {minus, plus, dots_box, dots_key, cost_label, stat_values}
var _upgrade_hover_track: String = ""  # card whose +/- button the mouse is over ("" = none)
var _upgrade_hover_step: int = 0       # +1 over "+", -1 over "-"

# Colours of the numbers in a card's stat preview
const UPGRADE_UP_COLOR := "#6fdc6f"
const UPGRADE_DOWN_COLOR := "#ff6b6b"
var _upgrade_menu_building_id: String = ""
var _research_rows: Dictionary = {}    # research id -> {card, button, status_label, cost_label}
var _research_edges: Array = []        # {line: Line2D, from: String, to: String}
var _research_tab_pages: Dictionary = {} # category id -> {page, ids}

# Research tree layout (pixels). The gap between columns is where connection lines run.
const RESEARCH_GAP := Vector2(80, 26)
const RESEARCH_MARGIN := Vector2(24, 12)
const RESEARCH_HEADER_HEIGHT := 26.0
const EDGE_COLOR_LOCKED := Color(0.4, 0.4, 0.43)
const EDGE_COLOR_OPEN := Color(0.5, 0.7, 1.0)
const EDGE_COLOR_DONE := Color(0.4, 0.9, 0.4)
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
	_build_research_menu()
	BuildingManager.move_finished.connect(_on_move_finished)
	placement_confirm.pressed.connect(func(): BuildingManager.confirm_placement())
	placement_cancel.pressed.connect(func(): BuildingManager.end_placement())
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

	UpgradeManager.upgrade_purchased.connect(func(_id: String, _lvl: int): _refresh_upgrade_rows())
	UpgradeManager.active_level_changed.connect(func(_id: String, _lvl: int): _refresh_upgrade_rows())
	UpgradeManager.upgrades_loaded.connect(_refresh_upgrade_rows)
	ResearchManager.research_state_changed.connect(_on_research_state_changed)

	# Progress on construction and research advances in the background (the player never
	# sees tokens), so the displays just need to redraw when it happens.
	TokenManager.token_earned.connect(_on_progress_advanced)

	# Buildings with a build limit (max_count) need their button refreshed on place/remove
	BuildingManager.building_placed.connect(func(_b: Node3D, _p: Vector2i): _on_buildings_changed())
	BuildingManager.building_removed.connect(func(_id: String, _p: Vector2i): _on_buildings_changed())

	# Merge mode
	BuildingManager.merge_started.connect(_on_merge_started)
	BuildingManager.merge_cancelled.connect(_on_merge_cancelled)
	BuildingManager.building_merged.connect(_on_building_merged)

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
		ui_scale = minf(vp.x / reference_size.x, vp.y / reference_size.y)
		if PlatformManager.is_mobile():
			ui_scale *= mobile_ui_boost
		ui_scale = clampf(ui_scale, min_ui_scale, max_ui_scale)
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
	_register_panel("upgrade_menu", upgrade_menu, SlideDirection.BOTTOM)
	_register_panel("merge_prompt", merge_prompt, SlideDirection.TOP)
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

	upgrades_button.pressed.connect(_on_open_upgrade_menu)
	action_button_1.pressed.connect(_on_action_pressed.bind(0))
	action_button_2.pressed.connect(_on_action_pressed.bind(1))
	merge_cancel_button.pressed.connect(func(): BuildingManager.cancel_merge())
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
			child.pressed.connect(_open_minigame.bind(path))
			child.set_meta("base_text", child.text)
			_minigame_buttons.append(child)
			idx += 1
	SaveManager.game_loaded.connect(_refresh_minigame_buttons)
	_refresh_minigame_buttons()


## A minigame is playable once its building (e.g. the Cannon Workshop) is finished.
func _is_building_finished(building_id: String) -> bool:
	for building in BuildingManager.get_all_buildings():
		if "building_id" in building and building.building_id == building_id \
				and building.has_method("is_constructed") and building.is_constructed():
			return true
	return false


func _refresh_minigame_buttons() -> void:
	for i in _minigame_buttons.size():
		var button := _minigame_buttons[i]
		var path: String = minigame_scenes[i] if i < minigame_scenes.size() else ""
		var required: String = minigame_required_buildings[i] if i < minigame_required_buildings.size() else ""
		var unlocked: bool = DEBUG_UNLOCK_ALL_MINIGAMES or required == "" or _is_building_finished(required)
		button.disabled = (path == "") or not unlocked
		if unlocked:
			button.text = str(button.get_meta("base_text"))
			button.tooltip_text = ""
		else:
			var building_name: String = BuildingManager.get_building_definition(required).get("name", required)
			button.text = str(button.get_meta("base_text")) + " (locked)"
			button.tooltip_text = "Build the %s to unlock" % building_name


func _refresh_building_buttons() -> void:
	for building_id in _building_buttons.keys():
		var def: Dictionary = BuildingManager.get_building_definition(building_id)
		var affordable: bool = ResourceManager.can_afford(def.get("cost", {}))
		var available: bool = BuildingManager.can_build_more(building_id)
		var btn := _building_buttons[building_id] as Button
		# Not researched yet: the button isn't shown at all
		btn.visible = ResearchManager.is_unlocked(building_id)
		if not available:
			btn.modulate = Color(0.6, 0.6, 0.6)
		else:
			btn.modulate = Color.WHITE if affordable else Color(1.0, 0.65, 0.65)


func _apply_icon(icon: TextureRect, res_name: String, color: Color) -> void:
	var icon_path: String = ResourceManager.get_icon_path(res_name)
	if icon_path != "" and ResourceLoader.exists(icon_path):
		icon.texture = load(icon_path)
	icon.modulate = color


func _format_cost(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for res in cost.keys():
		parts.append("%s %s" % [str(int(cost[res])), str(res).capitalize()])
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

## Confirm / cancel float above the ghost while it is standing still.
func _update_placement_buttons() -> void:
	var camera := BuildingManager.camera
	var ghost := BuildingManager.placement_preview
	var shown: bool = BuildingManager.is_placing and is_instance_valid(ghost) \
		and is_instance_valid(camera) and not BuildingManager.preview_dragged \
		and not camera.is_position_behind(ghost.global_position)
	placement_buttons.visible = shown
	if not shown:
		return
	placement_confirm.disabled = not BuildingManager.valid_placement
	var anchor := camera.unproject_position(ghost.global_position + Vector3.UP * 3.0)
	var pos: Vector2 = ui_root.get_global_transform_with_canvas().affine_inverse() * anchor
	pos -= Vector2(placement_buttons.size.x * 0.5, placement_buttons.size.y + 12.0)
	placement_buttons.position = pos.clamp(Vector2.ZERO, ui_root.size - placement_buttons.size)


func _process(_delta: float) -> void:
	_update_placement_buttons()

	# Buildings with a status line (generator timer) refresh twice a second
	if current_state == UIState.BUILDING_SELECTED and is_instance_valid(selected_placed_building) \
			and selected_placed_building.has_method("get_status_text"):
		_action_refresh_timer -= _delta
		if _action_refresh_timer <= 0.0:
			_action_refresh_timer = 0.5
			if selected_placed_building.get_status_text() != "":
				_update_building_selection_info(selected_placed_building)

	# Follow mouse (positions are in ui_root space)
	if tooltip.visible:
		_position_tooltip()

	# Tell the camera when the mouse is over something scrollable
	var hovered := get_viewport().gui_get_hovered_control()
	var over := false
	if hovered != null:
		over = inventory_scroll.is_ancestor_of(hovered) or hovered == inventory_scroll \
			or build_scroll.is_ancestor_of(hovered) or hovered == build_scroll \
			or upgrade_scroll.is_ancestor_of(hovered) or hovered == upgrade_scroll \
			or research_tabs.is_ancestor_of(hovered) or hovered == research_tabs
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

	if not BuildingManager.is_upgrade_unlocked(selected_placed_building):
		var needed_id := ResearchManager.get_research_for(BuildingManager.get_upgrade_target_id(selected_placed_building))
		show_tooltip("Research Required",
			"Research \"%s\" to unlock this upgrade." % ResearchManager.get_research_name(needed_id))
		return

	if BuildingManager.has_merge_path(selected_placed_building):
		var merge_info: Dictionary = BuildingManager.get_merge_info(selected_placed_building)
		var merge_desc := "Merge with an adjacent %s to create %s." % [
			selected_placed_building.building_name, merge_info.get("target_name", "?")]
		if selected_placed_building.produces_resource != "":
			var projected: float = merge_info.get("result_amount", 0.0) / selected_placed_building.production_interval
			merge_desc += "\nProduces: %s %s/s" % [str(snappedf(projected, 0.01)),
				selected_placed_building.produces_resource.capitalize()]
		var merge_cost: Dictionary = merge_info.get("cost", {})
		show_tooltip("Merge", merge_desc,
			"" if merge_cost.is_empty() else "Cost: " + _format_cost(merge_cost),
			Color(0.4, 0.9, 0.4) if ResourceManager.can_afford(merge_cost) else Color(0.9, 0.4, 0.4))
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
		["inventory", "deployment_menu", "research_menu", "settings_menu", "upgrade_menu", "merge_prompt",
		 "build_bar", "cancel_btn", "build_info", "building_selection", "confirm_dialog"],
		animated)


func _show_building_ui() -> void:
	current_state = UIState.BUILDING_MODE
	selected_placed_building = null
	_set_panels(
		["build_bar", "cancel_btn", "build_info"],
		["resource_bar", "button_bar", "inventory", "settings_btn", "building_selection",
		 "confirm_dialog", "settings_menu", "research_menu", "deployment_menu", "upgrade_menu", "merge_prompt"],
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
		["button_bar", "inventory", "settings_menu", "research_menu", "deployment_menu", "merge_prompt"],
		true)

	_update_building_selection_info(building)
	_sync_upgrade_menu_with_selection(building)


func _update_building_selection_info(building: Node3D) -> void:
	# Walls hold the fortress together, so they cannot be moved.
	move_button.disabled = "grid_position" in building and BuildingManager.wall_positions.has(building.grid_position)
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

	# Military buildings have a permanent-upgrade menu
	upgrades_button.visible = "building_id" in building and UpgradeManager.has_menu(building.building_id)

	if produces_resource != "" and production_amount > 0:
		var mult := 1.0
		if building is Building:
			mult = BuildingEffects.get_production_multiplier(building)
		var rate = production_amount * mult / production_interval
		production_label.text = "Produces: " + str(snappedf(rate, 0.01)) + " " + produces_resource.capitalize() + "/s"
		if mult > 1.001:
			production_label.text += " (+%d%%)" % roundi((mult - 1.0) * 100.0)
	else:
		production_label.text = "Produces: ---"
		var effect_text := BuildingEffects.get_effect_text(building)
		if effect_text != "":
			production_label.text = effect_text

	# Status line + action buttons (generator, trading post)
	var status_text := ""
	if building.has_method("get_status_text"):
		status_text = building.get_status_text()
	if status_text != "":
		production_label.text += "\n" + status_text
	_refresh_action_buttons(building)

	# Under construction: simply how far along it is, "x/n"
	if "state" in building and building.state == Building.BuildingState.CONSTRUCTING:
		production_label.text = "Under construction: %d/%d" % [building.get_construction_done(), building.build_tokens]

	# Upgrade info
	if "building_id" in building:
		if not BuildingManager.is_upgrade_unlocked(building):
			_show_research_required(building)
			return
		if BuildingManager.has_merge_path(building):
			_update_merge_info(building, display_name)
			return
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


func _refresh_action_buttons(building: Node3D) -> void:
	var buttons: Array[Button] = [action_button_1, action_button_2]
	var actions: Array = []
	if is_instance_valid(building) and building.has_method("get_actions"):
		actions = building.get_actions()
	for i in buttons.size():
		if i < actions.size():
			buttons[i].visible = true
			buttons[i].text = str(actions[i].get("text", "Action"))
			buttons[i].disabled = not bool(actions[i].get("enabled", true))
		else:
			buttons[i].visible = false


func _on_action_pressed(index: int) -> void:
	if not is_instance_valid(selected_placed_building) or not selected_placed_building.has_method("perform_action"):
		return
	selected_placed_building.perform_action(index)
	_update_building_selection_info(selected_placed_building)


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
	# Mergeable buildings don't pay for an upgrade: pick an adjacent partner instead.
	if BuildingManager.has_merge_path(selected_placed_building):
		BuildingManager.start_merge(selected_placed_building)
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
	var building := selected_placed_building
	_deselect_building()
	building_move_requested.emit(building)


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


func _on_move_finished() -> void:
	if current_state == UIState.BUILDING_MODE:
		_show_main_ui()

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
	if not BuildingManager.can_build_more(building_id):
		build_info_cost.text = "Already built (limit reached)"
		build_info_cost.add_theme_color_override("font_color", Color(0.9, 0.4, 0.4))


func _open_minigame(scene_path: String) -> void:
	if scene_path != "" and ResourceLoader.exists(scene_path):
		# Snapshot buildings + resources NOW: coming back, the main world is rebuilt
		# from the save, so anything built since the last autosave would be lost.
		SaveManager.save_game()
		get_tree().change_scene_to_file(scene_path)
	else:
		push_error("Minigame scene not found: " + scene_path)


# ============================================
# BACKGROUND PROGRESS (construction and research)
# ============================================

func _on_progress_advanced(_total: int, _source: String) -> void:
	_refresh_minigame_buttons()
	_refresh_research_rows()
	if current_state == UIState.BUILDING_SELECTED and is_instance_valid(selected_placed_building) \
			and not BuildingManager.is_merging:
		_update_building_selection_info(selected_placed_building)


# ============================================
# RESEARCH MENU
# ============================================
# One tab per research category. Nodes come from ResearchManager (research_data.json),
# are built once from ResearchNodeTemplate and laid out in tiers; afterwards only
# their texts, colours and connection lines are refreshed.

func _build_research_menu() -> void:
	_clear_children(research_tabs)
	_research_rows.clear()
	_research_edges.clear()
	_research_tab_pages.clear()

	var node_size: Vector2 = tpl_research_node.custom_minimum_size
	var step := node_size + RESEARCH_GAP

	# One tab per category, each with its own tree
	for category_id in ResearchManager.get_category_ids():
		var ids: Array = ResearchManager.get_research_ids_in_category(category_id)
		if ids.is_empty():
			continue

		var layout := _compute_research_layout(ids)
		var cells: Dictionary = layout["cells"]
		var cols: int = layout["cols"]
		var rows: int = layout["rows"]

		var page := tpl_research_tab.duplicate() as Control
		page.name = str(category_id)
		research_tabs.add_child(page)
		var canvas := page.get_node("Canvas") as Control
		canvas.custom_minimum_size = Vector2(
			RESEARCH_MARGIN.x * 2.0 + cols * node_size.x + (cols - 1) * RESEARCH_GAP.x,
			RESEARCH_MARGIN.y * 2.0 + RESEARCH_HEADER_HEIGHT + rows * node_size.y + (rows - 1) * RESEARCH_GAP.y)

		var top := RESEARCH_MARGIN.y + RESEARCH_HEADER_HEIGHT
		var positions := {}
		for research_id in ids:
			var cell: Vector2i = cells[research_id]
			positions[research_id] = Vector2(RESEARCH_MARGIN.x + cell.x * step.x, top + cell.y * step.y)

		# Tier headers: each column is one step further along the tree
		for c in cols:
			var tier := tpl_category_header.duplicate() as Label
			tier.text = "Tier %d" % (c + 1)
			tier.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			tier.position = Vector2(RESEARCH_MARGIN.x + c * step.x, RESEARCH_MARGIN.y)
			tier.size = Vector2(node_size.x, RESEARCH_HEADER_HEIGHT)
			canvas.add_child(tier)

		# Connection lines first, so the nodes are drawn on top of them
		for research_id in ids:
			for req in ResearchManager.get_research(research_id).get("requires", []):
				if not positions.has(req):
					continue  # prerequisite lives in another tab (named on the node instead)
				var from_pos: Vector2 = positions[req] + Vector2(node_size.x, node_size.y / 2.0)
				var to_pos: Vector2 = positions[research_id] + Vector2(0.0, node_size.y / 2.0)
				var mid_x := from_pos.x + RESEARCH_GAP.x / 2.0
				var line := Line2D.new()
				line.width = 3.0
				line.default_color = EDGE_COLOR_LOCKED
				line.points = PackedVector2Array([from_pos, Vector2(mid_x, from_pos.y), Vector2(mid_x, to_pos.y), to_pos])
				canvas.add_child(line)
				_research_edges.append({"line": line, "from": req, "to": research_id})

		for research_id in ids:
			var def: Dictionary = ResearchManager.get_research(research_id)
			var card := tpl_research_node.duplicate() as Control
			card.name = str(research_id) + "_node"
			card.position = positions[research_id]
			card.size = node_size
			(card.get_node("VBox/NameLabel") as Label).text = def.get("name", str(research_id).capitalize())

			var btn := card.get_node("VBox/ResearchButton") as Button
			btn.pressed.connect(_on_research_pressed.bind(research_id, page))
			card.mouse_entered.connect(_on_research_node_hover.bind(research_id))
			card.mouse_exited.connect(hide_tooltip)

			canvas.add_child(card)
			_setup_hover(btn)

			_research_rows[research_id] = {
				"card": card,
				"button": btn,
				"status_label": card.get_node("VBox/StatusLabel") as Label,
				"cost_label": card.get_node("VBox/CostLabel") as Label,
				"progress": card.get_node("VBox/ResearchProgress") as ProgressBar,
			}

		_research_tab_pages[category_id] = {"page": page, "ids": ids}

	_refresh_research_rows()


## Places research in a grid inside one tab. Column = tier (longest chain of
## prerequisites inside this tab); rows are chosen so chains stay level.
## Returns {cells: {id: Vector2i(column, row)}, cols, rows}.
func _compute_research_layout(ids: Array) -> Dictionary:
	var columns := {}
	for id in ids:
		_research_column(id, ids, columns, 0)

	var max_col := 0
	for id in ids:
		max_col = maxi(max_col, columns[id])

	var cells := {}
	var row_of := {}
	var row_count := 0
	for c in max_col + 1:
		# Ideal row = average row of the prerequisites in this tab
		var entries: Array = []
		for index in ids.size():
			var id: String = ids[index]
			if columns[id] != c:
				continue
			var sum := 0.0
			var count := 0
			for req in ResearchManager.get_research(id).get("requires", []):
				if row_of.has(req):
					sum += row_of[req]
					count += 1
			entries.append([sum / count if count > 0 else 0.0, index, id])
		entries.sort_custom(func(a, b):
			if a[0] != b[0]:
				return a[0] < b[0]
			return a[1] < b[1])

		var next_free := 0
		for entry in entries:
			var row := maxi(roundi(entry[0]), next_free)
			row_of[entry[2]] = row
			cells[entry[2]] = Vector2i(c, row)
			next_free = row + 1
			row_count = maxi(row_count, row + 1)

	return {"cells": cells, "cols": max_col + 1, "rows": maxi(row_count, 1)}


func _research_column(id: String, ids: Array, memo: Dictionary, guard: int) -> int:
	if memo.has(id):
		return memo[id]
	if guard > 32:  # circular "requires" in the data
		return 0
	var column := 0
	for req in ResearchManager.get_research(id).get("requires", []):
		if ids.has(req):
			column = maxi(column, _research_column(req, ids, memo, guard + 1) + 1)
	memo[id] = column
	return column


func _refresh_research_rows() -> void:
	for research_id in _research_rows.keys():
		var r: Dictionary = _research_rows[research_id]
		var btn := r["button"] as Button
		if not is_instance_valid(btn):
			continue

		var card := r["card"] as Control
		var status := r["status_label"] as Label
		var cost_label := r["cost_label"] as Label
		var progress := r["progress"] as ProgressBar
		var cost: Dictionary = ResearchManager.get_cost(research_id)
		var missing: Array = ResearchManager.get_missing_prerequisites(research_id)
		var needed_steps: int = ResearchManager.get_required_tokens(research_id)
		var cost_text := _format_cost(cost)
		progress.visible = false

		if ResearchManager.is_researched(research_id):
			var is_start: bool = ResearchManager.is_default(research_id)
			status.text = "Starting technology" if is_start else "Researched"
			status.add_theme_color_override("font_color", Color(0.4, 0.9, 0.4))
			btn.text = "Unlocked" if is_start else "Researched"
			btn.disabled = true
			cost_label.text = ""
			card.modulate = Color(0.8, 1.0, 0.8)
		elif ResearchManager.is_in_progress(research_id):
			var done: int = ResearchManager.get_progress(research_id)
			status.text = "Researching: %d/%d" % [done, needed_steps]
			status.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
			btn.text = "In progress"
			btn.disabled = true
			cost_label.text = ""
			progress.visible = true
			progress.max_value = maxf(needed_steps, 1)
			progress.value = done
			card.modulate = Color(1.0, 0.95, 0.8)
		elif not missing.is_empty():
			var names: Array[String] = []
			for req in missing:
				names.append(ResearchManager.get_research_name(req))
			status.text = "Requires: " + ", ".join(names)
			status.add_theme_color_override("font_color", Color(0.9, 0.7, 0.3))
			btn.text = "Locked"
			btn.disabled = true
			cost_label.text = cost_text
			cost_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
			card.modulate = Color(1, 1, 1, 0.6)
		else:
			var affordable: bool = ResourceManager.can_afford(cost)
			status.text = "Available"
			status.add_theme_color_override("font_color", Color(0.7, 0.85, 1.0))
			btn.text = "Research"
			btn.disabled = not affordable
			cost_label.text = cost_text
			cost_label.add_theme_color_override("font_color",
				Color(0.4, 0.9, 0.4) if affordable else Color(0.9, 0.4, 0.4))
			card.modulate = Color.WHITE

	# Connection lines: green = done, blue = next step is open, grey = still locked
	for edge in _research_edges:
		var line := edge["line"] as Line2D
		if not is_instance_valid(line):
			continue
		if ResearchManager.is_researched(edge["to"]):
			line.default_color = EDGE_COLOR_DONE
		elif ResearchManager.is_researched(edge["from"]):
			line.default_color = EDGE_COLOR_OPEN
		else:
			line.default_color = EDGE_COLOR_LOCKED

	# Tab titles show progress, e.g. "Economy  2/6"
	for category_id in _research_tab_pages:
		var info: Dictionary = _research_tab_pages[category_id]
		var done := 0
		for id in info["ids"]:
			if ResearchManager.is_researched(id):
				done += 1
		var page := info["page"] as Control
		if is_instance_valid(page):
			research_tabs.set_tab_title(research_tabs.get_tab_idx_from_control(page),
				"%s  %d/%d" % [ResearchManager.get_category_name(category_id), done, info["ids"].size()])


## Hovering a node: full description, what it unlocks, what it needs.
func _on_research_node_hover(research_id: String) -> void:
	var def: Dictionary = ResearchManager.get_research(research_id)
	var desc: String = def.get("description", "")

	var unlock_names: Array[String] = []
	for unlocked_id in def.get("unlocks", []):
		unlock_names.append(BuildingManager.get_building_definition(unlocked_id).get("name", str(unlocked_id).capitalize()))
	if not unlock_names.is_empty():
		desc += "\nUnlocks: " + ", ".join(unlock_names)

	if ResearchManager.is_in_progress(research_id):
		show_tooltip(def.get("name", str(research_id).capitalize()), desc,
			"Researching: %d/%d" % [ResearchManager.get_progress(research_id), ResearchManager.get_required_tokens(research_id)],
			Color(1.0, 0.85, 0.4))
		return

	if ResearchManager.is_researched(research_id):
		show_tooltip(def.get("name", str(research_id).capitalize()), desc,
			"Starting technology" if ResearchManager.is_default(research_id) else "Researched", Color(0.4, 0.9, 0.4))
		return

	var missing: Array = ResearchManager.get_missing_prerequisites(research_id)
	if not missing.is_empty():
		var names: Array[String] = []
		for req in missing:
			names.append(ResearchManager.get_research_name(req))
		desc += "\nRequires: " + ", ".join(names)

	var cost: Dictionary = ResearchManager.get_cost(research_id)
	show_tooltip(def.get("name", str(research_id).capitalize()), desc, "Cost: " + _format_cost(cost),
		Color(0.4, 0.9, 0.4) if ResourceManager.can_afford(cost) else Color(0.9, 0.4, 0.4))


func _on_research_pressed(research_id: String, view: Control) -> void:
	if view.was_dragged:
		return  # the finger was moving the tree, not tapping the button
	ResearchManager.research_tech(research_id)


## Research finished (or loaded/reset): refresh everything that depends on unlocks.
func _on_research_state_changed() -> void:
	_refresh_research_rows()
	_refresh_building_buttons()
	if current_state == UIState.BUILDING_SELECTED and is_instance_valid(selected_placed_building) \
			and not BuildingManager.is_merging:
		_update_building_selection_info(selected_placed_building)


func _show_research_required(building: Node3D) -> void:
	var target_id := BuildingManager.get_upgrade_target_id(building)
	var research_id := ResearchManager.get_research_for(target_id)
	upgrade_cost_label.text = "Research required: " + ResearchManager.get_research_name(research_id)
	upgrade_cost_label.add_theme_color_override("font_color", Color(0.9, 0.7, 0.3))
	upgrade_button.disabled = true


# ============================================
# MERGE MODE
# ============================================
# BuildingManager owns the merge logic and lights up the partners; the UI only
# shows a prompt and keeps the selection panel in sync.

func _update_merge_info(building: Node3D, display_name: String) -> void:
	var info: Dictionary = BuildingManager.get_merge_info(building)
	var cost: Dictionary = info.get("cost", {})

	if building.has_method("is_constructed") and not building.is_constructed():
		upgrade_cost_label.text = "Still under construction"
		upgrade_cost_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
		upgrade_button.disabled = true
		return

	var partners: int = BuildingManager.get_merge_candidates(building).size()
	if partners == 0:
		upgrade_cost_label.text = "Merge: no suitable adjacent %s\n(the two must line up into one rectangle)" % display_name
		upgrade_cost_label.add_theme_color_override("font_color", Color(0.9, 0.4, 0.4))
		upgrade_button.disabled = true
		return

	var affordable: bool = ResourceManager.can_afford(cost)
	var text := "Merge with adjacent %s (%d available)" % [display_name, partners]
	if not cost.is_empty():
		text += "\nCost: " + _format_cost(cost)
	upgrade_cost_label.text = text
	upgrade_cost_label.add_theme_color_override("font_color",
		Color(0.4, 0.9, 0.4) if affordable else Color(0.9, 0.4, 0.4))
	upgrade_button.disabled = not affordable


## Something was built/removed: neighbours may have changed, so refresh what depends on them.
func _on_buildings_changed() -> void:
	_refresh_minigame_buttons()
	_refresh_building_buttons()
	if current_state == UIState.BUILDING_SELECTED and is_instance_valid(selected_placed_building) \
			and not BuildingManager.is_merging:
		_update_building_selection_info(selected_placed_building)


func _on_merge_started(source: Node3D, candidates: Array) -> void:
	var info: Dictionary = BuildingManager.get_merge_info(source)
	merge_prompt_label.text = "Select a highlighted %s to merge with (%d available)\nResult: %s" % [
		source.building_name, candidates.size(), info.get("target_name", "?")]
	hide_tooltip()
	_set_panels(["resource_bar", "settings_btn", "merge_prompt"],
		["building_selection", "upgrade_menu"], true)


func _on_merge_cancelled() -> void:
	if current_state == UIState.BUILDING_SELECTED and is_instance_valid(selected_placed_building):
		_set_panels(["resource_bar", "settings_btn", "building_selection"], ["merge_prompt"], true)
		_update_building_selection_info(selected_placed_building)
	else:
		_hide_panel("merge_prompt")


func _on_building_merged(new_building: Node3D, _grid_pos: Vector2i) -> void:
	# Select the merged building so the player can keep merging up the chain.
	selected_placed_building = new_building
	hide_tooltip()
	_set_panels(["resource_bar", "settings_btn", "building_selection"], ["merge_prompt"], true)
	_update_building_selection_info(new_building)
	if new_building.has_method("select"):
		new_building.call_deferred("select")  # deferred: outline meshes are created on the next idle frame


# ============================================
# UPGRADE MENU (military buildings)
# ============================================
# One card per upgrade, duplicated from UpgradeCardTemplate in the scene. Tracks come from
# UpgradeManager (upgrades_data.json); this script only displays and forwards clicks.

func _on_open_upgrade_menu() -> void:
	if not selected_placed_building or not "building_id" in selected_placed_building:
		return
	var building_id: String = selected_placed_building.building_id
	if not UpgradeManager.has_menu(building_id):
		return
	_rebuild_upgrade_menu(building_id)
	_show_panel("upgrade_menu")


## Another building was clicked while the menu is open: follow the selection.
func _sync_upgrade_menu_with_selection(building: Node3D) -> void:
	if not panels["upgrade_menu"]["shown"]:
		return
	var building_id: String = building.building_id if "building_id" in building else ""
	if UpgradeManager.has_menu(building_id):
		if building_id != _upgrade_menu_building_id:
			_rebuild_upgrade_menu(building_id)
	else:
		_hide_panel("upgrade_menu")


func _rebuild_upgrade_menu(building_id: String) -> void:
	_upgrade_menu_building_id = building_id
	_upgrade_hover_track = ""
	_upgrade_hover_step = 0
	_clear_children(upgrade_list)
	_upgrade_rows.clear()
	upgrade_menu_title.text = UpgradeManager.get_menu_title(building_id)

	var track_ids: Array = UpgradeManager.get_track_ids_for_building(building_id)
	if track_ids.is_empty():
		var empty := tpl_category_header.duplicate() as Label
		empty.text = "No upgrades available yet"
		upgrade_list.add_child(empty)
		return

	# One card per upgrade, side by side (the list scrolls horizontally)
	for track_id in track_ids:
		var track: Dictionary = UpgradeManager.get_track(track_id)
		var card := tpl_upgrade_card.duplicate() as Control
		card.name = str(track_id) + "_card"

		var group: String = track.get("group", "")
		var group_label := card.get_node("VBox/GroupLabel") as Label
		group_label.text = group
		group_label.visible = group != ""
		(card.get_node("VBox/NameLabel") as Label).text = track.get("name", str(track_id).capitalize())
		(card.get_node("VBox/FlavorLabel") as Label).text = track.get("flavor", "")

		# Picture: placeholder text for now. Give the track an "image" path to show a real one.
		var picture := card.get_node("VBox/PictureFrame/Picture") as TextureRect
		var picture_label := card.get_node("VBox/PictureFrame/PictureLabel") as Label
		var image_path: String = track.get("image", "")
		if image_path != "" and ResourceLoader.exists(image_path):
			picture.texture = load(image_path)
			picture.visible = true
			picture_label.visible = false
		else:
			picture_label.text = "[ %s ]" % track.get("image_text", "PICTURE")

		# Stats with their current numbers
		var stat_box := card.get_node("VBox/StatsBox") as VBoxContainer
		var stat_values: Array = []
		for stat in UpgradeManager.get_stats(track_id):
			var stat_row := tpl_upgrade_stat_row.duplicate() as Control
			(stat_row.get_node("NameLabel") as Label).text = stat.get("name", "")
			stat_box.add_child(stat_row)
			stat_values.append(stat_row.get_node("ValueLabel") as RichTextLabel)

		var minus := card.get_node("VBox/Controls/MinusButton") as Button
		var plus := card.get_node("VBox/Controls/PlusButton") as Button
		minus.pressed.connect(_on_upgrade_minus.bind(track_id))
		plus.pressed.connect(_on_upgrade_plus.bind(track_id))
		# Hovering a button previews what the numbers would become
		minus.mouse_entered.connect(_on_upgrade_preview.bind(track_id, -1))
		minus.mouse_exited.connect(_on_upgrade_preview.bind(track_id, 0))
		plus.mouse_entered.connect(_on_upgrade_preview.bind(track_id, 1))
		plus.mouse_exited.connect(_on_upgrade_preview.bind(track_id, 0))

		upgrade_list.add_child(card)
		_setup_hover(minus)
		_setup_hover(plus)

		_upgrade_rows[track_id] = {
			"minus": minus,
			"plus": plus,
			"dots_box": card.get_node("VBox/Controls/DotsBox") as Container,
			"dots_key": "",
			"cost_label": card.get_node("VBox/CostLabel") as Label,
			"stat_values": stat_values,
		}

	_refresh_upgrade_rows()


## Updates the cards in place (no rebuild), so scroll position and hover survive.
func _refresh_upgrade_rows() -> void:
	for track_id in _upgrade_rows.keys():
		var r: Dictionary = _upgrade_rows[track_id]
		var plus := r["plus"] as Button
		if not is_instance_valid(plus):
			continue
		var minus := r["minus"] as Button

		var owned: int = UpgradeManager.get_owned_level(track_id)
		var active: int = UpgradeManager.get_active_level(track_id)
		var max_level: int = UpgradeManager.get_max_level(track_id)

		# Level dots: lit = active, outlined = bought but switched off, dim = not bought yet
		var dots_key := "%d/%d/%d" % [active, owned, max_level]
		if dots_key != r["dots_key"]:
			r["dots_key"] = dots_key
			var dots_box := r["dots_box"] as Container
			_clear_children(dots_box)
			for level in range(1, max_level + 1):
				var dot_template := tpl_dot_dim
				if level <= active:
					dot_template = tpl_dot_lit
				elif level <= owned:
					dot_template = tpl_dot_owned
				dots_box.add_child(dot_template.duplicate())

		# "+" raises the level: switches a bought level back on, or buys the next one
		var can_buy: bool = active >= owned and not UpgradeManager.is_maxed(track_id) and UpgradeManager.can_purchase(track_id)
		minus.disabled = active <= 0
		plus.disabled = not (active < owned or can_buy)

		var cost_label := r["cost_label"] as Label
		if active < owned:
			cost_label.text = "Bought - switching it on is free"
			cost_label.add_theme_color_override("font_color", Color(0.65, 0.65, 0.7))
		elif UpgradeManager.is_maxed(track_id):
			cost_label.text = "Max level"
			cost_label.add_theme_color_override("font_color", Color(0.65, 0.65, 0.7))
		else:
			var cost: Dictionary = UpgradeManager.get_next_level_cost(track_id)
			var affordable: bool = ResourceManager.can_afford(cost)
			cost_label.text = "Next level: " + _format_cost(cost)
			cost_label.add_theme_color_override("font_color",
				Color(0.4, 0.9, 0.4) if affordable else Color(0.9, 0.4, 0.4))

		# Stat numbers. Over a +/- button: "current -> new", green for up, red for down.
		var step := 0
		if _upgrade_hover_track == track_id:
			if _upgrade_hover_step > 0 and not plus.disabled:
				step = 1
			elif _upgrade_hover_step < 0 and not minus.disabled:
				step = -1
		var stat_values: Array = r["stat_values"]
		for i in stat_values.size():
			var value_label := stat_values[i] as RichTextLabel
			var current: String = UpgradeManager.get_stat_text(track_id, i, active)
			if step == 0:
				value_label.text = "[right]%s[/right]" % current
			else:
				var changed: String = UpgradeManager.get_stat_text(track_id, i, active + step)
				var color := UPGRADE_UP_COLOR if step > 0 else UPGRADE_DOWN_COLOR
				value_label.text = "[right][color=%s]%s -> %s[/color][/right]" % [color, current, changed]


func _on_upgrade_preview(track_id: String, step: int) -> void:
	_upgrade_hover_track = track_id if step != 0 else ""
	_upgrade_hover_step = step
	_refresh_upgrade_rows()


func _on_upgrade_minus(track_id: String) -> void:
	UpgradeManager.set_active_level(track_id, UpgradeManager.get_active_level(track_id) - 1)


func _on_upgrade_plus(track_id: String) -> void:
	if UpgradeManager.get_active_level(track_id) < UpgradeManager.get_owned_level(track_id):
		UpgradeManager.set_active_level(track_id, UpgradeManager.get_active_level(track_id) + 1)
	else:
		UpgradeManager.purchase(track_id)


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
	if panels["upgrade_menu"]["shown"]:
		_refresh_upgrade_rows()
	if panels["research_menu"]["shown"]:
		_refresh_research_rows()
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
		close_top_layer()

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

## Closes the topmost open thing (used by Esc and Android Back).
## Returns false when there was nothing to close.
func close_top_layer() -> bool:
	var trade_menu := get_tree().get_first_node_in_group("trade_menu") as Control
	if trade_menu and trade_menu.visible:
		trade_menu.close()
	elif awaiting_destroy_confirm:
		_on_destroy_cancel()
	elif BuildingManager.is_merging:
		BuildingManager.cancel_merge()
	elif panels["upgrade_menu"]["shown"]:
		_hide_panel("upgrade_menu")
	elif current_state == UIState.BUILDING_SELECTED:
		_deselect_building()
	elif current_state == UIState.BUILDING_MODE:
		_on_cancel_building()
	else:
		var closed := false
		for key in ["settings_menu", "research_menu", "deployment_menu", "inventory"]:
			if panels[key]["shown"]:
				_hide_panel(key)
				closed = true
		return closed
	return true

## While a building is being moved only the Cancel button is on screen. It counts
## as building mode, so tapping other buildings does not select them.
func enter_move_mode() -> void:
	current_state = UIState.BUILDING_MODE
	selected_placed_building = null
	_set_panels(
		["cancel_btn"],
		["resource_bar", "button_bar", "inventory", "settings_btn", "building_selection",
		 "confirm_dialog", "settings_menu", "research_menu", "deployment_menu", "upgrade_menu",
		 "merge_prompt", "build_bar", "build_info"],
		true)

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
