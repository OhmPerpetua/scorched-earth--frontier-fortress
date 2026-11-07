extends Control

@onready var health_ui: HBoxContainer = $HealthUI
@onready var magazine: HBoxContainer = $AmmoUI/Magazine

var heart_color = Color(1.0, 0.2, 0.2) # Red
var shell_color = Color(0.9, 0.6, 0.1) # Orange/Yellow

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	# Force all UI children to ignore mouse input too
	for child in get_children():
		if child is Control:
			child.mouse_filter = Control.MOUSE_FILTER_IGNORE
			for grandchild in child.get_children():
				if grandchild is Control:
					grandchild.mouse_filter = Control.MOUSE_FILTER_IGNORE

	await get_tree().process_frame
	var player = get_tree().get_first_node_in_group("player")
	
	if player:
		player.health_changed.connect(_on_health_changed)
		player.ammo_changed.connect(_on_ammo_changed)
		player.score_changed.connect(_on_score_changed)

		_on_health_changed(player.health, 3)
		_on_ammo_changed(player.current_ammo, player.max_ammo)
		_on_score_changed(player.score)

func _on_health_changed(current: int, _max: int) -> void:
	for child in health_ui.get_children():
		child.queue_free()
		
	for i in range(current):
		var heart = ColorRect.new()
		heart.custom_minimum_size = Vector2(32, 32)
		heart.color = heart_color
		health_ui.add_child(heart)

func _on_score_changed(new_score: int) -> void:
	$ScoreLabel.text = "Score: %d" % new_score
	
func _on_ammo_changed(current: int, max_ammo: int) -> void:
	var current_shells = magazine.get_child_count()
	
	if current < current_shells:
		# Player shot. Eject the leftmost shell.
		var shells_to_remove = current_shells - current
		for i in range(shells_to_remove):
			var shell = magazine.get_child(0)
			magazine.remove_child(shell)
			shell.queue_free()
			
	elif current > current_shells:
		# Player picked up ammo. Add shells.
		var shells_to_add = current - current_shells
		for i in range(shells_to_add):
			var shell = ColorRect.new()
			# FIX: Horizontal dimensions (Width, Height)
			shell.custom_minimum_size = Vector2(26, 16) 
			shell.color = shell_color
			magazine.add_child(shell)