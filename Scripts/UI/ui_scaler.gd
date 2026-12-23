extends Node

# UIScaler - autoload. Makes every Control in the "scaled_ui" group (HUDs and
# menus of the minigames) bigger on phones. Gameplay and touch controls are not scaled.

const MOBILE_SCALE := 1.25


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	get_tree().root.size_changed.connect(_apply_all)


func _on_node_added(node: Node) -> void:
	if node is Control and node.is_in_group("scaled_ui"):
		_apply.call_deferred(node)


func _apply_all() -> void:
	for node in get_tree().get_nodes_in_group("scaled_ui"):
		_apply(node)


func _apply(control: Control) -> void:
	if not is_instance_valid(control) or not PlatformManager.is_mobile():
		return
	var view := control.get_viewport().get_visible_rect().size
	# A tall menu gets a smaller boost, so it never leaves the screen.
	var factor := MOBILE_SCALE
	var center := control.get_node_or_null("CenterContainer") as Control
	if center:
		var needed := center.get_combined_minimum_size()
		if needed.x > 0.0 and needed.y > 0.0:
			factor = clampf(minf(view.x / needed.x, view.y / needed.y), 1.0, MOBILE_SCALE)
	control.set_anchors_preset(Control.PRESET_TOP_LEFT)
	control.position = Vector2.ZERO
	control.scale = Vector2(factor, factor)
	control.size = view / factor
