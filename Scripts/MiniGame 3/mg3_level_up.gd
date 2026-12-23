class_name MG3LevelUp
extends Control
## Level-up screen: shows up to 3 upgrade cards. Click a card or press 1 / 2 / 3.

signal chosen(index: int)

var _count := 0

@onready var _cards: Array[MG3UpgradeCard] = [
	$CenterContainer/Screen/VBox/Cards/Card1,
	$CenterContainer/Screen/VBox/Cards/Card2,
	$CenterContainer/Screen/VBox/Cards/Card3,
]


func _ready() -> void:
	for i in _cards.size():
		_cards[i].pressed.connect(func(): chosen.emit(i))


func open(options: Array, level: int) -> void:
	_count = mini(options.size(), _cards.size())
	%SubLabel.text = "Level %d  -  choose an upgrade" % level
	for i in _cards.size():
		if i < _count:
			_cards[i].show_option(options[i], i)
		else:
			_cards[i].visible = false
	visible = true
	_cards[0].grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	var idx := -1
	match key.keycode:
		KEY_1: idx = 0
		KEY_2: idx = 1
		KEY_3: idx = 2
	if idx >= 0 and idx < _count:
		chosen.emit(idx)
		get_viewport().set_input_as_handled()
