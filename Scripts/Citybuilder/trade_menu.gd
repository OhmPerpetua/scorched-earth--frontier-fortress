extends PanelContainer

# Full trade menu opened by the Trading Post's "Trade" button.
# Layout lives in GameUIController.tscn (TradeMenu); each tile is a copy of
# UIRoot/Templates/TradeTileTemplate.

const REFRESH_INTERVAL := 0.25

@onready var _grid: GridContainer = $VBox/TradeScroll/TradeGrid
@onready var _template: PanelContainer = %TradeTileTemplate
@onready var _close_button: Button = $VBox/Header/CloseButton

var _post: Node = null
var _buttons: Array[Button] = []
var _refresh_timer: float = 0.0


func _ready() -> void:
	add_to_group("trade_menu")
	_close_button.pressed.connect(close)
	visible = false


func open(post: Node) -> void:
	_post = post
	_rebuild()
	visible = true


func close() -> void:
	visible = false
	_post = null


func _process(delta: float) -> void:
	if not visible:
		return
	if _post == null or not is_instance_valid(_post):
		close()
		return
	_refresh_timer -= delta
	if _refresh_timer <= 0.0:
		_refresh_timer = REFRESH_INTERVAL
		_update_buttons()


func _rebuild() -> void:
	for child in _grid.get_children():
		child.queue_free()
	_buttons.clear()

	var trades: Array = _post.get_trades()
	for i in trades.size():
		var trade: Dictionary = trades[i]
		var tile: PanelContainer = _template.duplicate()
		tile.unique_name_in_owner = false
		tile.visible = true
		_grid.add_child(tile)
		tile.get_node("VBox/GiveLabel").text = BuildingEffects.format_cost(trade.get("give", {}))
		tile.get_node("VBox/GetLabel").text = BuildingEffects.format_cost(trade.get("get", {}))
		var button: Button = tile.get_node("VBox/TradeButton")
		button.pressed.connect(_on_trade_pressed.bind(i))
		_buttons.append(button)
	_update_buttons()


func _update_buttons() -> void:
	var trades: Array = _post.get_trades()
	for i in _buttons.size():
		_buttons[i].disabled = not ResourceManager.can_afford(trades[i].get("give", {}))


func _on_trade_pressed(index: int) -> void:
	if _post == null:
		return
	_post.execute_trade(index)
	_update_buttons()
